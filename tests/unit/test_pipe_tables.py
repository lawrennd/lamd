"""Markdown pipe tables, table captions and fragments in every output format."""

import json
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any, List

import pytest

import lamd

LAMD = Path(lamd.__file__).parent

pytestmark = pytest.mark.skipif(shutil.which("gpp") is None or shutil.which("pandoc") is None, reason="needs gpp and pandoc")

TABLE = r"""|          | \includediagram{\diagramsDir/one}{40%} First | \includeimg{\diagramsDir/two.jpg}{40%} Second |
|:---------|:------:|:------:|
| rate     | ~100   | a billion |
| duration | $x^2$  | ~20 years |
"""
CELLS = ["First", "Second", "rate", "~100", "a billion", "duration", "~20 years"]
SLIDES = [("html", "slides"), ("tex", "slides"), ("pptx", "slides"), ("ipynb", "slides")]
NOTES = [("html", "notes"), ("tex", "notes"), ("docx", "notes"), ("ipynb", "notes")]


def _mdpp(tmp_path: Path, body: str, to: str, fmt: str) -> str:
    (tmp_path / "table.md").write_text(TABLE, encoding="utf-8")
    source = tmp_path / "talk.md"
    source.write_text("---\ntitle: Talk\n---\n\n\\subsection{Slide}\n\n" + body + "\n", encoding="utf-8")
    output = tmp_path / "out.markdown"
    command = [sys.executable, "-m", "lamd.mdpp", str(source), "-o", str(output), "--to", to, "--format", fmt]
    command += ["--code", "none", "--include-path", str(tmp_path), "--snippets-path", str(tmp_path)]
    command += ["--macros-path", str(LAMD / "macros"), "--diagrams-dir", "diagrams"]
    result = subprocess.run(command, cwd=tmp_path, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    return output.read_text(encoding="utf-8")


def _pandoc(markdown: str, to: str) -> str:
    return subprocess.run(
        ["pandoc", "-f", "markdown", "-t", to], input=markdown, capture_output=True, text=True, check=True
    ).stdout


def _find(node: Any, kind: str) -> List[Any]:
    """Every pandoc element of one type, in order."""
    if isinstance(node, list):
        return [match for child in node for match in _find(child, kind)]
    if isinstance(node, dict):
        return ([node] if node.get("t") == kind else []) + [match for child in node.values() for match in _find(child, kind)]
    return []


def _text(node: Any) -> str:
    if isinstance(node, list):
        return "".join(_text(child) for child in node)
    if isinstance(node, dict):
        if node.get("t") == "Str":
            return str(node["c"])
        return " " if node.get("t") in ("Space", "SoftBreak") else _text(node.get("c", ""))
    return ""


def _tables(markdown: str) -> List[Any]:
    return _find(json.loads(_pandoc(markdown, "json"))["blocks"], "Table")


@pytest.mark.parametrize("to,fmt", SLIDES + NOTES)
def test_pipe_table_in_table_macro(tmp_path, to, fmt):
    tables = _tables(_mdpp(tmp_path, r"\table{\include{table.md}}{The caption.}{ref}", to, fmt))
    assert len(tables) == 1
    text = _text(tables[0])
    assert [cell for cell in CELLS if cell not in text] == []


@pytest.mark.parametrize("to,fmt", SLIDES)
def test_pipe_table_in_figure_macro_on_slides(tmp_path, to, fmt):
    assert len(_tables(_mdpp(tmp_path, r"\figure{\include{table.md}}{The caption.}{ref}", to, fmt))) == 1


@pytest.mark.parametrize("macro", ["table", "figure"])
def test_reveal_and_pptx_captions_are_speaker_notes(tmp_path, macro):
    body = "\\" + macro + r"{\include{table.md}}{The caption.}{ref}"
    html = _mdpp(tmp_path, body, "html", "slides")
    assert '<aside class="notes">The caption.</aside>' in html
    assert html.count("The caption.") == 1
    blocks = json.loads(_pandoc(_mdpp(tmp_path, body, "pptx", "slides"), "json"))["blocks"]
    notes = [div for div in _find(blocks, "Div") if "notes" in div["c"][0][1]]
    assert [_text(div) for div in notes] == ["The caption."]


@pytest.mark.parametrize("macro", ["table", "figure"])
def test_beamer_keeps_the_caption_on_the_frame(tmp_path, macro):
    body = "\\" + macro + r"{\include{table.md}}{The caption.}{ref}"
    tex = _pandoc(_mdpp(tmp_path, body, "tex", "slides"), "beamer")
    assert (
        tex.index(r"\begin{center}") < tex.index(r"\begin{longtable}") < tex.index("The caption.") < tex.index(r"\end{center}")
    )
    assert r"\begin{table}" not in tex


def test_notes_pdf_table_is_numbered_once(tmp_path):
    tex = _pandoc(_mdpp(tmp_path, r"\table{\include{table.md}}{The caption.}{ref}", "tex", "notes"), "latex")
    order = [r"\begin{table}", r"\caption{The caption.}", r"\label{ref}", r"\edef\lamdtablenumber", r"\begin{longtable}"]
    order += [r"\end{longtable}", r"\setcounter{table}{\lamdtablenumber}", r"\end{table}"]
    assert [tex.index(part) for part in order] == sorted(tex.index(part) for part in order)


@pytest.mark.parametrize("to,fmt", [("tex", "slides"), ("tex", "notes")])
def test_latex_tabular_still_passes_through(tmp_path, to, fmt):
    body = "\\table{\\tex{\\begin{tabular}{ll}\na & b \\\\\n\\end{tabular}}}{The caption.}{ref}"
    tex = _pandoc(_mdpp(tmp_path, body, to, fmt), "latex")
    assert "\\begin{tabular}{ll}\na & b \\\\\n\\end{tabular}" in tex


FRAGMENTS = "\\fragment{ONE}{fade-in} \\fragmentindex{TWO}{}{2}\n\n\\fragmentdiv{\n$$\nx = 1\n$$\nTHREE}{3}"


@pytest.mark.parametrize("to,fmt", [pair for pair in SLIDES + NOTES if pair not in (("html", "slides"), ("ipynb", "slides"))])
def test_fragments_show_their_contents_without_reveal(tmp_path, to, fmt):
    output = _mdpp(tmp_path, FRAGMENTS, to, fmt)
    assert "\\fragment" not in output
    for text in ("ONE", "TWO", "x = 1", "THREE"):
        assert text in output


def test_fragments_still_step_in_reveal(tmp_path):
    output = _mdpp(tmp_path, FRAGMENTS, "html", "slides")
    assert output.count('class="fragment') == 3
    assert 'data-fragment-index="2"' in output and 'data-fragment-index="3"' in output


def test_fragmentindex_keeps_table_cells_in_reveal(tmp_path):
    body = "| a | b |\n|---|---|\n| \\fragmentindex{SHOWN}{}{1} | 2 |"
    tables = _tables(_mdpp(tmp_path, body, "html", "slides"))
    assert "SHOWN" in _text(tables[0])
