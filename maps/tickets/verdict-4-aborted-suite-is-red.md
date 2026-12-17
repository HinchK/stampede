---
id: VERDICT-4
title: "A suite that aborts is red: a completion sentinel in every EXIT trap, assertions that can fail, timeout as a declared prerequisite"
type: wayfinder:defect
status: in_progress
assignee: arch
blocked_by: VERDICT-2
owns: tests/, CONTRIBUTING.md, lib/preflight.sh
parent: maps/verdict-trust.md
---

# VERDICT-4: an aborted suite is red

## Intended Outcome

On the bash 3.2 floor, a suite that dies before its summary exits non-zero and `make test` says so. No assertion can pass by staying silent. A missing `timeout(1)` is a stated failure, not a skipped section.

## Background

Line numbers are as of `main` at `5d13d85`.

**The exit status.** `tests/test_arbiter.sh:7,27` is the common shape: `set -euo pipefail` and `trap cleanup EXIT`. Under `/bin/bash` 3.2.57 a shell error (an unbound variable under `set -u`, a failed `source`) runs the trap, and the trap's successful `rm -rf` becomes the script's exit status. Reproduced on 2026-12-08, three ways:

- a six-line script dies on an unbound variable and exits 0; bash 5 exits 1 on the same file;
- `tests/test_arbiter.sh` with `echo "$NOPE"` planted right after its trap exits 0, with 22 of 165 assertions run;
- `make test TESTS=tests/test_arbiter.sh` prints `OK` and `All suites green (1)`.

So the Ubuntu leg catches such a death and the macOS leg does not. 34 of 39 suites have an EXIT trap. `tests/test_headless.sh:17-20` documents the quirk and preserves `$?`, which does not help: the trap sees `rc=0`.

**Assertions that cannot fail.** `tests/test_worktree.sh:302-303` and `:328-330` read `[[ … ]] && ok "…"` with no `|| bad`. Mutation runs on 2026-12-08: flattening the nested paths in a salvage, or resetting an adopted branch to its base, left the suite at "79 passed, 0 failed". They are the only content checks on salvage and on branch adoption. 114 lines across the suites have this shape on one line; most are links in multi-line chains that do end in `|| bad`.

**`timeout(1)`.** `tests/test_cli.sh:130-133` symlinks the binary only if it is present. Seven sections (`:183` and following) then skip, and only one prints a skip note. With both binaries hidden the suite prints "38 passed, 0 failed" instead of 79. Those sections are the only end-to-end runs of `bin/stampede headless`. `CONTRIBUTING.md:18-25` does not list `timeout(1)`.

**A flaky test.** `tests/test_arbiter.sh:584-600` starts a drain with `TEST_CMD="sleep 5"`, waits up to five seconds for the lock, then `kill -9`s the drain's pid only. The gate child it started survives, and can still be running when `arbiter_enqueue_and_drain` recovers the lock. On 2026-12-08 the assertion at `:600` ("wanted integrated, got integration_red") failed once on Ubuntu and passed on the re-run.

Why this ticket is first: every other ticket on the map is verified by `make check`.

## Done-Criteria

