---
id: "0014"
title: "PPTX slides carry the same content as Reveal slides, grouped the same way"
status: "Implemented"
priority: "Medium"
created: "2026-12-27"
last_updated: "2026-12-27"
related_tenets: ["single-source-multiple-contexts"]
stakeholders:
  - "Presentation authors who give or share talks in PowerPoint"
  - "Lecturers whose institutions ask for PowerPoint files"
tags:
  - slides
  - pptx
  - reveal
  - speaker-notes
  - cross-format
---

# REQ-0014: PPTX slides carry the same content as Reveal slides, grouped the same way

> **Remember**: Requirements describe **WHAT** should be true (outcomes), not HOW to achieve it.

## Description

A PowerPoint deck built from a LaMD talk shows what the Reveal HTML deck shows. What sits together under one title in Reveal stays together under that title in PowerPoint, and what Reveal gives only to the presenter goes in the PowerPoint speaker notes.

Reveal is the reference where the two differ. PowerPoint slides cannot scroll or hold an interactive slider, so one Reveal slide may need several PowerPoint slides. Each of those still carries the title, so the audience always knows which slide they are on.

**Why this matters**: [Single Source, Multiple Contexts](../tenets/single-source-multiple-contexts.md) names PPTX as one of the outputs an author gets from one source. Today the PPTX deck can separate titles from their figures and lose text, so it needs repair by hand after each build.

**Who benefits**: Authors who present from, or hand over, a PowerPoint file.

## Acceptance Criteria

- [ ] Every content slide has the title its source slide has in Reveal.
- [ ] A slide with a title, text and one figure in Reveal is one PowerPoint slide, whichever order the text and figure come in.
- [ ] Two- and three-column content appears as columns, with nothing dropped or scrambled.
- [ ] Where one Reveal slide needs several PowerPoint slides, each repeats the title.
- [ ] Figure captions and speaker notes that Reveal puts in its speaker notes are in the PowerPoint speaker notes of the matching slide.
- [ ] The deck opens in PowerPoint without a repair prompt.
- [ ] Reveal HTML, slide PDF, notes and notebook outputs are unchanged.

## Notes (Optional)

The match is in content and grouping, not appearance: fonts, colours and positions come from the PowerPoint template. Reveal-only features such as backgrounds, fragments, embedded pages and timers do not have to be reproduced.

## References

- **Related Tenets**: [Single Source, Multiple Contexts](../tenets/single-source-multiple-contexts.md)
- **Related CIPs**: [CIP-001D](../cip/cip001D.md) (PPTX slide layout)
- **Related requirements**: [REQ-0004](req0004_consistent-animations.md) (animations across formats), [REQ-0012](req0012_slides-pdf.md) (slide PDFs)

## Progress Updates

### 2026-12-27
Requirement drafted alongside CIP-001D.
Implemented by CIP-001D. Left as Implemented, not Validated, until decks have been checked in PowerPoint itself.
