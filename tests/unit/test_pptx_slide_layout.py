"""PowerPoint slides keep their title, text, figures and notes together (CIP-001D)."""

import posixpath
import re
import shutil
import subprocess
import sys
import zipfile
import zlib
from pathlib import Path
from struct import pack
from typing import List, NamedTuple, Optional
from xml.etree import ElementTree

import pytest

import lamd

LAMD = Path(lamd.__file__).parent
FILTER = LAMD / "includes" / "pptx-slide-layout.lua"
A = "{http://schemas.openxmlformats.org/drawingml/2006/main}"
P = "{http://schemas.openxmlformats.org/presentationml/2006/main}"
R = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"
PICTURE = "![](a.png)"
TABLE = "| x | y |\n|---|---|\n| 1 | 2 |"

needs_pandoc = pytest.mark.skipif(shutil.which("pandoc") is None, reason="needs pandoc")
needs_tools = pytest.mark.skipif(shutil.which("gpp") is None or shutil.which("pandoc") is None, reason="needs gpp and pandoc")


class Slide(NamedTuple):
    title: Optional[str]
    text: str
    pictures: int
    tables: int
    notes: str


def _words(element: ElementTree.Element) -> str:
    paragraphs = ("".join(t.text or "" for t in p.iter() if t.tag.endswith("}t")) for p in element.iter(f"{A}p"))
    return " / ".join(p for p in paragraphs if p.strip())


def _broken_links(package: zipfile.ZipFile) -> List[str]:
    """Links to parts that are not in the deck. PowerPoint will not open a deck with any."""
    names, broken = set(package.namelist()), []
    for name in sorted(n for n in names if n.endswith(".rels")):
        folder = posixpath.dirname(posixpath.dirname(name))
        for link in ElementTree.fromstring(package.read(name)):
            target = link.get("Target") or ""
            path = target[1:] if target.startswith("/") else posixpath.normpath(posixpath.join(folder, target))
            if link.get("TargetMode") != "External" and path not in names:
                broken.append(f"{name}: {target}")
    return broken


def _read(deck: Path) -> List[Slide]:
    """Read the slides in order, and check that every part is valid XML and every link works."""
    with zipfile.ZipFile(deck) as package:
        assert _broken_links(package) == []
        parts = {n: ElementTree.fromstring(package.read(n)) for n in package.namelist() if n.endswith((".xml", ".rels"))}
    targets = {r.get("Id"): r.get("Target") for r in parts["ppt/_rels/presentation.xml.rels"]}
    slides = []
    for entry in parts["ppt/presentation.xml"].iter(f"{P}sldId"):
        name = f"ppt/{targets[entry.get(f'{R}id')]}"
        title, text = None, []
        for shape in parts[name].iter(f"{P}sp"):
            placeholder = shape.find(f".//{P}ph")
            if placeholder is not None and placeholder.get("type") == "title":
                title = _words(shape)
            else:
                text.append(_words(shape))
        notes = ""
        for relation in parts[name.replace("slides/", "slides/_rels/") + ".rels"]:
            if (relation.get("Type") or "").endswith("/notesSlide"):
                page = parts["ppt/" + (relation.get("Target") or "")[3:]]
                notes = _words(next(sp for sp in page.iter(f"{P}sp") if sp.find(f".//{P}ph[@type='body']") is not None))
        pictures = len(list(parts[name].iter(f"{P}pic")))
        tables = len(list(parts[name].iter(f"{A}tbl")))
        slides.append(Slide(title, " | ".join(t for t in text if t), pictures, tables, notes))
    return slides


def _png(path: Path) -> None:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return pack(">I", len(data)) + kind + data + pack(">I", zlib.crc32(kind + data))

    header = pack(">IIBBBBB", 6, 4, 8, 2, 0, 0, 0)
    pixels = zlib.compress(b"".join(b"\0" + b"\x40\x80\xc0" * 6 for _ in range(4)))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b""))


def _pandoc(tmp_path: Path, source: str, *, layout: bool = True) -> List[Slide]:
    _png(tmp_path / "a.png")
    (tmp_path / "deck.md").write_text(source, encoding="utf-8")
    command = ["pandoc", "-t", "pptx", "--slide-level", "2", "deck.md", "-o", "deck.pptx"]
    command += ["--lua-filter", str(FILTER)] if layout else []
    subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    return _read(tmp_path / "deck.pptx")


