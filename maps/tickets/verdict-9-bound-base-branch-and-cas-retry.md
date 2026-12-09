---
id: VERDICT-9
title: "The base branch is bound, and a CAS loser comes home"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-8
owns: lib/arbiter.sh, lib/profile.sh, lib/cli/stampede-arbiter.sh, lib/cli/stampede-autopilot.sh, lib/cli/stampede-headless.sh, scripts/worktree-sweep.sh, profile.env.example, docs/adr/0019-one-project-slug.md, tests/test_arbiter.sh
parent: maps/verdict-trust.md
---

# VERDICT-9: a bound base, and a way home for `retry`

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

Promote and `init-ref` know which branch is the base without being told, and refuse when they cannot. A record that lost a compare-and-swap is gated again from the new tip, or blocked loudly. It is never stranded.

## Background

Line numbers are as of `main` at `5d13d85`.

**The base.** `lib/arbiter.sh:53` reads `ARB_BASE="${BASE_BRANCH:-$(git rev-parse --abbrev-ref HEAD)}"`. The guard at `:712-715` refuses when the root is "not on `$ARB_BASE`", which is the branch the root is on. `arbiter_init_ref` (`:739-741`) roots the integration ref on the same default. `loop-bot-herd.sh:1410` passes `BASE_BRANCH="${BASE_BRANCH:-}"`. `lib/cli/stampede-arbiter.sh` and `lib/cli/stampede-autopilot.sh` never set it.

So with the root on a side branch, `promote --confirm` fast-forwards that side branch and records `promoted` while the base never moves. `init-ref` run from an experiment roots the integration line on unreviewed commits. A detached `HEAD` passes the guard too. The audit pass reproduced the side-branch promote on 2026-12-08.

`scripts/worktree-sweep.sh` derives the base its own way (`origin/main`, `main`, `master`, `HEAD`).

**The loser.** `lib/arbiter.sh:134` writes `status:"retry"` when the CAS update loses. The drain loop (`:357`) selects `queued` only, and nothing in `lib/`, `scripts/` or the supervisor reads `retry`. The ticket is already retired green (`loop-bot-herd.sh:970-973`), so it is never re-gated. Its lease stays held (`:1286-1289`), and overlapping tickets stay parked. The comment at `:388-392` still calls the loser "still queued".

**The enqueue.** `arbiter_enqueue` (`lib/arbiter.sh:230-269`) never reads the integration ref and appends a queued record even when the ref does not exist; only `drain` (`:371-381`) and `promote` (`:677-680`) refuse. `CONTEXT.md` §14 used to say that "all drain and enqueue operations must fail closed" when the ref is missing; the Cursor stack narrowed that sentence to the code on 2026-12-08. The narrowing was accepted as true, and this ticket gives the code the teeth the old sentence described.

Decided with the driver on 2026-12-08: the base is recorded in `profile.env` by `ensure_profile`; `retry` is re-gated from the new tip, up to two attempts, then blocked with a hand-back.

## Done-Criteria

1. `lib/profile.sh`: `ensure_profile` writes `BASE_BRANCH` to `profile.env`. The value is `origin/HEAD` where it resolves, else the repository's default branch, else nothing. An existing `profile.env` without the key is treated as unset.
2. `lib/arbiter.sh`: `_arb_cfg` reads `BASE_BRANCH` from the environment or the profile, and has no current-branch default. `arbiter_promote` and `arbiter_init_ref` refuse when it is unset or the root is detached. The message names the remedy: set it in `profile.env`. An explicitly passed `BASE_BRANCH` still wins.
3. `lib/cli/stampede-autopilot.sh`, `lib/cli/stampede-arbiter.sh`, `lib/cli/stampede-headless.sh` and `scripts/worktree-sweep.sh` read the same value. None of those four keeps a private `origin/main` or `master` guess. `profile.env.example` documents the key. `loop-bot-herd.sh:1410` keeps its empty default, which is now harmless; the two `origin/main` reads in that file (`:1097`, `:1463`) are left for a later ticket.
4. The drain: a `retry` record is re-gated from the current integration tip, at most two times. After that it is marked `blocked`, the worker gets the hand-back message (`arbiter_handback_feedback`), and the looper is told. The stale comment at `:388-392` is corrected.
5. Seeded pairs in `tests/test_arbiter.sh`: root on another branch (expect rc 1, the refusal text, no `promoted` row, the ref unmoved); detached root (expect rc 1); `init-ref` with no base (expect rc 1); a forced CAS loss followed by another drain (expect the record to reach `integrated`, or `blocked` with a hand-back after two attempts).
6. ADR 0019 gains a dated amendment: the base branch is resolved the same fail-closed way as the integration ref.
7. `arbiter_enqueue` refuses when the integration ref does not exist, printing the same `init-ref` remedy the drain prints, so the rule in `CONTEXT.md` §14 holds at enqueue as at drain and promote. A seeded pair in `tests/test_arbiter.sh`: enqueue with the ref missing (expect rc 1, no row appended, the remedy on stderr); the same enqueue after `init-ref` (expect a queued row). If `loop-bot-herd.sh` treats the refusal in a way this ticket cannot reach, hand that line to [VERDICT-8](verdict-8-refused-enqueue-is-not-green.md) in the resolution instead of editing the file.
8. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`. If `docs/user-guide.md`'s promote paragraph needs new wording, hand it to [VERDICT-12](verdict-12-docs-remainder.md) in the resolution.

Out of scope: renaming or moving existing integration refs; pushing anything; the supervisor's unpushed-count helper.

## Verification Step

```bash
/bin/bash tests/test_arbiter.sh
grep -n 'BASE_BRANCH' lib/arbiter.sh lib/profile.sh lib/cli/stampede-autopilot.sh scripts/worktree-sweep.sh | head
grep -n '"retry"' lib/arbiter.sh          # a reader exists now
make check
```
