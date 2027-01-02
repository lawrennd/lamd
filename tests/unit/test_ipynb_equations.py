"""Notebooks keep equations that are written without $$."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

import lamd

LAMD = Path(lamd.__file__).parent
FILTER = LAMD / "includes" / "ipynb-equations.lua"
MAKEFILE = LAMD / "makefiles" / "make-ipynb.mk"
TEMPLATE = LAMD / "templates" / "pandoc" / "pandoc-jekyll-ipynb-template"
ENVIRONMENTS = ["align", "align*", "alignat", "aligned", "cases", "eqnarray", "equation", "equation*"]
ENVIRONMENTS += ["gather", "gathered", "multline", "split"]

needs_pandoc = pytest.mark.skipif(shutil.which("pandoc") is None, reason="needs pandoc")
needs_make = pytest.mark.skipif(shutil.which("pandoc") is None or shutil.which("make") is None, reason="needs pandoc and make")


def _old_pandoc() -> bool:
    if shutil.which("pandoc") is None:
        return True
    version = subprocess.run(["pandoc", "--version"], check=True, capture_output=True, text=True).stdout
    return int(version.split()[1].split(".")[0]) < 3


def _text(notebook: Path) -> str:
    cells = json.loads(notebook.read_text(encoding="utf-8"))["cells"]
    return "\n\n".join("".join(cell["source"]) for cell in cells)


def _notebook(tmp_path: Path, body: str, *, equations: bool = True) -> str:
    """Convert as make-ipynb.mk does: markdown to markdown, then to a notebook."""
    (tmp_path / "in.md").write_text(f"---\ntitle: T\n---\n\n{body}\n", encoding="utf-8")
    first = ["pandoc", "--template", str(TEMPLATE), "--markdown-headings=atx", "--out", "tmp.markdown", "in.md"]
    second = ["pandoc", "-s", "--mathjax"] + (["--lua-filter", str(FILTER)] if equations else [])
    for command in (first, second + ["--out", "out.ipynb", "tmp.markdown"]):
        subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    return _text(tmp_path / "out.ipynb")


def _bare(name: str) -> str:
    argument = "{1}" if name == "alignat" else ""
    return f"\\begin{{{name}}}{argument}\nx = \\lambda\n\\end{{{name}}}"


def _times_shown(equation: str, text: str) -> int:
    """Count the equation inside $$, however pandoc has wrapped its lines."""
    lines = r"\s+".join(re.escape(line) for line in equation.split("\n"))
    return len(re.findall(r"\$\$\s*" + lines + r"\s*\$\$", text))


@needs_pandoc
@pytest.mark.parametrize("name", ENVIRONMENTS)
def test_equations_without_dollars_are_kept(tmp_path: Path, name: str) -> None:
    bare = _bare(name)
    for body in (bare, f"before\n{bare}\nafter", f"before\n\n{bare}\n\nafter"):
        text = _notebook(tmp_path, body)
        assert _times_shown(bare, text) == 1, text
        assert ("before" in text) == ("after" in text) == ("before" in body)


@pytest.mark.skipif(_old_pandoc(), reason="pandoc 2 garbles raw LaTeX in a tight list before the filter sees it")
@pytest.mark.parametrize("name", ENVIRONMENTS)
def test_equations_in_a_list_are_kept(tmp_path: Path, name: str) -> None:
    bare = _bare(name)
    text = _notebook(tmp_path, "* before\n" + "".join(f"  {line}\n" for line in bare.split("\n")) + "* after")
    assert _times_shown(bare, text) == 1, text
    assert "before" in text and "after" in text


@needs_pandoc
def test_equations_with_dollars_are_unchanged(tmp_path: Path) -> None:
    body = "text $x^2$ and\n\n$$\n\\begin{align*}\na &= b\n\\end{align*}\n$$\n\n$$y = 1$$\n\nend"
    assert _notebook(tmp_path, body) == _notebook(tmp_path, body, equations=False)


@needs_pandoc
def test_other_raw_latex_is_not_shown(tmp_path: Path) -> None:
    body = "text \\undefinedmacro end\n\n\\begin{itemize}\n\\item hidden\n\\end{itemize}\n\n\\newcommand{\\half}{0.5}"
    text = _notebook(tmp_path, body)
    assert "text" in text and "end" in text
    assert not re.search(r"undefinedmacro|itemize|hidden|newcommand", text)
    assert text == _notebook(tmp_path, body, equations=False)


@needs_make
@pytest.mark.parametrize("target", ["talk", "talk.full", "talk.slides"])
def test_every_notebook_rule_keeps_equations(tmp_path: Path, target: str) -> None:
    (tmp_path / "notebooks").mkdir()
    source = f"---\ntitle: T\n---\n\nbefore\n{_bare('align')}\nafter\n"
    preprocessed = "talk.notes" if target == "talk" else target
    (tmp_path / f"{preprocessed}.ipynb.markdown").write_text(source, encoding="utf-8")
    command = ["make", "-f", str(MAKEFILE), f"{target}.ipynb", "BASE=talk", "OUT=talk", "NOTEBOOKSDIR=notebooks"]
    command += ["PDSFLAGS=-s", "CITEFLAGS=", f"TEMPLATESDIR={LAMD / 'templates'}", f"INCLUDESDIR={LAMD / 'includes'}"]
    # The markdown above is already preprocessed, so stop make from running mdpp.
    command += ["-o", f"{preprocessed}.ipynb.markdown"]
    subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    assert r"\begin{align}" in _text(tmp_path / "notebooks" / f"{target}.ipynb")
