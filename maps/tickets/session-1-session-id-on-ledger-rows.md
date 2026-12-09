---
id: SESSION-1
title: "Verdict and integration rows carry the telemetry session id, and each dispatch logs its prompt size"
type: wayfinder:defect
status: resolved
assignee: arch
owns: lib/arbiter.sh, loop-bot-herd.sh, tests/test_arbiter.sh, tests/test_partition.sh
parent: maps/verdict-trust.md
---

# SESSION-1: the session id on every ledger row

## Intended Outcome

Every verdict row and every `integration.jsonl` row carries the project's telemetry `session_id`, and each `loop-bot-herd.sh dispatch` writes a `dispatch.prompt` event with its measured prompt size. The traces, verdicts and queue written under one state directory can then be joined on one key. A failed session-id mint never blocks a ledger write: the field is left out.

## Background

Before the fix, `_verdict_evidence` in `loop-bot-herd.sh` wrote the host, the pid and the gate-log hash, and `_arb_verdict_record` in `lib/arbiter.sh` wrote the same fields through `jq`. Neither carried the session, and the queue rows carried none. A ledger row could not be tied to the trace of the run that produced it.

`telemetry_session_id STATE_DIR` (`lib/common.sh`) already minted or read `<state>/telemetry-session`. Nothing used it for ledger rows.

The prompt size is measured in bytes, not characters, because the PTY buffer limit it stands in for is a byte limit.

The fix was written on 2026-12-06, for the `army score` prompt-size proxy, and sat in a stash until 2026-12-08. It is landed by [VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md) in one commit with [DRIFT-DEDUP-1](drift-dedup-1-stale-verdict-recorded-once.md). Their `owns:` overlap on `loop-bot-herd.sh` on purpose.

## Done-Criteria

Criteria 1 and 4 were revised on 2026-12-09, after the independent review of the pull request that landed this ticket; criterion 1 says how.

1. Queue rows: `_arb_queue_write` adds `session_id` to each `record` row and each `enqueue` row. A caller-supplied `session_id` wins. The id is minted only for those two operations and for the verdict record; a failed mint leaves the field out and never blocks the write, and a row that is not a JSON object is refused. *(Amended 2026-12-09 after review: the mint used to run for every queue operation, untolerated.)*
2. Verdict rows: `_arb_verdict_record` adds `session_id`; the supervisor's `_verdict_evidence` adds it whenever `SESSION_ID` is set.
3. `cmd_dispatch` logs a `dispatch.prompt` event carrying `prompt_bytes` for the dispatched ticket. When no ticket was passed, the name is read from the brief's frontmatter.
4. Tests: `tests/test_arbiter.sh` 2e (the verdict rows and every integration row carry the id), 2f (a failed mint blocks no write and leaves no empty id), 2g (a caller-supplied id wins; a non-object row is refused) and 2h (the seeded half); `tests/test_partition.sh` 17a2 (the dispatch trace carries `prompt_bytes` and the id) with its seeded halves 17a3 and 17a4; `tests/test_async_gate.sh` 1f6 with its seeded halves 1f7 and 1f8 (the supervisor's own reaped rows carry the id).
5. One `[Unreleased]` bullet in `CHANGELOG.md`.

## Verification Step

```bash
/bin/bash tests/test_arbiter.sh && /bin/bash tests/test_partition.sh
make check
```

## Resolution (2026-12-09)

**Landed** in pull request #227, merge commit `114a8ee`. The fix is commit `6a44dc0`, the recovered code unchanged; `db05699` made the mint safe after review.

**What the code does now.** `record`, `enqueue` and `_arb_verdict_record` add the project's telemetry `session_id` to the row, and a caller-supplied id wins. The id is minted only in those three places: a failed mint leaves the field out and never blocks the write. A row that is not a JSON object is refused. Each `loop-bot-herd.sh dispatch` logs a `dispatch.prompt` event with its measured size in bytes.

**Receipts.**
- Red, with `lib/arbiter.sh` at its pre-fix state and the tests kept: `tests/test_arbiter.sh` fails the three `session_id` assertions in 2e, and `tests/test_partition.sh` fails `[17a2] no dispatch.prompt trace`.
- Red, with the arbiter at the first reviewed commit and the tests as landed: with the session file's path replaced by a directory, `_arb_set_status` returned 1 and the `integration_red` outcome stayed `queued`; `_arb_verdict_record` returned 1; `arbiter_enqueue` wrote `"session_id": ""`; a `null` row was accepted.
- Green, at `272f099`: `tests/test_arbiter.sh` 180 passed; `make check` rc 0, lint clean, all 39 suites; CI on the pull request passed on both legs.
- The seeded halves are in the suites: 2h, 17a3 and 17a4, 1f7 and 1f8.

**Left open, on the map.** `telemetry_session_id` re-mints the id when the file is empty and two processes can race the mint, so the supervisor's rows and the arbiter's rows can end up with different join keys. `army score`, the named consumer of `prompt_bytes`, is outside this repository and was not exercised.
