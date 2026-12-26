"""Percentage figure sizes become fractions of the LaTeX text block."""

import shutil
import subprocess
from pathlib import Path

import pytest

import lamd

MAKEFILES = Path(lamd.__file__).parent / "makefiles"

# One stem per pattern rule that rewrites percentages.
TARGETS = ["talk.notes.tex.markdown", "talk.slides.tex.markdown", "talk.paper.tex.markdown"]

LENGTHS = [
    ("width=100%", r"width=1.00\textwidth"),
    ("width=150%", r"width=1.50\textwidth"),
    ("width=80%", r"width=0.80\textwidth"),
    ("width=7%", r"width=0.07\textwidth"),
    ("width=33.3%", r"width=0.333\textwidth"),
    ("height=100%", r"height=1.00\textheight"),
    ("height=45%", r"height=0.45\textheight"),
    ("height=5%", r"height=0.05\textheight"),
    # Lengths that are already LaTeX, and prose, are left alone.
    ("width=5cm", "width=5cm"),
    (r"width=0.5\textwidth, or 50% of it", r"width=0.5\textwidth, or 50% of it"),
    # Several figures on one line are each converted.
    (
        r"\includegraphics[width=7%]{a} \includegraphics[width=27%]{b} \includegraphics[width=100%]{c}",
        r"\includegraphics[width=0.07\textwidth]{a} \includegraphics[width=0.27\textwidth]{b} "
        r"\includegraphics[width=1.00\textwidth]{c}",
    ),
    (
        r"\includegraphics[width=60%,height=40%]{a}",
        r"\includegraphics[width=0.60\textwidth,height=0.40\textheight]{a}",
    ),
]


@pytest.mark.skipif(shutil.which("make") is None, reason="needs make")
@pytest.mark.parametrize("target", TARGETS)
def test_percentages_become_fractions(tmp_path: Path, target: str) -> None:
    """Run the real rules, with a copy standing in for the preprocessor."""
    (tmp_path / "talk.md").write_text("\n".join(source for source, _ in LENGTHS) + "\n", encoding="utf-8")
    copy = tmp_path / "copy.sh"
    copy.write_text('#!/bin/sh\ncp "$1" "$3"\n', encoding="utf-8")
    (tmp_path / "makefile").write_text(
        f"BASE=talk\nPP=sh {copy.name}\ninclude {MAKEFILES}/make-tex.mk\ninclude {MAKEFILES}/make-paper.mk\n",
        encoding="utf-8",
    )
    subprocess.run(["make", target], cwd=tmp_path, check=True, capture_output=True, text=True)
    written = (tmp_path / target).read_text(encoding="utf-8").splitlines()
    assert written == [expected for _, expected in LENGTHS]
