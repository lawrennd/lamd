---
id: "2027-01-02_ipynb-bare-equation-environments"
title: "Notebooks drop equations written without $$"
status: "In Progress"
priority: "High"
created: "2027-01-02"
last_updated: "2027-01-02"
category: "bugs"
related_cips: []
owner: "Neil Lawrence"
dependencies: []
tags:
- backlog
- bug
- ipynb
- maths
- pandoc
---

# Task: Notebooks drop equations written without $$

> **Note**: Backlog tasks are DOING the work defined in CIPs (HOW).
> Use `related_cips` to link to CIPs. Don't link directly to requirements (bottom-up pattern).

## Description

An equation environment written straight into the notes, without `$$` around it, is missing from the Jupyter notebook:

```latex
\begin{align}
x &= 1
\end{align}
```

Pandoc reads this as raw LaTeX, not as maths. Its HTML writer passes it on for MathJax, so the lecture page shows it, but its notebook writer has `raw_tex` off by default and drops it with no warning. The sentence around the equation is left with a gap.

In the eight lectures of `mlatcl/iei`, 81 of the 83 equation environments are missing from the notebooks. The two that survive are inside `$$`.

This is the notebook form of `2026-12-27_pptx-bare-equation-environments`.

## Acceptance Criteria

- [x] Equation environments without `$$` appear as equations in notebooks, on their own, within a paragraph and in a list
- [x] Equations already inside `$$` are unchanged
- [x] Other raw LaTeX, such as `itemize` or an undefined macro, does not appear in the notebook
- [x] The notes, full and slides notebooks are all covered
- [x] Tests cover each environment that the PPTX filter handles

## Implementation Notes

- Fix this in LaMD, not in the lecture sources, so that new material is covered too.
- Add a Lua filter to the pandoc step that writes the notebook. It wraps these environments in `$$`, as the PPTX filter does.
- Writing with `-t ipynb+raw_tex` also keeps the equations, but it shows every other piece of raw LaTeX as text, including mistyped macros.
- Existing notebooks need recompiling to gain their equations.

## Related

- Backlog: `2026-12-27_pptx-bare-equation-environments` (the same fault in PPTX)

## Progress Updates

### 2027-01-02

Task created, with counts from the `iei` lectures.

### 2027-01-02 (Fix made, not yet merged)

`ipynb-equations.lua` turns these environments into display maths in all three notebook rules. All 83 are now in the `iei` notebooks, and the four notebooks that had lost any render without maths errors. Checked with pandoc 2.19, 3.5, 3.6 and 3.9. Pandoc 2.19 still garbles an equation inside a tight list, before the filter sees it.

With pandoc 3.5 and later, the Week 5 notebook also has fewer cells than with 2.19 (52 rather than 89), with or without this filter: the die-roll widget's HTML takes in the code cells after it. See `2027-01-02_ipynb-unclosed-html-code-cells`.
