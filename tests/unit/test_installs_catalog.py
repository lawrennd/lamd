"""Tests for the shared install package catalog (CIP-001C)."""

from __future__ import annotations

import ast
import importlib.metadata
import importlib.util
import json
import re
from pathlib import Path

import pytest
import yaml

from lamd.installs import (
    PACKAGES_JSON,
    PACKAGES_YML,
    load_imports,
    load_imports_json,
    load_imports_yaml,
    load_packages,
    load_packages_json,
    load_packages_yaml,
    resolve_import,
    resolve_spec,
)


def _load_macro_helper():
    macro = (PACKAGES_JSON.parent.parent / "macros" / "talk-macros-code.gpp").read_text(encoding="utf-8")
    match = re.search(r"\\helpercode\{(def install_command.*?)\}\n\\endif", macro, re.S)
    assert match is not None
    ns = {"importlib": importlib}
    exec(match.group(1), ns)  # noqa: S102 — testing embedded helper verbatim
    return ns["install_command"], macro


def test_yaml_and_json_catalogs_match() -> None:
    assert load_packages_yaml(PACKAGES_YML) == load_packages_json(PACKAGES_JSON)
    assert load_imports_yaml(PACKAGES_YML) == load_imports_json(PACKAGES_JSON)
    yml = load_packages_yaml(PACKAGES_YML)
    assert "pods" in yml
    assert yml["pods"].startswith("git+https://github.com/lawrennd/ods.git")
    assert yml["GPyc"] == yml["gpc"] == "GPyc>=0.1.1"
    assert yml["PyDeepGP"] == yml["deepgp"]


def test_load_packages_and_imports_default() -> None:
    packages = load_packages()
    imports = load_imports()
    assert packages["GPy"] == "gpy>=1.15"
    assert packages["mlai"].startswith("git+")
    assert imports["GPyc"] == "gpc"
    assert imports["PyDeepGP"] == "deepgp"
    assert resolve_import("GPyc", imports) == "gpc"
    assert resolve_import("PyDeepGP", imports) == "deepgp"
    assert resolve_import("pods", imports) == "pods"


def test_load_packages_overrides() -> None:
    packages = load_packages(overrides={"pods": "pods>=0.1.20"})
    assert packages["pods"] == "pods>=0.1.20"
    assert packages["GPy"] == "gpy>=1.15"


def test_resolve_spec_known_and_unknown() -> None:
    packages = load_packages()
    assert resolve_spec("pods", packages) == packages["pods"]
    assert resolve_spec("seaborn", packages) == "seaborn"


def test_env_json_override(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    path = tmp_path / "packages.json"
    path.write_text(
        json.dumps({"packages": {"pods": "pods==9.9.9", "GPy": "gpy>=1.15"}}),
        encoding="utf-8",
    )
    monkeypatch.setenv("LAMD_PACKAGES_JSON", str(path))
    monkeypatch.delenv("LAMD_PACKAGES_YML", raising=False)
    assert load_packages()["pods"] == "pods==9.9.9"
    assert load_imports() == {}


def test_installcode_fallback_matches_catalog() -> None:
    _, macro = _load_macro_helper()
    pkg_match = re.search(r"_FALLBACK = (\{.*?\n    \})", macro, re.S)
    imp_match = re.search(r"_FALLBACK_IMPORTS = (\{.*?\n    \})", macro, re.S)
    assert pkg_match is not None and imp_match is not None
    assert ast.literal_eval(pkg_match.group(1)) == load_packages_json(PACKAGES_JSON)
    assert ast.literal_eval(imp_match.group(1)) == load_imports_json(PACKAGES_JSON)


def test_install_command_handles_gpyc_pydeepgp_and_dist_names(monkeypatch: pytest.MonkeyPatch) -> None:
    install_command, _ = _load_macro_helper()

    present_mods: set[str] = set()
    present_dists: dict[str, str] = {}

    def fake_find_spec(name: str):
        return object() if name in present_mods else None

    class _FakeDist:
        def __init__(self, ver: str) -> None:
            self.version = ver

    def fake_distribution(name: str):
        key = name.lower().replace("_", "-")
        if key not in present_dists:
            raise importlib.metadata.PackageNotFoundError(name)
        return _FakeDist(present_dists[key])

    def fake_version(name: str) -> str:
        return fake_distribution(name).version

    monkeypatch.setattr(importlib.util, "find_spec", fake_find_spec)
    monkeypatch.setattr(importlib.metadata, "distribution", fake_distribution)
    monkeypatch.setattr(importlib.metadata, "version", fake_version)

    # Missing GPyc / PyDeepGP / scikit-learn -> installs expected requirement.
    assert '"GPyc>=0.1.1"' in install_command("GPyc")
    assert '"GPyc>=0.1.1"' in install_command("gpc")
    assert '"git+https://github.com/SheffieldML/PyDeepGP.git"' in install_command("PyDeepGP")
    assert '"scikit-learn"' in install_command("scikit-learn")

    # GPyc installed at 0.1.0 -> below 0.1.1 floor, still upgrades.
    present_mods.add("gpc")
    present_dists["gpyc"] = "0.1.0"
    assert '"GPyc>=0.1.1"' in install_command("GPyc")

    # GPyc at 0.1.1 -> already installed for both GPyc and gpc.
    present_dists["gpyc"] = "0.1.1"
    assert install_command("GPyc") == 'echo "Package GPyc is already installed."'
    assert install_command("gpc") == 'echo "Package gpc is already installed."'

    # PyDeepGP installs dist 'DGP' and module 'deepgp' -> detected via imports map.
    present_mods.add("deepgp")
    present_dists["dgp"] = "1.0"
    assert install_command("PyDeepGP") == 'echo "Package PyDeepGP is already installed."'
    assert install_command("deepgp") == 'echo "Package deepgp is already installed."'

    # Distribution name != module name without catalog entry (e.g. scikit-learn, EmuKit).
    present_dists["scikit-learn"] = "1.5.0"
    present_dists["emukit"] = "0.4.11"
    assert install_command("scikit-learn") == 'echo "Package scikit-learn is already installed."'
    assert install_command("EmuKit") == 'echo "Package EmuKit is already installed."'

    # Explicit spec override with PEP 508 extras + git URL.
    spec = "GPy[plotting] @ git+https://github.com/SheffieldML/GPy.git@main"
    assert f'"{spec}"' in install_command("GPy", spec)
    present_dists["gpy"] = "1.20.0.dev0"
    assert install_command("GPy", spec) == 'echo "Package GPy is already installed."'


def test_yaml_file_parses_with_pyyaml() -> None:
    data = yaml.safe_load(PACKAGES_YML.read_text(encoding="utf-8"))
    assert set(data["packages"]) == set(load_packages_json())
    assert set(data["imports"]) == set(load_imports_json())
