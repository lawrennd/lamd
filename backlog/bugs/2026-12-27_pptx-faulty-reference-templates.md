---
id: "2026-12-27_pptx-faulty-reference-templates"
title: "Repair the three PPTX templates that pandoc cannot use"
status: "Completed"
priority: "Medium"
created: "2026-12-27"
last_updated: "2026-12-27"
category: "bugs"
related_cips: ["001D"]
owner: "Neil Lawrence"
dependencies: []
tags:
- backlog
- bug
- pptx
- templates
- pandoc
---

# Task: Repair the three PPTX templates that pandoc cannot use

> **Note**: Backlog tasks are DOING the work defined in CIPs (HOW).
> Use `related_cips` to link to CIPs. Don't link directly to requirements (bottom-up pattern).

## Description

Three of the seven `.potx` templates in `lamd/includes/` do not give a usable deck. `resolve_reference_doc()` finds them, so the build only goes wrong at or after the pandoc step.

| Template | What happens | Cause |
|---|---|---|
| `cambridge-reference.potx` | Pandoc succeeds, but the deck lists no slides | The template holds no slides, so its `presentation.xml` has no `sldIdLst` for pandoc to fill in |
| `judge-exec-reference.potx` | As above, with warnings that layouts are missing | As above, and it has none of the standard layouts except "Title and Content" |
| `judge-exec-reference-2024.potx` | Pandoc stops: "Could not find a 0th placeholder of type obj (or nothing)" | Its "Title and Content" and "Two Content" layouts have text placeholders where pandoc needs content placeholders |

Found while testing CIP-001D with pandoc 3.1.3. `custom-reference.potx`, `gpss-simple-reference.potx`, `judge-reference.potx` and `trent-reference.potx` work.

To reproduce, from the repository root:

```bash
printf '## Title\n\n* a bullet\n' > t.md
pandoc -t pptx --reference-doc lamd/includes/cambridge-reference.potx t.md -o t.pptx
unzip -p t.pptx ppt/presentation.xml | grep -c '<p:sldId '    # 0, should be 1
```

## Acceptance Criteria

- [x] Each bundled `.potx` builds a deck with bullets, a picture, text with a picture, and two columns
- [x] Each of those decks lists all of its slides in `ppt/presentation.xml`
- [x] No "Couldn't find layout" warnings from pandoc for any bundled template
- [x] A test covers every `.potx` in `lamd/includes/`
- [x] Any template no longer in use is removed instead of repaired (none: all are kept)

## Implementation Notes

- For the first two, adding one slide to the template fixes the missing slide list: tried on copies, and pandoc then lists its slides and leaves out the template's own. Do it in PowerPoint and save as `.potx`.
- `judge-exec-reference.potx` also needs layouts named "Title Slide", "Section Header", "Two Content", "Comparison", "Content with Caption" and "Blank".
- For the 2024 template, replace the body text placeholders in the two layouts with content placeholders.
- Decide first whether both Judge exec templates are still needed.

## Related

- CIP: 001D (PPTX slide layout; lists this as out of scope)
- Backlog: `2026-08-09_reference-doc-template-resolution.md` (finds templates, but does not check that they work)

## Progress Updates

### 2026-12-27

Task created. Causes identified by comparing the template XML with templates that work.

### 2026-12-27 (Completed)

The Judge templates are in use, so all three were repaired with `scripts/repair_reference_potx.py`. Existing layouts and artwork are kept.

- All three: links to parts that pandoc does not copy are gone, along with those parts (handout masters, a second slide master with no layouts, tags, comment authors and custom data). Pandoc keeps such links, and PowerPoint then refuses to open the deck.
- Cambridge: one empty slide, a date placeholder on the title slide, and explicit positions where titles or pictures landed in the wrong place.
- Judge exec: one empty slide, and copies of its own layouts under the names pandoc looks for.
- Judge exec 2024: content placeholders in place of text ones, plus subtitle and date placeholders. Its "Content with Caption" was a breakout-group layout with a clock where the picture goes, so it is now named "Breakout Groups" and a copy of "Two Content" has the old name.
- Both Judge exec templates left first-level bullets unmarked in some layouts. The layouts pandoc uses now mark them, in the template's own style.

`test_every_template_works` builds a deck with every bundled template. It also checks for broken links, which LibreOffice ignores. The first version of these repairs had some: its decks opened in LibreOffice but not in PowerPoint for iPad. The corrected decks still need checking there.
