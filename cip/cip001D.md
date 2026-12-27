---
author: "Neil Lawrence"
created: "2026-12-27"
id: "001D"
last_updated: "2026-12-27"
status: "Implemented"
compressed: false
related_requirements: ["0014"]
related_cips: ["0007", "0017"]
tags:
- cip
- pptx
- pandoc
- slides
- macros
- layout
title: "Keep titles, text and figures together in PPTX slides"
---

# CIP-001D: Keep titles, text and figures together in PPTX slides

> **Note**: CIPs describe HOW to achieve requirements (WHAT).
> Use `related_requirements` to link to the requirements this CIP implements.

> **Compression Metadata**: The `compressed` field tracks whether this CIP's key decisions have been compressed into formal documentation. Set to `false` by default.

## Status

- [x] Proposed - Initial idea documented
- [x] Accepted - Approved, ready to start work
- [x] In Progress - Actively being implemented
- [x] Implemented - Work complete, awaiting verification
- [ ] Closed - Verified and complete
- [ ] Rejected - Will not be implemented (add reason, use superseded_by if replaced)
- [ ] Deferred - Postponed (use blocked_by field to indicate blocker)

## Summary

In PPTX output one `\newslide` often becomes two or more slides, with the title on the first and a figure or text on an untitled one. Some content is lost altogether. There are three causes: the PPTX `\columns` macro emits markdown that pandoc misreads, pandoc starts a new slide after every picture or table, and the PPTX macros drop figure captions and speaker notes.

This CIP takes the Reveal HTML slides as the reference and proposes:

1. pandoc's own column syntax in the PPTX `\columns` and `\threeColumns` macros;
2. PPTX speaker notes for `\figure` captions, `\speakernotes` and `\narration`;
3. a Lua filter, used only by the PPTX rule, that arranges each slide into a layout pandoc keeps whole, and repeats the title where one slide has to become several.

HTML slides, slide PDFs, notes and notebooks are not affected.

Addresses [REQ-0014](../requirements/req0014_pptx-slides-match-reveal.md).

## Motivation

### Cause 1: `\columns`

`talk-macros-pptx.gpp` writes the two columns between rows of dashes, intended as a table:

```
--------  -----------
\one  \two
--------  -----------
```

Column content nearly always has several lines, so this is not a valid table of the intended shape. Pandoc reads it in one of two ways:

- **As horizontal rules.** A rule means "new slide", so the title is left alone and the columns land on untitled slides.
- **As a table cut at fixed character positions.** Words are split across cells ("Gold med" / "al times") and images in cells are dropped.

`\threeColumns` has the same fault.

### Cause 2: pandoc's slide breaks

Pandoc's PPTX writer keeps text followed by one picture or table on a slide. Anything after the picture or table starts a new slide with no title:

| Slide content | Result today |
|---|---|
| text, figure | one slide |
| figure, text | title and figure; then untitled text |
| text, figure, text | title, text and figure; then untitled text |
| figure, figure | title and figure; then untitled figure |
| text, columns | title and text; then untitled columns |
| columns, text | title and columns; then untitled text |
| text under an image within a column | the text is dropped |
| a third column | the column is dropped |

Pandoc reports the dropped third column only with `--verbose`, and gives no message for the dropped text.

### Cause 3: captions and speaker notes

In `talk-macros-slides-html.gpp`, `\figure` puts its caption in the speaker notes (`<aside class="notes">`), as do `\speakernotes` and `\narration`. For PPTX, `\figure` drops its caption and the other two are empty macros, so the PowerPoint notes pane is blank.

### What Reveal does with several figures

Everything between one heading and the next is one slide under one title:

- **Several figures** are stacked. If they are too tall they run off the bottom of the slide.
- **Animation frames** (`\newframe`) share the slide, and a slider shows one at a time while the title stays put.

In PPTX each figure or frame after the first is on its own untitled slide.

### How often it happens

Built from the `lawrennd/snippets` and `mlatcl/npa` sources with pandoc 3.1.3:

- **Columns.** 35 snippet files emit `\columns` on their slides. In 10 of them it broke across slides, and most other uses became a scrambled table. Counting included files each time they appear, 66 slides had columns: 18 also had text before them and 11 had text after.
- **Text or figures after a figure or table.** 76 of 1,384 slides (5%), from a random sample of 220 snippet files. In the NPA lectures it was 14 of 386 (4%). These are counted as pandoc parses the slides today, so a few may be scrambled columns.
- **Animation frames.** The snippets have 842 `\newframe` uses in 74 animations, so most PPTX frames have no title.
- **Lost notes.** The snippets have 1,137 `\figure` uses, 181 of `\speakernotes` and 40 of `\narration`. The `\figure` count includes figures used only in the lecture notes, where captions already work.

