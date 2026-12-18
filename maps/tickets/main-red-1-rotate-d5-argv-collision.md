---
id: MAIN-RED-1
title: "main is red: tests/test_rotate.sh D5 hard-codes an argv that #SEATPROF-1 changed"
type: wayfinder:defect
status: backlog
assignee: arch
owns: tests/test_rotate.sh, maps/tickets/main-red-1-rotate-d5-argv-collision.md
---

# MAIN-RED-1: ROT-1 test vs SEATPROF-1 argv

CI run `50207121195` on main `0c4a8df`: `make check` failed on ubuntu and macos, both in `tests/test_rotate.sh` ("91 passed, 1 failed"), D5 "relaunch keeps model and Stop-hook settings". Each PR (#252 ROT-1, #253 SEATPROF-1) was green alone; the combination is red. The D5 assertion (`tests/test_rotate.sh:349`) expects `--model m1 --settings`, but the relaunch now emits `--model m1 --setting-sources project,local --settings {...}` (lean profile, `lib/providers.sh`). Reproduced from the CI log only; not yet run locally.

## Done-Criteria

1. Reproduce locally: `/bin/bash tests/test_rotate.sh` fails D5 on main.
2. Fix the assertion to accept the optional `--setting-sources <list>` between `--model` and `--settings`, keeping the Stop-hook check at line 354 (do not delete the guard).
3. `make check` green; CI on main green on both legs.

## Verification Step

```bash
/bin/bash tests/test_rotate.sh | tail -3
make check
gh run list --branch main --limit 1 --json conclusion --jq '.[0].conclusion'   # success
```
