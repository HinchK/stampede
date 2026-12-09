---
id: VERDICT-8
title: "A refused enqueue is not green"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-4
owns: loop-bot-herd.sh, tests/test_async_gate.sh
parent: maps/verdict-trust.md
---

# VERDICT-8: a refused enqueue is not green

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

When the arbiter refuses to queue a green verdict, the ticket is not retired. The worker and the looper are told why. The next harvest tries again.

## Background

Line numbers are as of `main` at `5d13d85`.

- `loop-bot-herd.sh:639-646`: in `_review_directives`, an `ENQUEUE` line calls `arbiter_enqueue`. On failure it calls `warn` and nothing else, and the function returns 0.
- `:461-462` and `:475`: the gate reap has already set `suite_ok="green"` and appends the verdict row.
- `:970-973`: any `green` row retires the ticket for good.
- `:1286-1289`: a lease frees only on `integrated` or `promoted`.
- `lib/arbiter.sh:250-255`: `arbiter_enqueue` refuses a sha that another ticket holds (ARB-DUP-1) and records nothing. A transient failure (queue lock timeout, a failed `mktemp`) is refused the same way.

So when two tickets finish in one commit, the second enqueue is refused, and that ticket is filed green, never queued, never re-gated, its lease never released. The only trace is one warning line.

Decided with the driver on 2026-12-08: a refused enqueue is a non-conclusive outcome; the worker and the looper are told; the lease stays; the next harvest retries.

## Done-Criteria

1. The `ENQUEUE` branch returns non-zero when `arbiter_enqueue` fails, and the caller records the outcome as `enqueue_refused` instead of `green`, carrying the arbiter's refusal text. An `enqueue_refused` row is non-conclusive: it does not retire the ticket and does not release the lease.
2. The worker is told through `worker_feedback` and the looper through `looper_notice`, each quoting the arbiter's line. For ARB-DUP-1 that line names the holding ticket.
3. Because the row is non-conclusive, `(ticket, sha)` dedup lets the next harvest see the same verdict and enqueue again. A repeated refusal with the same text is recorded without repeating the feedback.
4. In headless batches a refused enqueue counts as a verdict attempt toward `max_verdict_attempts`, and dead-letters at the ceiling with the refusal text as the reason. If that needs a change in `lib/headless.sh`, which is not in `owns:`, stop and report it.
5. Seeded pairs in `tests/test_async_gate.sh`: a queue already holding the sha under another ticket (expect `enqueue_refused`, no `green` row, the lease still held, one worker feedback); the conflict cleared before the next harvest (expect a `green` row and a queued record).
6. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: changing ARB-DUP-1; the CAS loser (`retry`), which is [VERDICT-9](verdict-9-bound-base-branch-and-cas-retry.md).

## Verification Step

```bash
/bin/bash tests/test_async_gate.sh
grep -n 'enqueue_refused' loop-bot-herd.sh | head
make check
```
