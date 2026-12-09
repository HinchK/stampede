# HANDOFF — VERDICT-4: an aborted suite is red (live)

**Goal:** `maps/tickets/verdict-4-aborted-suite-is-red.md` — completion sentinel in every EXIT-trap suite, `&& ok` lines that can fail, `timeout(1)` / `jq` / tomllib as stated failures, the arbiter kill race closed.
**Branch:** `verdict-4/aborted-suite-is-red` (off `main` @ `4d93758`). Pushed as a PR; nothing merges to `main` without the human.
**Baseline:** `make test` on `main` — 39 suites green, per-suite counts recorded before any edit (arbiter 180, async_gate 155, cli 79, worktree 79…).

## Tasks

- [x] 1. `tests/helpers/sentinel.sh` (`suite_trap`, `suite_done`) + every EXIT-trap suite routed through it
- [x] 2. `tests/test_suite_sentinel.sh`: seeded pairs — planted abort → non-zero, `make test` names the suite
- [x] 3. Failure branch on every `[[ … ]] && ok` line that lacks one; mutation re-runs on `test_worktree.sh` salvage + adoption
- [x] 4. `timeout(1)` / `jq` / tomllib: fail once with the remedy (`test_cli.sh`, `test_async_gate.sh` headless, 8 SKIP suites); `CONTRIBUTING.md`
- [x] 5. `test_arbiter.sh` lock-recovery: kill the drain's whole tree incl. gate child; seeded pair
- [ ] 6. `CHANGELOG.md` `[Unreleased]` bullet (done); `make check` green, counts ≥ baseline (NOT verified — the full run was stopped at the suspension)
- [ ] 7. PR; CI green on both legs (macOS leg actually ran)

**Current task:** none — SUSPENDED 2026-12-09 with the Verdict Trust map, by the driver. Not pushed as a PR.
**Next action on resume:** rebase on `main`, run `make check` under `/bin/bash` and compare per-suite counts with the baseline (expect arbiter 182, new `test_suite_sentinel` 10); then task 7. Exact-path commits only.

Verified so far, each suite alone under `/bin/bash` 3.2: `test_suite_sentinel` 10/10, `test_arbiter` 182/182 three runs in a row with no gate left running, `test_tickets` 30/30, `make lint` clean. With `timeout`/`gtimeout` hidden: `test_cli` rc 1 (38 passed, 1 failed with the remedy), `test_async_gate` rc 1 (132 passed, 1 failed with the remedy). Planted unbound variable after `test_arbiter`'s trap: rc 1, "suite ABORTED before its summary". Whole-statement scan: 673 `&& ok` statements, 0 without a failure branch (the ticket's one-line grep still counts 110 because the `|| bad` sits on the next line).

Note: `lib/preflight.sh` already has a `timeout` row (`pf_check_timeout`, `:121`), so criterion 4's preflight row needs no code.

---

<!-- ARCHIVED: Historical audit handoff from 2026-10-09 (must-fix findings 1-5); preserved for provenance and context. -->

# HANDOFF — audit must-fix 1 to 5

**Goal:** fix findings 1 to 5 of the 2026-10-09 ponytail audit (second, merged report).
**Branch:** `fix/audit-must-fix-1-5` (off `main` @ 8636b62). Pushed for review as a PR. Nothing merges to `main` without the human.

## Tasks

- [x] 1. Arbiter must not gate a stale worktree (`lib/arbiter.sh` `_arb_worktree` + both callers; test in `tests/test_arbiter.sh`)
- [x] 2. Green-retire rule must let a re-verdict through after a review BLOCK or an arbiter hand-back (`loop-bot-herd.sh` `harvest_verdicts`; test in `tests/test_async_gate.sh`)
- [x] 3. Seat names: `looper_notice` and `ARCH_NAME` (`loop-bot-herd.sh:708`, `lib/briefs.sh:79`, `lib/standby.sh:97`)
- [x] 4. `CLI_DIR` unbound when no directory is passed (`herdr-loop-swarm.sh:84`)
- [x] 5. `substitute_template` pastes values into Python source (`lib/briefs.sh:20-42`; test in `tests/test_briefs.sh`)
- [x] 6. `make check`: rc 0 — lint clean (49 files), 21 of 21 suites green, 0 failing assertions
- [x] 7. (beyond the ask, droppable) arbiter telemetry was never written: argument order in `_arb_telemetry`; stuck-worktree stall now emits `arbiter.gate_unavailable`. `make check` rc 0 again, 21 of 21.

**Current task:** none — all done, waiting on human review

**Next action if interrupted:** run the suite of the last ticked task, then continue at the first unticked box. One commit per task, exact paths only (`docs/findings/open-source-landscape.md` is someone else's untracked file — never `git add -A`).

## Notes

- Fix 2 makes a re-verdict after `conflict` / `integration_red` possible, but the worker is still never told about those (audit finding 9, not in this branch).
- Rendered briefs under `.herdr-swarm/briefs/` stay stale until the next `up`.