## Detailed Description

### Column macros

```
\define{\columns{one}{two}{width1}{width2}}{

:::: {.columns}

::: {.column width="\width1"}

\one

:::

::: {.column width="\width2"}

\two

:::

::::

}
```

`\threeColumns` follows the same pattern. Pandoc ignores the widths in PPTX, where the template sets them. They are kept so that the intent stays in the intermediate markdown.

With this change alone, none of the snippet files in the count above gave a horizontal rule or a table from `\columns`.

### Speaker notes

Pandoc puts a `notes` div into the PowerPoint speaker notes, including from inside a column. The PPTX `\figure` becomes:

```
\defeval{\figure{contents}{captionContents}{ref}}{
\contents

::: notes

\captionContents

:::

}
```

`\speakernotes` and `\narration` emit the same div. When a slide has several, pandoc joins them in order. Maths in PowerPoint notes shows as its LaTeX source (`x^2`), because pandoc writes notes as plain text.

### Slide layout filter

A new `lamd/includes/pptx-slide-layout.lua`, added to the `${BASE}.pptx` rule in `make-slides.mk`, works on the content between one slide heading and the next. "Figure" below means a picture or a table. Notes divs do not count towards the layout and stay with the figure they follow.

| Slide content | Arrangement |
|---|---|
| one picture, then one paragraph | the paragraph goes underneath the picture, using pandoc's image caption |
| one figure with any other text after it | two columns: text on the left in its original order, figure on the right |
| a picture and one paragraph in the same column | the paragraph goes underneath the picture |
| a picture and more text in the same column | the text moves to the other column if that has no figure |
| text before or after columns | joins the start or end of the first column that has no figure |
| three columns | the first two, then a second slide with the same title for the third |
| text, then one figure | unchanged |
| two figures and nothing else | side by side |
| animation frames | one slide per frame, each with the title |
| anything else pandoc would split | one slide per part, each with the title |

Stepping through the frame slides then looks like moving Reveal's slider: the title stays and the figure changes. So that the filter can tell two frames from two figures, the PPTX `\newframe` wraps each frame in a `lamd-frame` div, which the filter removes.

A slide with animation frames repeats its other text, and its notes, on every frame, since Reveal keeps those in view while the slider moves. Where both columns hold a picture and more than one paragraph, each column gets its own slide.

### Design choices

| Concern | Decision | Reason |
|---|---|---|
| Filter or macros | Filter for layout, macros only for column syntax | GPP cannot see what follows a figure; pandoc's parsed document can |
| Several figures | Title on every slide | Matches Reveal, where the title is always in view. Stacking them as Reveal does is not possible in pandoc's PPTX layouts |
| `\figure` captions | Speaker notes | Matches Reveal |
| Text after a picture | Underneath the picture, not moved above it | Keeps the author's order and the full-size title. Moving text above selects "Content with Caption", which has a small title and small text |
| Credit within a column | Underneath the picture | Moving it above the picture selects "Comparison", where bullets in the other column overflow into the title |
| Maths in that paragraph | Use columns instead | Pandoc 3.1.3 writes invalid XML for maths in an image caption, which can stop the deck opening. Pandoc 3.9 does not |
| Slides that already stay whole | Leave alone | Limits the change to slides that are broken now |

### Maths in titles and tables

Found while comparing decks. Pandoc 3.1.3 also writes invalid XML for maths in a slide title (fixed by 3.5) and in a table (still present in 3.9). Of the comparison decks below, 47 had this fault, including 11 of the 12 NPA lectures. The filter turns that maths into text the way pandoc does for HTML without MathJax, so letters, symbols, sub- and superscripts and simple fractions survive, and anything harder shows as LaTeX. Titles are left alone from pandoc 3.5.

### Out of scope

- **Template faults.** Found while testing, and since repaired: see `backlog/bugs/2026-12-27_pptx-faulty-reference-templates.md`.
  - `cambridge-reference.potx` and `judge-exec-reference.potx` give a deck that lists no slides;
  - `judge-exec-reference-2024.potx` stops pandoc on ordinary bullets with "Could not find a 0th placeholder of type obj".
