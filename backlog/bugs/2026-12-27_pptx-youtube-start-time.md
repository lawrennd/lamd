---
id: "2026-12-27_pptx-youtube-start-time"
title: "YouTube links in PPTX lose their start time"
status: "Completed"
priority: "Low"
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
- macros
- youtube
---

# Task: YouTube links in PPTX lose their start time

> **Note**: Backlog tasks are DOING the work defined in CIPs (HOW).
> Use `related_cips` to link to CIPs. Don't link directly to requirements (bottom-up pattern).

## Description

`\includeyoutube` in `talk-macros-pptx.gpp` names its fourth argument `start` but uses `\time` in the link:

```
\define{\includeyoutube{id}{width}{height}{start}{end}}{[![](https://img.youtube.com/vi/\id/0.jpg)](https://www.youtube.com/watch?v=\id\&t=\time)}
```

Nothing defines `\time`, so every link ends in the literal text `&t=\time`, and a start time given by the author is lost. The notes, TeX and HTML versions of the macro use `\start`.

The snippets use `\includeyoutube` 46 times. Ten of those give a start time; the other 36 give none.

## Acceptance Criteria

- [x] `\includeyoutube{id}{600}{450}{130}{140}` links to `https://www.youtube.com/watch?v=id&t=130` in PPTX
- [x] With no start time, the link has no unexpanded macro in it, and preferably no `t=` at all
- [x] A test covers both cases

## Implementation Notes

Replacing `\time` with `\start` fixes the first case. With no start time it leaves a bare `&t=`, as the HTML version does with `?start=`.

## Related

- CIP: 001D (PPTX slide layout), found while comparing decks

## Progress Updates

### 2026-12-27

Task created.

### 2026-12-27 (Completed)

The link uses `\start`, and leaves out `t=` when no start time is given.
