---
id: "2027-01-02_ipynb-unclosed-html-code-cells"
title: "Notebook code cells are lost after an HTML widget"
status: "Proposed"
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
- html
- pandoc
---

# Task: Notebook code cells are lost after an HTML widget

## Description

With pandoc 3.5 and later, code cells that follow an interactive HTML figure can end up as text inside the previous markdown cell. Students then cannot run them.

In the `mlatcl/iei` Week 5 notebook, this happens after the die-roll widget (`_physics/includes/dieroll.md` in `snippets`). The same source gives:

| pandoc | cells | code cells |
|---|---|---|
| 2.19.2 | 89 | not counted |
| 3.5, 3.6.1, 3.9 | 52 | 20 |

The committed notebook has 89 cells, 30 of them code. Pandoc warns that a Div is unclosed, but the build succeeds. Versions between 2.19.2 and 3.5 have not been tried.

## Acceptance Criteria

- [ ] The Week 5 notebook has all 30 code cells with pandoc 3.5 and later
- [ ] Other interactive figures are checked for the same fault
- [ ] A test covers a code cell after a figure that has nested `<div>` elements

## Implementation Notes

The snippet's `<div>` tags balance: 11 open and 11 close. After the first pandoc step, a closing `</div>` is left as text, so the Divs around it stay open and take in the cells that follow. The cause is probably how that step reads the nested HTML. This has not been confirmed.

Until this is fixed, do not recompile the Week 5 notebook with pandoc 3.5 or later.

## Related

- Backlog: `2027-01-02_ipynb-bare-equation-environments` (found while fixing that task; the fault is there with or without its filter)

## Progress Updates

### 2027-01-02

Task created.
