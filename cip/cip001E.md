---
author: "Neil D. Lawrence"
created: "2026-12-27"
id: "001E"
last_updated: "2026-12-27"
status: "Implemented"
branch: "cip001D-python-312-liquid3"
github_prs: [48]
compressed: false
related_requirements: []
related_cips: []
tags:
- cip
- packaging
- python-version
- python-liquid
title: "Floor Python at 3.12 and refresh the lock onto Liquid 3 lynguine"
---

# CIP-001E: Floor Python at 3.12 and refresh the lock onto Liquid 3 lynguine

> **Cross-repo note**: The stack-wide HOW lives in lynguine
> [CIP-0022](https://github.com/lawrennd/lynguine/blob/main/cip/cip0022.md)
> (Closed 2026-12-26). This CIP is the lamd-local follow-on: package metadata,
> CI, docs, and `poetry.lock`. Referia CIP-0036 and vongole CIP-000D already
> raised the consumer floors those packages publish.
>
> CIP-001D is the PPTX slide-layout proposal already on `main`. This floor
> work was drafted as CIP-001D before that number was taken, so it moved to
> CIP-001E.

## Status

- [x] Proposed - Initial idea documented
- [x] Accepted - Approved, ready to start work (2026-12-27)
- [x] In Progress - Actively being implemented (2026-12-27)
- [x] Implemented - Work complete, awaiting verification (2026-12-27)
- [ ] Closed - Verified and complete
- [ ] Rejected - Will not be implemented
- [ ] Deferred - Postponed

## Summary

Raise lamd’s supported Python floor from `>=3.11` to `>=3.12`, and refresh
`poetry.lock` so the git `main` lynguine dependency resolves python-liquid 3.
The floor exists so `poetry install` cannot advertise Python 3.11 after
lynguine and Liquid 3 require 3.12.

## Motivation

Lynguine CIP-0022 moved lynguine to python-liquid 3 and Python `>=3.12`.
Referia `main` now requires `>=3.12` as well. lamd still publishes
`python = ">=3.11,<4.0"`, tests 3.11, and locks python-liquid 2.3.2 against
lynguine `e6095b66`. A metadata-only bump would still install Liquid 2 from
the lock. The lock refresh is therefore part of the same change.

## Detailed Description

After this CIP:

- `pyproject.toml` has `python = ">=3.12,<4.0"`.
- mypy `python_version` is `3.12`.
- Test, lint, and docs workflows run on 3.12. The test matrix drops 3.11.
- README states Python 3.12 or higher.
- `poetry.lock` resolves current lynguine `main` and python-liquid 3.x.
- `lamd/mdlist.py` renders Liquid templates with a mapping, which Liquid 3
  requires.
- `lamd/scripts/mdfield-server` starts the lynguine server with `python3`
  unless `LAMD_PYTHON` is set. The previous default pointed at a Python 3.11
  interpreter.

lamd keeps `python-liquid = "*"` and continues to take lynguine from git
`main`. The referia pin moves from `000328a` to current `main` (`a8abc27`).
The old pin requires NumPy `<2`, which cannot resolve beside current
lynguine’s NumPy `>=2` floor.

## Implementation Plan

1. Accept this CIP.
2. Land the floor in `pyproject.toml`, README, mypy, and the three workflows.
3. Retarget the referia pin to current `main`, then refresh `poetry.lock`
   onto current lynguine `main`. Confirm python-liquid 3.x.
4. Port `mdlist` rendering and the `mdfield-server` interpreter default to the
   3.12 / Liquid 3 stack.
5. Run `poetry install --with dev` and `poetry run pytest` on Python 3.12.

## Backward Compatibility

**Breaking** for Python 3.11 environments: installing lamd after this change
refuses 3.11.

## Testing Strategy

- CI matrix `3.12` on Ubuntu and macOS.
- `poetry run pytest --cov=lamd` on Python 3.12.
- Confirm the installed engine imports under Liquid 3:
  `from liquid import FilterContext`.

## Related Requirements

No current lamd requirement names the interpreter floor. This CIP is the
local HOW for the lynguine CIP-0022 cascade.

## Implementation Status

- [x] CIP drafted (Proposed)
- [x] CIP Accepted
- [x] Floor, README, mypy, and CI
- [x] Lock refresh to Liquid-3 lynguine
- [x] Liquid 3 mdlist rendering and mdfield-server interpreter default
- [x] Tests on 3.12
- [ ] PR merged

## References

- Lynguine [CIP-0022](https://github.com/lawrennd/lynguine/blob/main/cip/cip0022.md)
- Referia [CIP-0036](https://github.com/lawrennd/referia/blob/main/cip/cip0036.md)
- lamd [CIP-001D](./cip001D.md): PPTX slide layout, which holds the 001D number
- [python-liquid 3 migration](https://jg-rp.github.io/liquid/migration.html)
