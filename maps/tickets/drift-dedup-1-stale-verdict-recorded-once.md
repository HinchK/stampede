---
id: DRIFT-DEDUP-1
title: "A stale or unresolvable verdict anchor is recorded once per commit"
type: wayfinder:defect
status: resolved
assignee: arch
owns: loop-bot-herd.sh, tests/test_async_gate.sh
parent: maps/verdict-trust.md
---

# DRIFT-DEDUP-1: one drift row per (ticket, sha, kind)

## Intended Outcome

A `STALE` or unresolvable `ARCH DONE` anchor that stays visible in a pane is recorded once and fed back once. A nudge that is lost is retried until it is delivered. A cleaned-up tree at the same sha is still gated.

## Background

`harvest_verdicts` in `loop-bot-herd.sh` re-reads every pane on each poll. Before the fix, a stale anchor (the gate tree no longer matched the verdict's commit) or an unresolvable one (the seat's worktree missing, or on the wrong branch) appended a new row to `session-verdicts.jsonl` and sent a new worker nudge on every pass. One live ledger held 109 rows for 2 tickets.

The `(ticket, sha)` dedupe excluded `stale`, `invalidated` and `unresolvable` rows on purpose, so that a fixed tree would be gated again. That is what let the repeats through.

The defect was reproduced on `main` at `5d13d85` by the repository audit of 2026-12-08: four `harvest_verdicts` passes over one stale anchor appended four `stale` rows.

The fix was written on 2026-12-06 and sat in a stash until 2026-12-08. It is landed by [VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md) in one commit with [SESSION-1](session-1-session-id-on-ledger-rows.md). Their `owns:` overlap on `loop-bot-herd.sh` on purpose.

## Done-Criteria

Criteria 1, 2 and 4 were revised on 2026-12-09, after the independent review of the pull request that landed this ticket; criterion 1 says how.

1. `_drift_already_recorded TICKET SHA KIND` returns 0 only when the latest record for that commit carries that drift kind **and its nudge was delivered** (the row's `"notified"` is `true`). The harvest then skips the row and the nudge. In pane mode the nudge goes first and the row records whether it was delivered; a lost nudge is retried on the next pass. *(Amended 2026-12-09 after review: the first wording let one lost prompt silence every later pass.)*
2. Headless batches keep one row per attempt: the check returns 1 whenever `_headless_active` is true, so `max_verdict_attempts` still counts each stale verdict. The row is written before the ceiling check there, because the ceiling counts rows.
3. A cleaned-up tree at the same sha is gated. The drift check runs after the tree check, so a passing `gate_tree_matches` still spawns a gate.
4. `tests/test_async_gate.sh`, section 22: three passes over one stale anchor append exactly one row and nudge the worker exactly once; the row is `stale`; a nudge that is lost is attempted again and the two rows read `false,true`; after the stray file is removed, the same sha reaches `green`. The section carries its seeded halves: pane mode (22g) and headless (22e, 22f).
5. One `[Unreleased]` bullet in `CHANGELOG.md`.

## Verification Step

```bash
/bin/bash tests/test_async_gate.sh
make check
```

## Resolution (2026-12-09)

**Landed** in pull request #227, merge commit `114a8ee`. The fix is commit `6a44dc0`, the recovered code unchanged; `cc0e36c` added the delivery rule after review.

**What the code does now.** `_drift_already_recorded` skips a stale or unresolvable anchor only when the latest row for that commit is the same kind *and* was delivered. In pane mode the nudge goes first and the row records `"notified"` as a JSON boolean; `worker_feedback` and `looper_notice` report delivery through a variable, their return status unchanged. A lost nudge is retried on the next pass. Headless mode keeps the row first, because the attempt ceiling counts rows.

**Receipts.**
- Red, with `loop-bot-herd.sh` at its pre-fix state and the tests kept: `tests/test_async_gate.sh` fails `[22a] three passes over one stale anchor append exactly one row (wanted 1, got 3)`.
- Red, with the supervisor at the first reviewed commit and the tests as landed: fails exactly `22h1` to `22h3` (one row, one attempt, no delivery record).
- Green, at `272f099`: `make check` rc 0, lint clean on 77 shell files, all 39 suites; CI on the pull request: macOS 10m30s and Ubuntu 7m40s, both passed.
- The seeded halves are in the suite: 22g (pane), 22e and 22f (headless short-circuit). Section 22 counts the nudge (22d) since section 19 restores the real `worker_feedback`.

**Left open, on the map.** While a prompt keeps failing, the nudge is retried on every pass without a bound. That is on the map's fog, with the missing fact: whether `herdr agent prompt` fails for a blocked or busy seat.