- Images inside a list item or `\slidesincremental`, which pandoc drops. Images inside a sentence are now kept.
- Equations written as a bare `\begin{align}` without `$$`, which pandoc drops from PPTX. Since handled by the filter: see `backlog/bugs/2026-12-27_pptx-bare-equation-environments.md`.
- `\table` captions. Reveal shows these on the slide and PPTX drops them, but the snippets use `\table` only four times.
- Fonts and sizes, which the template sets.

## Implementation Plan

1. **Column macros**: replace `\columns` and `\threeColumns` in `talk-macros-pptx.gpp`.
2. **Notes macros**: emit notes divs from the PPTX `\figure`, `\speakernotes` and `\narration`, and mark frames in `\newframe`.
3. **Filter**: add `lamd/includes/pptx-slide-layout.lua` and use it in the `${BASE}.pptx` rule.
4. **Tests**: as below.
5. **Comparison**: build the NPA lectures and the snippet sample before and after, and check that only slides that were split, scrambled or missing content have changed on screen.
6. **Docs**: describe how PPTX arranges slides and fills the speaker notes in `docs/contexts/slides.md`.

## Backward Compatibility

- No source changes are needed.
- PPTX decks will have fewer slides where content was split, so slide numbers can shift. A `\threeColumns` slide becomes two.
- Text after a picture appears underneath it, or to its left when it is longer than a paragraph or contains maths.
- Two figures on a slide become one slide. Frames and other continuation slides gain a title.
- Captions and speaker notes appear in the PowerPoint notes pane, where they will show in presenter view and in printed notes.
- Decks edited by hand after the build will need those edits redone if they are rebuilt, as now.
- No other output uses these macros or the filter.

## Testing Strategy

- **Macros**: `\columns` and `\threeColumns` give pandoc `columns` divs with all their content, and no rule or table.
- **Notes**: a `\figure` caption, `\speakernotes` and `\narration` appear in the notes of the right slide and not on the slide itself.
- **Filter**: one case per row of the layout table, checking the number of slides, their titles, and that every piece of text and every picture is present.
- **Unchanged slides**: text then a figure, and a slide with only bullets, are identical with and without the filter.
- **Titles**: no content slide in the comparison decks is untitled unless its source heading is empty.
- **Validity**: every XML part of a deck with maths beside a picture parses.
- **Rule**: the PPTX make rule uses the filter and the other slide rules do not.

Tests that need `gpp` or `pandoc` skip when they are missing. They read the `.pptx` as a zip of XML, so there is no new dependency.

### Results

Decks built before and after with pandoc 3.1.3: the 12 NPA lectures and 285 snippet files, made up of a random sample of 260 and every file that uses `\columns`.

| | NPA before | NPA after | Snippets before | Snippets after |
|---|---|---|---|---|
| Slides | 424 | 410 | 2,187 | 2,148 |
| Slides with no title | 26 | 12 | 691 | 369 |
| Slides with speaker notes | 0 | 51 | 0 | 579 |
| Decks with invalid XML | 11 | 0 | 36 | 0 |

No deck lost a picture, and pandoc split no slide further than the filter arranged. The untitled slides that remain have no title in the source: an empty `\newslide{}`, or content before the first heading or after a horizontal rule.

## Related Requirements

- [REQ-0014](../requirements/req0014_pptx-slides-match-reveal.md): PPTX slides carry the same content as Reveal slides, grouped the same way.

## Implementation Status

- [x] Diagnose the causes and prototype the layout rules
- [x] Accept CIP
- [x] Column macros
- [x] Notes macros and frame marker
- [x] Layout filter and make rule
- [x] Tests
- [x] Before and after comparison
- [x] Document in the slides context

## References

- `lamd/macros/talk-macros-pptx.gpp`: PPTX macros
- `lamd/macros/talk-macros-slides-html.gpp`: Reveal macros used as the reference
- `lamd/makefiles/make-slides.mk`: PPTX rule
- `lamd/includes/drop-leading-definitions.lua`: existing Lua filter for HTML slides and slide PDFs
- [CIP-0007](cip0007.md): animation frames in non-HTML formats
- [CIP-0017](cip0017.md): slide PDFs
- [Pandoc manual: PowerPoint layout choice](https://pandoc.org/MANUAL.html#powerpoint-layout-choice)