*(Progress, 2026-12-09: the mechanism is landed on the branch as `6a3cfb5` — the helper `tests/helpers/suite-guard.sh` and its own suite, `tests/test_suite_guard.sh`, 20 assertions, two seeded pairs. The remaining criteria are the application across the suites. A probe corrected the Background: under bash 3.2 the unbound-variable and failed-source deaths carry a PENDING status of 0, so the trap sees rc=0 directly — the trap's last command was never the mechanism.)*

*(Progress, 2026-12-09, second note — the application is landed on this branch (commit after `6b0925e`):)*

- *Adoption: every suite with an EXIT trap wraps it (`suite_guard_wrap`), sources the helper, and arms the flag. Receipt: `make test` green, all 40 suites, on the adoption-only tree.*
- *Criterion 1, one ruling carried from the mechanism: `SUITE_DONE=1` lands immediately before the final status statement (`(( FAIL == 0 ))`), not after it as the criterion's text can read — a failing summary fires `set -e` on the arithmetic, and a flag set only after it would mislabel every failing summary as an abort. The helper's header documents the same.*
- *Criterion 2: `tests/test_suite_guard.sh` §5 (12a–12e). A scratch copy of the real `tests/test_arbiter.sh` with a planted unbound variable exits 1 and is named; the copy sed-reverted to the old bare-trap shape is the control (silent, rc 0 on the 3.2 floor — the false green itself); `make test TESTS=<copy>` prints `✖ FAILED: <copy>`. The pair derives both shapes from the live file, so reverting the adoption in the real suites turns 12a/12b red. File-level sed is the seeding here — the adoption is not a function `with_seeded_defect` could redefine.*
- *The ~70 deliberate early exits: guard exits set `SUITE_DONE=1` first (25 sites across 8 suites) so a deliberate refusal keeps its code without the ABORTED label. Receipt: a scratch `test_headless.sh` without `lib/` printed `suite ABORTED` over its own guard message before the fix; only the guard message and rc 1 after.*
- *Criterion 4: 12 prerequisite skips across 8 suites (briefs, cli_doctor, cli_init, cli_status, providers, quota, standby, telemetry — the last for a bare `python3`) now fail once with the remedy (`brew install jq` / `python >= 3.11 … PYTHON_BIN` / `brew install coreutils`). Receipts: `test_cli_status` under a jq-free PATH went SKIP+ABORTED rc 1 → remedy rc 1; `test_cli` with both timeout binaries hidden went "38 passed, 0 failed" rc 0 (the ticket's own number) → remedy rc 1. `tests/test_async_gate.sh`'s guard pre-exists (`resolve_gate_timeout` at :100, before its headless sections) — verified, nothing to add. `lib/preflight.sh`'s timeout row pre-exists (DOG-15): receipt `✓ timeout found: /opt/homebrew/bin/timeout`. `CONTRIBUTING.md` gains the `timeout(1)` row.*
- *Criterion 3, resolution of the 117-count: 112 of the `&& ok` lines without a same-line `|| bad` are multi-line chains that end in `|| bad` or `|| { bad … }` (verified by lookahead). 5 sites were genuinely toothless, all in `tests/test_worktree.sh` (the two proven sites at §7/§8 plus three same-family content checks in §9): all armed with `|| bad`. Seeded pairs in §8b: `worktree_salvage` seeded to flatten paths, `_wt_add_with_retry` seeded to reset the adopted branch (`worktree add -B`) — both bodies fail under their seeds. Receipt: 84 passed, 0 failed.*
- *Criterion 5: the kill ends the drain's whole tree, gate child included — and the gate is never in the drain's group. Probe receipt: GNU `timeout` (the gate runner) makes itself a new process-group leader (drain pgid 5907, gate pgid 5962), so a group kill on the drain alone cannot reach it. `_drain_tree_kill` kills the drain's group and the gate's; `set -m` makes the drain a leader; the gate records its pid; the production assertion proves the child dead; the §11b seed reverts the function to the old bare pid kill and the child survives. Receipt: 183 passed, 0 failed.*
- *A latent find, out of scope here (production files): `worktree_provision`'s `trap '_wt_unlock …' RETURN` leaks under the 3.2 floor — the trap fires again on the enclosing function's return, so a direct in-function call under `set -u` crashes on the dead local. The suites' call shapes (top level or subshelled) are safe; the §8b bodies subshell the provision calls. A follow-up ticket should clear the trap in `_wt_unlock` (`trap - RETURN`).*
- *Lint: the tail flags need `# shellcheck disable=SC2034` (the reader is the sourced helper — SC2034 does not cross files even with a `source=` directive, probed). The first adoption pass had not been linted; the comments follow `test_suite_guard.sh`'s precedent.*
- *Remaining for the resolve: criterion 6's CI legs — `make check` is green locally; both CI legs must run (macOS leg actually run) once the pull request is open.*

*(Progress, 2026-12-17 — rebased onto `main` at `aca0368`, as `feat/verdict-4-rebased`. Two follow-ups, each red first:)*

- *The two suites `main` gained since the branch forked (`tests/test_hooks.sh`, `tests/test_models_wizard.sh`) adopt the sentinel, and `tests/test_suite_guard.sh` §6 (13a) reads the live `tests/test_*.sh` glob — the one `make test` runs — and fails naming every suite that has an EXIT trap without it, so "every suite" is checked rather than remembered. Receipt: 13a red naming exactly those two before the adoption. Teeth, as a planted unbound death in a scratch copy of each: both exit 1 and are named. The wizard's bare-trap control false-greens (rc 0); the hooks control is already rc 1, because that suite is `set -u` only and on 3.2 an unbound death carries the pending 0 only under `set -e` (probed with the `set` options varied one at a time) — there the sentinel adds the name, not the status.*
- *9a on the Ubuntu leg: the control hard-coded the 3.2 floor's rc 0, and there `/bin/bash` is 5.x, where the old shape already exits 1. The miniature suites now run under the suite's own interpreter (`$BASH`); pinned to `/bin/bash`, a bash 5 run of this suite on macOS said nothing about bash 5. 9a asserts by `BASH_VERSINFO`, the boundary 12d already used. Receipt: `/opt/homebrew/bin/bash tests/test_suite_guard.sh` was `✗ 9a (wanted 0, got 1)` and is now 25 passed, 0 failed; `/bin/bash` is 26 passed, 0 failed (12d is the 3.2-only control). Verified on 3.2.57 and 5.3.20; bash 4.x was not at hand to probe.*

1. One helper in `tests/helpers/`, named to match its neighbours, is used by every suite that has an EXIT trap: a flag set to 0 at the top, set to 1 as the last statement after the final `(( FAIL == 0 ))`, and a trap that exits 1 with "suite ABORTED before its summary" unless the flag is 1. A normal run keeps its exit status.
2. Seeded pair for (1): a planted unbound variable in a scratch copy of one suite makes `/bin/bash` 3.2 exit non-zero, and `make test` names the suite. Use `tests/helpers/seed.sh` (`with_seeded_defect`) the way the existing pairs do.
3. Every `[[ … ]] && ok "…"` line that has no failure branch gets one, starting with the two proven sites. The resolution lists any line left as it is and why.
4. `tests/test_cli.sh` fails once, with the remedy, when neither `timeout` nor `gtimeout` resolves. `tests/test_async_gate.sh` does the same before its headless section, instead of failing later under a misleading label. `CONTRIBUTING.md` lists `timeout(1)` as a prerequisite, and `lib/preflight.sh` gains a `timeout` row. The eight suites that print `SKIP` and exit 0 without `jq` or a `tomllib` Python do the same.
5. `tests/test_arbiter.sh:584-600` ends the drain's whole process group, gate child included, before the recovering drain runs. A seeded pair shows the old shape losing the race.
6. `make check` is green on both CI legs under `/bin/bash`, and the macOS leg has actually run.
7. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: a per-suite bound in the `Makefile`; a parallel `make test`; any production change except the `lib/preflight.sh` row.

## Verification Step

Run in a scratch copy of the tree, never in the seat's own checkout of record:

```bash
sed -i '' '28i\
echo "$NOPE_UNBOUND_VAR_XYZ"
' tests/test_arbiter.sh && /bin/bash tests/test_arbiter.sh; echo "rc=$?"     # expect rc=1
grep -nE '&& ok ' tests/*.sh | grep -vE '\|\| *bad' | wc -l                      # the resolution lists what remains
# hide timeout and gtimeout the way tests/test_cli.sh builds its scratch PATH, then:
/bin/bash tests/test_cli.sh; echo "rc=$?"                                         # expect rc=1 and the remedy
make check
```
