---
id: DRIFT-DEDUP-1
title: "A stale or unresolvable verdict anchor is recorded once per commit"
type: wayfinder:defect
status: in_progress
assignee: arch
owns: loop-bot-herd.sh, tests/test_async_gate.sh
parent: maps/verdict-trust.md
---

# DRIFT-DEDUP-1: one drift row per (ticket, sha, kind)

## Intended Outcome

A `STALE` or unresolvable `ARCH DONE` anchor that stays visible in a pane is recorded once and fed back once. A cleaned-up tree at the same sha is still gated.

## Background

`harvest_verdicts` in `loop-bot-herd.sh` re-reads every pane on each poll. Before the fix, a stale anchor (the gate tree no longer matched the verdict's commit) or an unresolvable one (the seat's worktree missing, or on the wrong branch) appended a new row to `session-verdicts.jsonl` and sent a new worker nudge on every pass. One live ledger held 109 rows for 2 tickets.

The `(ticket, sha)` dedupe excluded `stale`, `invalidated` and `unresolvable` rows on purpose, so that a fixed tree would be gated again. That is what let the repeats through.

The defect was reproduced on `main` at `5d13d85` by the repository audit of 2026-12-08: four `harvest_verdicts` passes over one stale anchor appended four `stale` rows.

The fix was written on 2026-12-06 and sat in a stash until 2026-12-08. It is landed by [VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md) in one commit with [SESSION-1](session-1-session-id-on-ledger-rows.md). Their `owns:` overlap on `loop-bot-herd.sh` on purpose.

## Done-Criteria

1. `_drift_already_recorded TICKET SHA KIND` returns 0 when the latest record for that commit already carries that drift kind. The harvest then skips the row and the nudge.
2. Headless batches keep one row per attempt: the check returns 1 whenever `_headless_active` is true, so `max_verdict_attempts` still counts each stale verdict.
3. A cleaned-up tree at the same sha is gated. The drift check runs after the tree check, so a passing `gate_tree_matches` still spawns a gate.
4. `tests/test_async_gate.sh`, section 22: three passes over one stale anchor append exactly one row. The row is `stale`. After the stray file is removed, the same sha reaches `green`.
5. One `[Unreleased]` bullet in `CHANGELOG.md`.

## Verification Step

```bash
/bin/bash tests/test_async_gate.sh
make check
```