def _body(tmp_path: Path, body: str) -> List[Slide]:
    slides = _pandoc(tmp_path, f"## Title\n\n{body}\n\n## Next\n\nend\n")
    assert slides[-1].title == "Next" and slides[-1].text == "end"
    assert all(slide.title == "Title" for slide in slides[:-1])
    return slides[:-1]


def _columns(*columns: str) -> str:
    return ":::: {.columns}\n" + "".join(f"\n::: {{.column}}\n\n{c}\n\n:::\n" for c in columns) + "\n::::"


def _frames(*frames: str, group: str = "g") -> str:
    return "\n\n".join(f'::: {{.lamd-frame group="{group}"}}\n\n{f}\n\n:::' for f in frames)


def _notes(text: str) -> str:
    return f"::: notes\n\n{text}\n\n:::"


@needs_pandoc
@pytest.mark.parametrize(
    ("body", "expected"),
    [
        (f"text\n\n{PICTURE}", [("text", 1)]),
        (f"{PICTURE}\n\nunder it", [("under it", 1)]),
        (f"{PICTURE}\nunder it", [("under it", 1)]),
        (f"{PICTURE}\n\n* one\n* two", [("one / two", 1)]),
        (f"before\n\n{PICTURE}\n\nafter", [("before / after", 1)]),
        (f"before {PICTURE} after", [("before / after", 1)]),
        (f"{PICTURE}\n\n{PICTURE}", [("", 2)]),
        (f"{PICTURE}\n\nA\n\n{PICTURE}\n\nB", [("A | B", 2)]),
        (f"{PICTURE}\n\n{PICTURE}\n\n{PICTURE}", [("", 1), ("", 1), ("", 1)]),
        (f"a\n\n{PICTURE}\n\nb\n\n{PICTURE}\n\nc", [("a", 1), ("b / c", 1)]),
        (_columns("one", "two"), [("one | two", 0)]),
        (_columns("one", "two", "three"), [("one | two", 0), ("three", 0)]),
        ("lead\n\n" + _columns("one", PICTURE), [("lead / one", 1)]),
        (_columns("one", PICTURE) + "\n\nafter", [("one / after", 1)]),
        (_columns(PICTURE, "one") + "\n\nafter", [("one / after", 1)]),
        ("lead\n\n" + _columns(PICTURE, PICTURE), [("lead", 0), ("", 2)]),
        (_columns("* one", f"{PICTURE}\n\ncredit"), [("one | credit", 1)]),
        (_columns("* one", f"{PICTURE}\n\n* two\n* three"), [("one / two / three", 1)]),
        (_columns(f"{PICTURE}\nWatt", f"{PICTURE}\nBoulton"), [("Watt | Boulton", 2)]),
        (_columns(f"* a\n* b\n\n{PICTURE}", f"* c\n* d\n\n{PICTURE}"), [("a / b", 1), ("c / d", 1)]),
        (_columns("one", f"{PICTURE}\n\n{PICTURE}"), [("one", 1), ("", 1)]),
        (f"{PICTURE}\n\n<!-- comment -->", [("", 1)]),
        (_frames(PICTURE, PICTURE), [("", 1), ("", 1)]),
        ("lead\n\n" + _frames(PICTURE, PICTURE), [("lead", 1), ("lead", 1)]),
        (_columns("one", _frames(PICTURE, PICTURE)), [("one", 1), ("one", 1)]),
        (_frames("a", "b", "c") + "\n\n" + _frames("x", "y", group="h"), [("a / x", 0), ("b / y", 0), ("c / y", 0)]),
    ],
)
def test_slide_layout(tmp_path: Path, body: str, expected: List[object]) -> None:
    assert [(slide.text, slide.pictures) for slide in _body(tmp_path, body)] == expected


@needs_pandoc
def test_text_after_a_table_stays_with_it(tmp_path: Path) -> None:
    slides = _body(tmp_path, f"{TABLE}\n\nafter")
    assert [(slide.text, slide.tables) for slide in slides] == [("after", 1)]


@needs_pandoc
def test_notes_stay_with_their_figure(tmp_path: Path) -> None:
    three = "\n\n".join(f"{PICTURE}\n\n{_notes(n)}" for n in ("first", "second", "third"))
    assert [slide.notes for slide in _body(tmp_path, three)] == ["first", "second", "third"]
    for body in (
        f"{PICTURE}\n\n{_notes('n')}\n\n* a\n* b",
        _columns("a", f"{PICTURE}\n\n{_notes('n')}"),
        _notes("n") + "\n\na",
    ):
        slides = _body(tmp_path, body)
        assert [slide.notes for slide in slides] == ["n"]
        assert "n" not in slides[0].text
    assert [slide.notes for slide in _body(tmp_path, _frames(PICTURE, PICTURE) + "\n\n" + _notes("n"))] == ["n", "n"]


