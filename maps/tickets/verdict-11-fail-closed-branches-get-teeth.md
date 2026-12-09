---
id: VERDICT-11
title: "The supervisor's fail-closed branches get tests that can fail, and an unlocked isolated worktree fails closed"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-8
owns: tests/test_async_gate.sh, tests/test_seating.sh, lib/seating.sh
parent: maps/verdict-trust.md
---

# VERDICT-11: teeth for the fail-closed branches

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

Breaking any of the supervisor's "never trust an unmeasured tree" rules turns a suite red. A live isolated seat whose worktree is unlocked stops the boot with a remedy, instead of being recorded against the root checkout.

## Background

Line numbers are as of `main` at `5d13d85`.

**Mutation runs on 2026-12-08.** Each of these left `tests/test_async_gate.sh` at 142 of 142:

- `resolve_seat_gate` (`loop-bot-herd.sh:271-277`) was made to fall back to `$REPO_DIR` for an isolated seat. That is the thing its comment says would "gate the wrong tree and false-green it".
- The pre-gate `gate_tree_matches` check (`:1003-1012`) was replaced with `if false`.
- The integration-ledger branch of `_ticket_reopened` (`:920-926`) was removed.

The gate-off `skipped` path (`:1068-1073`, `:1086-1089`, "HUMAN EVALUATION REQUIRED") is not asserted anywhere.

On `main` no test asserts a `stale` row. Draft #207 adds one; re-check after [VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md) and keep whichever assertion is still missing.

**The unlocked worktree.** `lib/seating.sh:234-242`: for a present, live, isolated seat the worktree is found by its `locked seated: <name>` mark. Without the lock the match is empty, `seat_cwd` stays empty, and the ledger records the root checkout with `isolated: true`. An interrupted teardown produces exactly that: `lib/lifecycle.sh:539-544` unlocks before pruning, and a refused salvage leaves the worktree in place. Every later verdict from that seat then gates the root, misses the sha, and is fed back as stale. `dispatch_sync_worker` skips it (`loop-bot-herd.sh:1307`). `tests/test_seating.sh` has no present, live, isolated cell (B at `:149-163` is non-isolated; J at `:279-294` is absent and isolated).

Decided with the driver on 2026-12-08: fail closed, with the one-line remedy.

## Done-Criteria

1. Seeded pairs in `tests/test_async_gate.sh`, each built with `tests/helpers/seed.sh`:
   - an isolated seat whose worktree is missing, or on the wrong branch: `unresolvable`, no gate spawned, never the root;
   - a dirty or moved tree at harvest: a `stale` row and worker feedback;
   - a `conflict` or `integration_red` ledger row followed by a new-sha verdict: a new `green` row;
   - gate off: `skipped` recorded, the human message printed, no gate.
2. `lib/seating.sh`: when the seat is live and isolated and the worktree is present but not locked with `seated: <name>`, `seat_boot` returns non-zero with a message of this shape: `worktree <path> is not locked to seat <name>; run: git worktree lock --reason "seated: <name>" <path>`. No ledger row is written for that seat. The boot then follows its existing dead-seat path: fail closed for a critical seat, warn for the rest.
3. Cell K in `tests/test_seating.sh`: a seeded live agent, `SEAT_WORKTREE_<seat>=1`, the worktree present and unlocked. Expect a non-zero return, the remedy text, and no isolated row in `seats.json` that points at the root.
4. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: production changes to `resolve_seat_gate`, `harvest_verdicts` or `_ticket_reopened`. They are believed correct. A seeded pair that will not go red is a finding for the resolution, not a fix.

## Verification Step

```bash
/bin/bash tests/test_async_gate.sh && /bin/bash tests/test_seating.sh
# each seeded pair: under with_seeded_defect the named cell is red; without it, green
make check
```
