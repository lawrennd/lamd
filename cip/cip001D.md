---
author: "Neil Lawrence"
created: "2026-12-27"
id: "001D"
last_updated: "2026-12-27"
status: "Proposed"
compressed: false
related_requirements: []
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
- [ ] Accepted - Approved, ready to start work
- [ ] In Progress - Actively being implemented
- [ ] Implemented - Work complete, awaiting verification
- [ ] Closed - Verified and complete
- [ ] Rejected - Will not be implemented (add reason, use superseded_by if replaced)
- [ ] Deferred - Postponed (use blocked_by field to indicate blocker)

## Summary

In PPTX output one `\newslide` often becomes two or more slides, with the title on the first and a figure or text on an untitled one. Some content is lost altogether. There are two causes: the PPTX `\columns` macro emits markdown that pandoc misreads, and pandoc starts a new slide after every picture or table.

This CIP proposes:

1. pandoc's own column syntax in the PPTX `\columns` and `\threeColumns` macros;
2. a Lua filter, used only by the PPTX rule, that arranges each slide into a layout pandoc keeps whole.

HTML slides, slide PDFs, notes and notebooks are not affected.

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

### How often it happens

Built from the `lawrennd/snippets` and `mlatcl/npa` sources with pandoc 3.1.3:

- **Columns.** 35 snippet files emit `\columns` on their slides. In 10 of them it broke across slides, and most other uses became a scrambled table. Counting included files each time they appear, 66 slides had columns: 18 also had text before them and 11 had text after.
- **Text or figures after a figure or table.** 76 of 1,384 slides (5%), from a random sample of 220 snippet files. In the NPA lectures it was 14 of 386 (4%). These are counted as pandoc parses the slides today, so a few may be scrambled columns.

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

### Slide layout filter

A new `lamd/includes/pptx-slide-layout.lua`, added to the `${BASE}.pptx` rule in `make-slides.mk`, works on the content between one slide heading and the next. "Figure" below means a picture or a table.

| Slide content | Arrangement |
|---|---|
| one picture, then one paragraph | the paragraph becomes the picture's caption, underneath it |
| one figure with any other text after it | two columns: text on the left in its original order, figure on the right |
| a picture and one paragraph in the same column | the paragraph becomes the caption |
| a picture and more text in the same column | the text moves to the other column if that has no figure |
| text before or after columns | joins the start or end of the first column that has no figure |
| three columns | the first two, then a second slide with the same title for the third |
| text, then one figure | unchanged |
| several figures, no columns | unchanged (see Open questions) |

Where none of these apply, such as text above two columns that both hold pictures, a continuation slide repeats the title so that no text or columns appear on an untitled slide.

A scratch prototype covering most of this table gave the expected slides with pandoc 3.1.3 and 3.9. It did not cover repeating the title in that last case.

### Design choices

| Concern | Decision | Reason |
|---|---|---|
| Filter or macros | Filter for layout, macros only for column syntax | GPP cannot see what follows a figure; pandoc's parsed document can |
| Text after a picture | Caption, not text moved above the picture | Keeps the author's order and the full-size title. Moving text above selects "Content with Caption", which has a small title and small text |
| Credit within a column | Caption | Moving it above the picture selects "Comparison", where bullets in the other column overflow into the title |
| Maths in the paragraph | Use columns, never a caption | Pandoc 3.1.3 writes invalid XML for maths in a caption, which can stop the deck opening. Pandoc 3.9 does not |
| Slides that already stay whole | Leave alone | Limits the change to slides that are broken now |

### Out of scope

- **Template faults.** Found while testing, and better handled as a backlog bug:
  - `cambridge-reference.potx` and `judge-exec-reference.potx` give a deck that lists no slides;
  - `judge-exec-reference-2024.potx` stops pandoc on ordinary bullets with "Could not find a 0th placeholder of type obj".
- Images inside a sentence, a list item or `\slidesincremental`, which pandoc drops.
- Fonts and sizes, which the template sets.

### Open questions

1. **Several figures on a slide.** Should the later, untitled slides repeat the title? This would also title every `\newframe` animation frame. Proposed: leave as now in v1.
2. **`\figure` captions.** The PPTX macro drops them, while HTML slides show them. The caption mechanism here would make them easy to restore, but it would change many slides that are fine today. Proposed: a follow-up.
3. **Requirement.** No current requirement covers PPTX output matching the source slides. Should one be added, as REQ-0012 was for CIP-0017?

## Implementation Plan

1. **Column macros**: replace `\columns` and `\threeColumns` in `talk-macros-pptx.gpp`.
2. **Filter**: add `lamd/includes/pptx-slide-layout.lua` and use it in the `${BASE}.pptx` rule.
3. **Tests**: as below.
4. **Comparison**: build the NPA lectures and the snippet sample before and after, and check that only slides that were split, scrambled or missing content have changed.
5. **Docs**: describe how PPTX arranges slides in `docs/contexts/slides.md`.

## Backward Compatibility

- No source changes are needed.
- PPTX decks will have fewer slides where content was split, so slide numbers can shift. A `\threeColumns` slide becomes two.
- Text after a picture appears as a caption, or to its left when it is longer than a paragraph or contains maths.
- Decks edited by hand after the build will need those edits redone if they are rebuilt, as now.
- No other output uses these macros or the filter.

## Testing Strategy

- **Macros**: `\columns` and `\threeColumns` give pandoc `columns` divs with all their content, and no rule or table.
- **Filter**: one case per row of the layout table, checking the number of slides, their titles, and that every piece of text and every picture is present.
- **Unchanged slides**: text then a figure, and a slide with only bullets, are identical with and without the filter.
- **Validity**: every XML part of a deck with maths beside a picture parses.
- **Rule**: the PPTX make rule uses the filter and the other slide rules do not.

Tests that need `gpp` or `pandoc` skip when they are missing. They read the `.pptx` as a zip of XML, so there is no new dependency.

## Related Requirements

None yet; see open question 3.

## Implementation Status

- [x] Diagnose the causes and prototype the layout rules
- [ ] Accept CIP
- [ ] Column macros
- [ ] Layout filter and make rule
- [ ] Tests
- [ ] Before and after comparison
- [ ] Document in the slides context

## References

- `lamd/macros/talk-macros-pptx.gpp`: PPTX macros
- `lamd/makefiles/make-slides.mk`: PPTX rule
- `lamd/includes/drop-leading-definitions.lua`: existing Lua filter for HTML slides and slide PDFs
- [CIP-0007](cip0007.md): animation frames in non-HTML formats
- [CIP-0017](cip0017.md): slide PDFs
- [Pandoc manual: PowerPoint layout choice](https://pandoc.org/MANUAL.html#powerpoint-layout-choice)