@needs_pandoc
def test_whole_slides_are_unchanged(tmp_path: Path) -> None:
    source = f"## One\n\n* a\n* b\n\n## Two\n\ntext\n\n{PICTURE}\n\n## Three\n\n{_columns('l', 'r')}\n"
    parts = []
    for layout in (False, True):
        _pandoc(tmp_path, source, layout=layout)
        with zipfile.ZipFile(tmp_path / "deck.pptx") as package:
            parts.append([package.read(f"ppt/slides/slide{n}.xml") for n in (1, 2, 3)])
    assert parts[0] == parts[1]


@needs_pandoc
@pytest.mark.parametrize(
    "source",
    [
        "## Rate $\\lambda_k$\n\ntext\n",
        "## T\n\n| $\\lambda$ | b |\n|---|---|\n| 1 | $\\frac{1}{2}$ |\n",
        "## T\n\n![A $\\lambda$ caption](a.png)\n",
        f"## T\n\n{PICTURE}\n\nwith $\\lambda$\n",
    ],
)
def test_maths_leaves_valid_xml(tmp_path: Path, source: str) -> None:
    assert len(_pandoc(tmp_path, source)) == 1
    with zipfile.ZipFile(tmp_path / "deck.pptx") as package:
        slide = package.read("ppt/slides/slide1.xml").decode("utf-8")
    assert "λ" in slide
    assert "frac" not in slide


@needs_pandoc
@pytest.mark.parametrize("name", ["align", "align*", "aligned", "cases", "equation", "equation*", "gather"])
def test_equations_without_dollars_are_kept(tmp_path: Path, name: str) -> None:
    bare = f"\\begin{{{name}}}\nx = \\lambda \\label{{eq:x}}\n\\end{{{name}}}"
    dollars = "$$\\begin{aligned}\ny = \\mu\n\\end{aligned}$$"
    for body in (bare, f"text\n{bare}\nmore", _columns("text", bare)):
        slides = _body(tmp_path, f"{body}\n\n{dollars}")
        assert len(slides) == 1
        assert "λ" in slides[0].text and "μ" in slides[0].text
        assert "begin" not in slides[0].text and "eq:x" not in slides[0].text


@needs_pandoc
def test_other_raw_latex_is_not_maths(tmp_path: Path) -> None:
    slides = _body(tmp_path, "text\n\n\\begin{itemize}\n\\item hidden\n\\end{itemize}")
    assert [slide.text for slide in slides] == ["text"]


@needs_pandoc
def test_untitled_and_section_slides(tmp_path: Path) -> None:
    slides = _pandoc(tmp_path, f"# Part\n\n## One\n\na\n\n---\n\n{_frames('x', 'y')}\n")
    assert [(slide.title, slide.text) for slide in slides] == [("Part", ""), ("One", "a"), (None, "x"), (None, "y")]


DECK = r"""---
title: Deck
---

\newslide{Columns}
\slides{\columns{* one

* two}{\includeimg{a.png}{100%}{}{center}

credit}{50%}{50%}}

\newslide{Three}
\slides{\threeColumns{one}{two}{three}{30%}{30%}{30%}}

\newslide{Figure}
\slides{\figure{\includeimg{a.png}{80%}{}{center}}{A caption}{fig}}

\newslide{Frames}
\slides{\figure{\startanimation{grp}{1}{2}{Name}
\newframe{\includeimg{a.png}{80%}{}{center}}{grp}
\newframe{\includeimg{a.png}{80%}{}{center}}{grp}
\endanimation}{Both frames}{frames}}

\newslide{Speaker}
\slides{* seen}
\speakernotes{Said, * aloud.}
\narration{Narrated.}
"""


