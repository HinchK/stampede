---
id: ROT-1
title: "stampede rotate <seat>: fail-closed context reset for one idle non-anchor seat"
type: wayfinder:feature
status: resolved
assignee: arch
blocked_by: none
owns: lib/rotate.sh, lib/cli/stampede-rotate.sh, tests/test_rotate.sh
parent: .herdr-swarm/research/pm-context-hygiene-design.md
---

# ROT-1: manual, fail-closed seat rotation

## Intended Outcome

A human can run `stampede rotate <seat>` and get a seat with a clean context, its standing brief re-delivered from a fresh render, and proof that the reset happened. The library has a real caller (the CLI) from day one. Nothing rotates automatically yet (that is ROT-2).

## Background (council + four fresh-context studies, 2026-12-16)

Reports in `.herdr-swarm/research/`: `ctx-helper.md` (clear mechanics), `ctx-agy-docs.md` (resume packet), `ctx-reviewer.md` (never-rotate cases), `ctx-agy-gh.md` (token sources). The pm design is `pm-context-hygiene-design.md`. Decisions:

- **Uniform restart, not in-place `/clear`.** Exit the agent, wait for the shell prompt (`herdr_pane_wait_ready`), relaunch with `providers_start_agent` (`lib/providers.sh:316`), which keeps `--model`, `--effort`, `--settings` and the worktree cwd. `/clear` through `herdr agent prompt` is not used: `--wait` stalls on local commands, and `agy` and `opencode` have no proven race-free slash path. If the shell prompt does not return in time, fall back to `recycle_seat_pane` (`lib/seating.sh:155`).
- **Non-anchor seats only.** `looper` and `pm` sit in anchor panes (`lib/seating.sh:155-162`). Refuse them with a message that names `STATE.md` and a human-gated restart.
- **No packet in v1.** The brief pointer is the only re-injected input. A resume packet is a later ticket, only if a real loss is observed.
- **Proof of reset:** `agent_session.value` from `herdr agent get <seat>` differs from the value recorded before the exit, checked after the brief is delivered.

## Done-Criteria

1. `stampede rotate <seat> [--dry-run]` in `lib/cli/stampede-rotate.sh`, defining `stampede_cmd_rotate`. `bin/stampede` finds it by convention (`lib/cli/stampede-<cmd>.sh`, `bin/stampede:90`), so it needs no edit. It calls functions in the new `lib/rotate.sh`. `--dry-run` runs every check and prints what it would do, and changes nothing.
2. **Refuse, fail-closed** (any hit or any unanswerable probe refuses, naming the predicate):
   - a lease held by the seat in `leases.json` (the supervisor frees leases only on `integrated|promoted`);
   - a dirty worktree (`git status --porcelain`), or a worktree `HEAD` that is neither an ancestor of `main`/an integration ref nor in `session-verdicts.jsonl` (same test as `lib/hooks/stop-anchor.sh:17-24`);
   - an outstanding gate, review, or queued integration row, or a ticket in `attention.json` `inflight` (reuse `seat_has_outstanding_work`, `lib/attention.py:223`; do not reimplement it);
   - `agent_status` not `idle`/`done`, or a `completion_seq` the supervisor has not harvested;
   - an anchor-pane seat.
3. **Fence:** mark the seat `rotating` in a state file the supervisor and `lib/attention.py` check before dispatch. If that check does not exist in the dispatch path, add it and test it. Under a per-seat lock, as the arbiter does. Release only after step 6.
4. **Snapshot** the pane tail (`herdr agent read <seat> --source recent-unwrapped`) and `old_sid` into `.herdr-swarm/rotations/<seat>-<ts>.log` before exiting the agent (SNAP-1 spirit).
5. **Re-render** the seat's brief from `briefs/*.in.md` plus current config (`lib/briefs.sh`) before delivery, so a changed brief or config takes effect. Then restart and `deliver_brief_nonce`.
6. **Release only on proof:** the seat replies with an anchored `SEAT READY <seat> <head_sha>` line whose sha matches the live `git rev-parse HEAD` of its worktree, and `agent_session.value` differs from `old_sid`. On timeout or mismatch, leave `rotating` set, print the log path, and exit non-zero so the human is told. Never report success without both.
7. **Visible:** one telemetry event `seat.rotate` (outcome, seat, old and new session id) via `lib/telemetry.py`, and a `rotations` counter plus `last_rotated` on the seat's ledger entry.
8. Tests in `tests/test_rotate.sh`, with `herdr` stubbed on `PATH` (the way other suites do): each refusal predicate refuses and changes nothing; a clean seat rotates; a missing `SEAT READY` leaves `rotating` set and exits non-zero; `--dry-run` writes nothing. **One end-to-end case runs the real CLI entrypoint**, so the suite fails if the CLI is never wired to `lib/rotate.sh`.
9. `make check` green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md` (not in `owns:`: report it if it cannot be added).

## Probe first (do before coding, report in the PR)

- Does `agent_session.value` change after exit and `providers_start_agent` for each of `claude`, `agy`, `opencode`? (Reports say it may be empty or stale until the first turn.)
- Does the seat's `--settings` Stop hook still fire after a restart?

Out of scope: any automatic trigger (ROT-2); `looper`/`pm` rotation; a resume packet; token-fill triggers; the lean profile (SEATPROF-1).

## Verification Step

```bash
/bin/bash tests/test_rotate.sh
bin/stampede rotate arch-1-stampede-dev --dry-run   # clean idle seat: prints plan, changes nothing
make check
```
