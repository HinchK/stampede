---
id: VERDICT-2
title: "Land the recovered supervisor work: DRIFT-DEDUP-1 and SESSION-1, each with a ticket file"
type: wayfinder:defect
status: backlog
assignee: arch
blocked_by: VERDICT-1
owns: loop-bot-herd.sh, lib/arbiter.sh, tests/test_async_gate.sh, tests/test_arbiter.sh, tests/test_partition.sh, maps/tickets/drift-dedup-1-stale-verdict-recorded-once.md, maps/tickets/session-1-session-id-on-ledger-rows.md
parent: maps/verdict-trust.md
---

# VERDICT-2: land the recovered supervisor work

## Intended Outcome

Two changes recovered from a stash on 2026-12-08 are on `main` with a review, each under its own ticket file: a stale verdict anchor is recorded once, and every verdict and integration row carries the telemetry session id.

## Background

Draft pull request #207 (branch `wip/recover-stash-2026-12-06`) holds two commits replayed from a stash made on 2026-12-06 at `78ad9c9`. The work existed on no branch.

Commit `bf1f01b` is the code, and is this ticket:

- **DRIFT-DEDUP-1.** `harvest_verdicts` re-reads every pane on each poll, so a stale or unresolvable `ARCH DONE` anchor that stayed visible appended a new row and a new worker nudge on every pass (109 rows for 2 tickets in one live ledger). `_drift_already_recorded` keeps one drift row per (ticket, sha, kind). A cleaned-up tree at the same sha still gates. Test: `tests/test_async_gate.sh`, section 22.
- **SESSION-1.** Verdict and `integration.jsonl` rows carry `session_id`, and each dispatch logs a `dispatch.prompt` event with its measured prompt size. Tests: `tests/test_arbiter.sh` 2e, `tests/test_partition.sh` 17a2.

Commit `c80e3e4` is the brief policy. It is not this ticket; it is [VERDICT-3](verdict-3-seat-brief-policy.md).

The defect is real: the 2026-12-08 audit reproduced it on `main` independently of the stash. Four `harvest_verdicts` passes over one stale anchor appended four `stale` rows.

`make check` was green on `c80e3e4` (39 suites). The pull request's Ubuntu leg passed. Its macOS leg was cancelled twice without a runner, so the code has never run on macOS CI.

Why it waits for [VERDICT-1](verdict-1-land-the-cursor-docs-stack.md): the Cursor stack edits `loop-bot-herd.sh` in other hunks (#208, #211). Landing the stack first means one rebase.

## Done-Criteria

1. Two ticket files exist, cut from this ticket's Background, each with Intended Outcome, Done-Criteria and Verification Step: `DRIFT-DEDUP-1` in `maps/tickets/drift-dedup-1-stale-verdict-recorded-once.md`, and `SESSION-1` in `maps/tickets/session-1-session-id-on-ledger-rows.md`.
2. `bf1f01b` is rebased onto `main` after VERDICT-1 and opened as a pull request of its own. The body names both tickets and says the work was recovered from a stash.
3. The autonomous reviewer returns PASS, or its findings are answered in the pull request.
4. Both CI legs have run and are green. A macOS leg cancelled as "not acquired" is re-run until it runs.
5. Merged to `main`. Both ticket files are resolved with receipts (pull request, merge commit) in the repository's usual `docs: resolve … with receipts` commit. Draft #207 is closed.
6. One `[Unreleased]` bullet in `CHANGELOG.md` per ticket. See the map's Notes on changelog ownership.

Out of scope: the brief-policy commit (VERDICT-3); splitting `bf1f01b` into two pull requests.

## Verification Step

```bash
grep -n '_drift_already_recorded' loop-bot-herd.sh | head -3        # the function and its two call sites
grep -n 'session_id' lib/arbiter.sh | head -4
/bin/bash tests/test_async_gate.sh && /bin/bash tests/test_arbiter.sh && /bin/bash tests/test_partition.sh
make check
```