@needs_tools
def test_macros_to_slides(tmp_path: Path) -> None:
    (tmp_path / "talk.md").write_text(DECK, encoding="utf-8")
    command = [sys.executable, "-m", "lamd.mdpp", "talk.md", "-o", "out.md", "--format", "slides", "--to", "pptx"]
    command += ["--code", "none", "--snippets-path", ".", f"--macros-path={LAMD / 'macros'}", "--replace-notation"]
    subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    slides = _pandoc(tmp_path, (tmp_path / "out.md").read_text(encoding="utf-8"))
    assert slides[1:] == [
        Slide("Columns", "one / two | credit", 1, 0, ""),
        Slide("Three", "one | two", 0, 0, ""),
        Slide("Three", "three", 0, 0, ""),
        Slide("Figure", "", 1, 0, "A caption"),
        Slide("Frames", "", 1, 0, "Both frames"),
        Slide("Frames", "", 1, 0, "Both frames"),
        Slide("Speaker", "seen", 0, 0, "Said, * aloud. / Narrated."),
    ]


@needs_tools
def test_youtube_links_keep_their_start_time(tmp_path: Path) -> None:
    source = "---\ntitle: T\n---\n\n\\includeyoutube{abc}{600}{450}\n\n\\includeyoutube{def}{600}{450}{130}{140}\n"
    (tmp_path / "talk.md").write_text(source, encoding="utf-8")
    command = [sys.executable, "-m", "lamd.mdpp", "talk.md", "-o", "out.md", "--format", "slides", "--to", "pptx"]
    command += ["--code", "none", "--snippets-path", ".", f"--macros-path={LAMD / 'macros'}"]
    subprocess.run(command, cwd=tmp_path, check=True, capture_output=True, text=True)
    html = subprocess.run(["pandoc", "-t", "html", "out.md"], cwd=tmp_path, check=True, capture_output=True, text=True).stdout
    links = re.findall(r'href="([^"]*)"', html)
    assert links == ["https://www.youtube.com/watch?v=abc", "https://www.youtube.com/watch?v=def&amp;t=130"]


def test_only_the_pptx_rule_uses_the_filter() -> None:
    uses = []
    for makefile in sorted((LAMD / "makefiles").glob("*.mk")):
        text = makefile.read_text(encoding="utf-8").replace("\\\n", " ")
        uses += [line for line in text.splitlines() if FILTER.name in line]
    assert len(uses) == 1
    assert re.search(r"pandoc\s+-t pptx\s", uses[0])
    # Before citeproc, so that a bibliography is not taken for slide text.
    assert uses[0].index(FILTER.name) < uses[0].index("${CITEFLAGS}")


TEMPLATE_DECK = f"""---
title: Talk
author: Author
date: 2026-12-27
---

# Section

## Bullets

* one

## Picture

{PICTURE}

## Text and picture

* two

{PICTURE}

{_notes("spoken")}

## Columns

{_columns("three", PICTURE)}

## Comparison

{_columns(f"four{chr(10)}{chr(10)}{PICTURE}", f"five{chr(10)}{chr(10)}{PICTURE}")}
"""


@pytest.mark.parametrize("template", sorted(path.name for path in (LAMD / "includes").glob("*.potx")))
def test_templates_have_no_broken_links(template: str) -> None:
    with zipfile.ZipFile(LAMD / "includes" / template) as package:
        assert _broken_links(package) == []


@needs_pandoc
@pytest.mark.parametrize("template", sorted(path.name for path in (LAMD / "includes").glob("*.potx")))
def test_every_template_works(tmp_path: Path, template: str) -> None:
    _png(tmp_path / "a.png")
    (tmp_path / "deck.md").write_text(TEMPLATE_DECK, encoding="utf-8")
    command = ["pandoc", "-t", "pptx", "--slide-level", "2", "deck.md", "-o", "deck.pptx"]
    command += ["--reference-doc", str(LAMD / "includes" / template)]
    result = subprocess.run(command, cwd=tmp_path, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert "layout" not in result.stderr
    slides = _read(tmp_path / "deck.pptx")
    assert [slide.title for slide in slides[1:]] == [
        "Section",
        "Bullets",
        "Picture",
        "Text and picture",
        "Columns",
        "Comparison",
    ]
    assert [slide.pictures for slide in slides] == [0, 0, 0, 1, 1, 1, 2]
    assert "spoken" in slides[4].notes
    everything = " ".join(slide.text for slide in slides)
    assert all(word in everything for word in ("Talk", "Author", "2026-12-27", "one", "two", "three", "four", "five"))
    # Pandoc writes an empty shape where a template has no matching placeholder.
    with zipfile.ZipFile(tmp_path / "deck.pptx") as package:
        for name in package.namelist():
            if re.fullmatch(r"ppt/slides/slide\d+\.xml", name):
                assert not re.search(rb"<p:sp\s*/>", package.read(name)), name
