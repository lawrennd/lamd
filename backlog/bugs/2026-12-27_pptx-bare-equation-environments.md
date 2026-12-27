---
id: "2026-12-27_pptx-bare-equation-environments"
title: "PPTX drops equations written without $$"
status: "Proposed"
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
- maths
- pandoc
---

# Task: PPTX drops equations written without $$

> **Note**: Backlog tasks are DOING the work defined in CIPs (HOW).
> Use `related_cips` to link to CIPs. Don't link directly to requirements (bottom-up pattern).

## Description

An equation environment written straight into a slide, without `$$` around it, is missing from the PPTX deck:

```latex
\begin{align*}
x &= 1
\end{align*}
```

Pandoc reads this as raw LaTeX, not as maths. Its HTML writer passes it on for MathJax, so Reveal shows it, but the PPTX writer drops it with no visible warning. `align`, `align*`, `aligned`, `cases`, `equation` and `gather` all behave this way with pandoc 3.1.3.

There are 26 of these on slides in 13 snippet files, mostly `aligned`, in the likelihood and optimisation material under `_ml/includes`, and in `_deepnn/includes` and `_gplvm/includes`.

## Acceptance Criteria

- [ ] Equation environments without `$$` appear as equations in PPTX, on their own, within a paragraph and in a column
- [ ] Equations already inside `$$` are unchanged
- [ ] Other raw LaTeX, such as `itemize` or `center`, is not turned into maths
- [ ] The deck's XML is valid
- [ ] Tests cover each environment listed above

## Implementation Notes

- Fix this in LaMD, not in the 13 snippets, so that new material is covered too.
- `lamd/includes/pptx-slide-layout.lua` (added with the CIP-001D implementation) can turn a raw LaTeX block or inline that starts with one of these environments into display maths. Pandoc already converts the same text to a PowerPoint equation when it is inside `$$`.
- The change has to happen before that filter discards raw blocks.

## Related

- CIP: 001D (PPTX slide layout; lists this as out of scope)

## Progress Updates

### 2026-12-27

Task created, with counts from the 967 snippet files that have slides.
