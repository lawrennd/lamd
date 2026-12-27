"""The slide after the title is the first one the author wrote."""

import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

import lamd

LAMD = Path(lamd.__file__).parent
FILTER = LAMD / "includes" / "drop-leading-definitions.lua"
DECK = "---\ntitle: Deck\n---\n\n\\newslide{First}\n\n\\slides{* One}\n\n\\newslide{Second}\n\n\\slides{* Two}\n"

needs_tools = pytest.mark.skipif(shutil.which("gpp") is None or shutil.which("pandoc") is None, reason="needs gpp and pandoc")


def _preprocess(tmp_path: Path, to: str, *extra: str) -> str:
    (tmp_path / "deck.md").write_text(DECK, encoding="utf-8")
    output = f"deck.{to}.markdown"
    command = [sys.executable, "-m", "lamd.mdpp", "deck.md", "-o", output, "--format", "slides", "--to", to]
    command += ["--code", "none", "--snippets-path", ".", f"--macros-path={LAMD / 'macros'}", *extra]
    subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    return output


def _pandoc(tmp_path: Path, *arguments: str) -> str:
    command = ["pandoc", "-s", "--slide-level", "2", "--lua-filter", str(FILTER), *arguments]
    return subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True).stdout


@needs_tools
def test_reveal_has_no_blank_slide(tmp_path: Path) -> None:
    html = _pandoc(tmp_path, "-t", "revealjs", _preprocess(tmp_path, "html", "--replace-notation"))
    assert re.findall(r'<section id="([^"]*)"', html) == ["title-slide", "first", "second"]
    assert html.count("<section") == 3


@needs_tools
def test_beamer_has_no_blank_frame(tmp_path: Path) -> None:
    tex = _pandoc(tmp_path, "-t", "beamer", _preprocess(tmp_path, "tex"))
    assert re.findall(r"\\begin\{frame\}(\{[^}]*\})?", tex) == ["{First}", "{Second}"]
    assert "definecolor{societyColor}" not in tex


@needs_tools
@pytest.mark.parametrize("to", ["revealjs", "beamer"])
@pytest.mark.parametrize("opening", ["Opening words", "<p>Opening words</p>", "**Opening words**"])
def test_untitled_opening_slide_is_kept(tmp_path: Path, to: str, opening: str) -> None:
    source = (
        f"---\ntitle: A\n---\n\n<!-- note -->\n\n{opening}\n\n\\newcommand{{\\a}}[1]{{x_{{#1}}}}\n\n## Next\n\n$\\a{{2}}$\n"
    )
    (tmp_path / "deck.md").write_text(source, encoding="utf-8")
    slides = _pandoc(tmp_path, "-t", to, "--mathjax", "deck.md")
    assert slides.count("<section" if to == "revealjs" else "\\begin{frame}") == (3 if to == "revealjs" else 2)
    assert "x_{2}" in slides


@needs_tools
def test_definitions_dropped_from_the_opening_still_apply(tmp_path: Path) -> None:
    source = "\\newcommand{\\a}[1]{x_{#1}}\n<!-- note -->\n\\newcommand{\\b}{y}\n\n## $\\a{2}$\n\n$\\b$\n"
    (tmp_path / "deck.md").write_text(source, encoding="utf-8")
    slides = _pandoc(tmp_path, "-t", "revealjs", "--mathjax", "deck.md")
    assert slides.count("<section") == 1
    assert "\\(x_{2}\\)" in slides and "\\(y\\)" in slides


def test_beamer_definitions_match_the_colour_scheme() -> None:
    scheme = (LAMD / "macros" / "color-scheme.gpp").read_text(encoding="utf-8")
    beamer = (LAMD / "includes" / "beamer-definitions-begin.tex").read_text(encoding="utf-8")
    colours = re.findall(r"\\definecolor\{.*", scheme)
    assert colours and re.findall(r"\\definecolor\{.*", beamer) == colours


def test_beamer_rule_reads_definitions_in_all_modes() -> None:
    rule = (LAMD / "makefiles" / "make-tex.mk").read_text(encoding="utf-8")
    rule = rule[rule.index("-t beamer") :]
    order = [rule.index(name) for name in ("beamer-definitions-begin.tex", "${NOTATION}", "beamer-definitions-end.tex")]
    assert order == sorted(order)


@pytest.mark.parametrize(("makefile", "writer"), [("make-tex.mk", "-t beamer"), ("make-slides.mk", "-t revealjs")])
def test_slide_rules_use_the_filter(makefile: str, writer: str) -> None:
    text = (LAMD / "makefiles" / makefile).read_text(encoding="utf-8").replace("\\\n", " ")
    rules = [line for line in text.splitlines() if "pandoc " in line and writer in line and not line.startswith("#")]
    assert rules and all(f"--lua-filter ${{INCLUDESDIR}}/{FILTER.name}" in rule for rule in rules)
