---
id: "2026-12-30_timeplan-timer-duration"
title: "Timed blocks count down from their start clock, not their length"
status: "Completed"
priority: "High"
created: "2026-12-30"
last_updated: "2026-12-30"
category: "bugs"
related_cips: ["001B"]
owner: "Neil Lawrence"
dependencies: []
tags:
- backlog
- bug
- macros
- timing
- slides
---

# Task: Timed blocks count down from their start clock, not their length

> **Note**: Backlog tasks are DOING the work defined in CIPs (HOW).
> Use `related_cips` to link to CIPs. Don't link directly to requirements (bottom-up pattern).

## Description

`\blocktime{minutes}{label}{timer}` passes the block's start clock to the class-test timer. The timer reads that value as a duration (`MM:SS`), so a 20-minute block starting at 11:00 counts down from 11 minutes.

A 10-minute quiz starting at 10:05 counts down from 10 minutes 5 seconds, which looks right only because the two numbers happen to be close. The tests expected the start clock, so they did not catch it.

## Acceptance Criteria

- [x] A `timer` block counts down from its own length, whatever its start time
- [x] The notes placeholder shows the same length
- [x] A `timer` block works without `\sessionstart`, since its length is all it needs
- [x] Tests and documentation describe the countdown as a duration

## Implementation Notes

Pass `minutes` as `MM:00`. The timer accepts more than 59 minutes in this form.

`\classtimertitled` itself is unchanged: its first argument has always been a duration, as the macro definitions and `docs/contexts/slides.md` say.

## Related

- CIP: 001B (lecture time allocation and compiled time plans)

## Progress Updates

### 2026-12-30

Task created, and the fix made with tests and documentation.

### 2026-12-30 (Completed)

Merged in lawrennd/lamd#57.
