"""CIP-001F: ``mdpp`` starts without loading pandas."""

import subprocess
import sys

import pytest

HEAVY = ("pandas", "numpy", "bs4", "lynguine.access.io")


def _loaded_by(module: str) -> list[str]:
    """Return the heavy modules a fresh interpreter loads when importing ``module``."""
    code = f"import sys, {module}; print(' '.join(m for m in {HEAVY!r} if m in sys.modules))"
    result = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True)
    return result.stdout.split()


@pytest.mark.parametrize("module", ["lamd.config.interface", "lamd.mdpp"])
def test_startup_does_not_load_pandas(module: str) -> None:
    if _loaded_by("lynguine"):
        pytest.skip("installed lynguine predates lazy package imports (lynguine CIP-0041)")
    assert _loaded_by(module) == []
