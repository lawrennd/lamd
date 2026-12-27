---
author: "Neil D. Lawrence"
created: "2026-12-27"
id: "001F"
last_updated: "2026-12-27"
status: "Implemented"
branch: "cip001F-mdpp-startup"
compressed: false
related_requirements: ["0005"]
related_cips: ["0008", "0009", "001E"]
tags:
- cip
- performance
- mdpp
- startup
title: "Start mdpp without loading pandas"
---

# CIP-001F: Start mdpp without loading pandas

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

Most of an `mdpp` run is spent importing pandas, which `mdpp` does not use.
The import comes from `import lynguine` in `lamd/config/interface.py`.
lynguine CIP-0041 makes that import cheap. This CIP covers the lamd side:
import only the lynguine module we need, and add a test so that the cost does
not come back.

**Which requirements does this CIP address?** REQ-0005, which asks for build
time dominated by content, not tool overhead.

## Motivation

The question was whether to rewrite `gpp` in Rust to make `mdpp` faster. We
timed `mdpp` on every talk in the public `talks` repository with five or more
includes, as html notes, html slides and ipynb (516 complete runs):

| | Median |
|---|---|
| `mdpp` in total | 0.43 s |
| `gpp` alone | 0.012 s (maximum 0.037 s) |

`gpp` is about 3% of the run. Even an instant replacement would save about
12 ms.

`python -X importtime` shows where the rest goes: `lamd.config.interface`
accounts for about 0.31 s of a 0.34 s import. `mdpp` uses it to read
`_lamd.yml` or `_config.yml`.

CIP-0008 and CIP-0009 removed this cost for `mdfield` and dependency
scanning. `mdpp` was not covered, and it runs once per output format.

## Detailed Description

`lamd/config/interface.py` changes from `import lynguine` to
`import lynguine.config.interface`, which is the module it subclasses from.

On its own this saves nothing, because Python runs `lynguine/__init__.py`
first either way. The saving comes from lynguine CIP-0041. The lamd change
states the real dependency, and the new test protects it.

### Getting the change to users

CIP-001E moved `poetry.lock` onto lynguine `58859e0`, Python 3.12 and NumPy 2,
so nothing now prevents lamd from using a lynguine that includes CIP-0041.
The lock still has to move to that commit. Until it does, `poetry install`
gives the slow import. Once lynguine CIP-0041 is on `main`:

```bash
poetry update lynguine
```

### Alternatives considered

- **Rewrite `gpp` in Rust.** At most a 3% saving, for a port that would have
  to match `gpp`'s whitespace and argument-evaluation rules. It could still be
  worth doing to remove a system dependency, but not for speed.
- **Read the config in lamd without lynguine.** This would duplicate the
  `inherit` and path-confinement rules in lynguine's `Interface`.

### Out of scope

`flags`, `mdfield` and `mdlist` also load pandas at start-up, through
`lynguine.util.yaml` and referia. This change does not speed them up.

## Implementation Plan

1. Import `lynguine.config.interface` directly.
2. Test, in a fresh interpreter, that `lamd.mdpp` does not load pandas.
3. Compare `mdpp` output and timing on the `talks` repository.
4. Update `docs/guides/performance.md`.

## Backward Compatibility

No change to behaviour, options or output. The import works with both the
locked lynguine and lynguine `main`.

## Testing Strategy

- `tests/unit/test_cip001F_mdpp_startup.py` imports the module in a new
  process and checks which modules were loaded. It skips when the installed
  lynguine predates CIP-0041, so CI passes on the current lock.
- Byte-for-byte comparison of `mdpp` output before and after.

## Related Requirements

- [REQ-0005](../requirements/req0005_fast-build-operations.md): Build
  Operations Complete in Reasonable Time

## Implementation Status

- [x] Direct import
- [x] Start-up test
- [x] Output and timing comparison
- [x] Performance guide
- [ ] `poetry.lock` moved to a lynguine that includes CIP-0041

## Progress Updates

### 2026-12-27

Implemented on `cip001F-mdpp-startup`. Compared with `main` of both
repositories, on the CIP-001E lock (Python 3.12), for 66 talks in three
formats (198 runs):

- Median `mdpp` time fell from 0.61 s to 0.10 s with lynguine CIP-0041.
- Output was byte-identical in every run, once install paths were normalised.

The lock file moves once lynguine CIP-0041 is on `main`.

## References

- lynguine CIP-0041: lazy package imports
- [CIP-0008](./cip0008.md), [CIP-0009](./cip0009.md): earlier build-time work
- [CIP-001E](./cip001E.md): Python 3.12 floor and lock refresh
