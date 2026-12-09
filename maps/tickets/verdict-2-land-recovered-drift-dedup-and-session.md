---
id: VERDICT-2
title: "Land the recovered supervisor work: DRIFT-DEDUP-1 and SESSION-1, each with a ticket file"
type: wayfinder:defect
status: resolved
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

## Resolution (2026-12-08 and 2026-12-09)

**Landed.** Pull request #227, "fix: record a stale verdict once per commit, and carry the session id on ledger rows (DRIFT-DEDUP-1, SESSION-1)", merged as `114a8ee` with `272f099` as its second parent. Draft #207 is closed. Its branch is kept for [VERDICT-3](verdict-3-seat-brief-policy.md), which takes the brief-policy commit `c80e3e4`.

**How each criterion was met.**

1. `DRIFT-DEDUP-1` and `SESSION-1` were cut on `main` in `ba9c460`, revised on the branch after review, and are resolved with their own receipts.
2. The recovered commit `bf1f01b` was cherry-picked onto `main` unchanged as `6a44dc0`. The pull request body names both tickets and says the work was recovered from a stash.
3. *The review was not the seated reviewer loop.* No swarm was live: the `herdr` daemon is down on the driver's machine. An independent reviewer, a read-only sub-agent with none of this session's context, read the diff against the two tickets twice and wrote its findings on the pull request. Round one, at `dec12f6`: "ready to merge, with fixes", four Important and seven Minor. Round two, at `cc0e36c`: "ready to merge, yes", each of the four resolved. Their substance is recorded below.
4. Both CI legs ran and passed on the head that merged: macOS 10m30s, Ubuntu 7m40s.
5. Merged; the three tickets resolved in the commit after the merge.
6. Two `[Unreleased]` bullets, one per ticket.

**What review changed.** The recovered code was right about the defect and wrong about two edges. The session-id mint ran for every queue operation and was not tolerated, so a failed mint could stop the drain from recording a RED integration outcome (`db05699`). A nudge that was lost was never retried, because the row was written before the nudge and the skip keyed on the row (`cc0e36c`). The section 22 test never exercised the nudge it described: section 19 deleted `worker_feedback` instead of restoring it. The red halves of the regression pairs existed only in the pull request body; they are in the suites now.

**Gate.** At `272f099`: `make check` rc 0, `Lint clean (77 shell files: 36 strict, 41 warnings-bar)`, `All suites green (39)`, 0 failing assertions, under `/bin/bash` 3.2.57; `shellcheck` 0 findings at any severity on both production files. Red receipts for every new assertion are in the two tickets' resolutions.

**After the merge.** Takeable: VERDICT-3. Two questions raised by the review are in the map's fog: the unbounded retry of an undelivered nudge, and the session id splitting mid-run.
