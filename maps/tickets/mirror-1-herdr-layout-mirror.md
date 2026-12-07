---
id: MIRROR-1
title: "stampede mirror: copy one herdr workspace layout into Herdr.app as idle shells"
type: wayfinder:task
status: resolved
assignee: arch
blocked_by: FAKE-1, HYG-1
owns: lib/cli/stampede-mirror.sh, lib/mirror.sh, lib/mirror_plan.py, tests/test_mirror.sh, tests/lib/fake_herdr_app.py, tests/lib/fake_herdr.py, Makefile, CHANGELOG.md, docs/lib-guide.md, CONTEXT.md, docs/adr/0021-layout-mirror-create-label-replay.md, docs/adr/README.md
---

# MIRROR-1: the layout mirror

Cut 2026-12-06 from the approved [herdr layout mirror design](../../docs/superpowers/specs/2026-12-06-herdr-layout-mirror-design.md) (draft `c5d872b`, approval `7f4a905`; spec §8 binds where it differs from §1–§7). Implementation plan: [2026-12-06 herdr layout mirror](../../docs/superpowers/plans/2026-12-06-herdr-layout-mirror.md).

One ticket, because the command is one seam: the planner, the build and the suite prove each other, and a partial mirror command is worse than none.

Partition: at cut time `tests/lib/fake_herdr.py` and `Makefile` overlapped FAKE-1, and `CHANGELOG.md` and `docs/lib-guide.md` overlapped HYG-1 — both pull requests merged (FAKE-1 `7df32c2`, PR #194; HYG-1 PR #199) with their tickets still open, which is what `blocked_by` records. Both were resolved on `main` before work began (`d628556`, `78ad9c9`), so the partition check is clear and this ticket builds on what they left.

## Intended Outcome

`stampede mirror <herdr-workspace-id> [--dry-run]` reads one `herdr` workspace with four read-only calls and builds the same structure in Herdr.app: a space named after the workspace, the same tabs in the same order, the same panes in the same places, and one idle login shell per pane in that pane's folder. Every created terminal carries the labels `stampede.mirror.ws` and `stampede.mirror.pane`, written at once. Exit `0` built and verified, `1` refused or failed, `2` usage.

Nothing runs, moves, is typed or is closed, and no file is written. The `herdr` workspace is only read.

## Background

A swarm seated in `herdr` is invisible in Herdr.app. They are two programs with two cores and separate sockets, and a terminal cannot move between them. Two facts shape the design (spec Appendix A):

- Herdr.app places several `hc run` shells as a row of shrinking columns, so the arrangement is replayed with `pane.split` from the layout that `herdr pane layout` reports.
- A split pane inherits the folder of the pane it split from, so a folder is set by an `--argv` wrapper before the shell starts. Nothing is ever typed.

The planner rebuilds the split tree and has to round by herdr's rule: half away from zero on a 32-bit product. Python's own `round` misplaced 182 of 1,297 random layouts (A.11).

## Done-Criteria

1. **Planner** `lib/mirror_plan.py`: pure, standard library only, one JSON object in on stdin and one out on stdout (spec §4.D). Herdr's rounding rule is pinned in a comment. A malformed layout exits `1` with a one-line reason. All eight planner cases of spec §5 pass.
2. **Command**: `lib/cli/stampede-mirror.sh` (thin wrapper, `stampede_cmd_mirror`) and `lib/mirror.sh` (the policy). They follow spec §4.B to §4.G: order of work, read rules, Herdr.app checks and build steps, plan output, verification and invariants. Bash 3.2 floor. Every external command's exit status is checked.
3. **Failure path** (review item 7): a failed step stops the run and exits `1`. Labels already written stay. The message names the space and its id, says how many panes were created, and prints `herdr-app do space.close --id <space id> --confirmed true`. The mirror never runs that command. A second run is refused while the first mirror's terminals are live.
4. **Suite** `tests/test_mirror.sh`: the ten end-to-end cases of spec §5, on a new `tests/lib/fake_herdr_app.py` behind two shim names. `tests/lib/fake_herdr.py` gains `pane layout` only, and no other suite changes. The suite never reaches a real `herdr`, Herdr.app or core.
5. **Docs riders**: the `Makefile` `py_compile` list gains `lib/mirror_plan.py` and `tests/lib/fake_herdr_app.py` (review item 8; the test list is a wildcard, so the suite joins by itself). `CHANGELOG.md` gets an `[Unreleased]` entry. `docs/lib-guide.md` gets a row and a section for each new module. ADR 0021 records the three decisions. `CONTEXT.md` gets the entry "Layout Mirror" with its `_Avoid_` line.
6. **Mutation receipts** in this ticket, with command output: each of the four mutations in spec §5 fails the case it is named for.
7. **Live receipts** in this ticket, before it is resolved: R1, a real `herdr pane layout` capture (closes A.10, the one thing never observed live); R2, a real run with `hc ls --label` and `herdr-app shot`. Both read a live `herdr` session, so both wait for the operator's word.

## Verification Step

```bash
bash tests/test_mirror.sh
make test                               # every suite, native, under /bin/bash
scripts/ci-local.sh --gnu-sim --strict   # lint at the CI pin
```

## Receipts (2026-12-06)

**Suites and gates** (each line from a real run on this branch):

- `bash tests/test_mirror.sh` → `118 passed, 0 failed`; the green run's stderr is empty (audited — see the note below on why that is a check)
- the same suite with `MIRROR_TEST_JQ=/usr/bin/jq` (jq 1.7.1, older than a package manager's) → `118 passed, 0 failed`
- `make test`, native macOS under `/bin/bash` 3.2 → `All suites green (39)`, rc 0 — `test_mirror.sh` joined the wildcard list by itself
- the six suites that share the fake herdr, after its `pane layout` answer was added: `test_seating`, `test_seat_fallback`, `test_seat_missing`, `test_frontier_launch`, `test_preflight_hygiene`, `test_layout_engine` — all exit 0
- `shellcheck lib/mirror.sh lib/cli/stampede-mirror.sh` — 0 findings at any severity on shellcheck 0.12.0, which is stricter than the CI pin; `shellcheck --severity=warning tests/test_mirror.sh` clean
- `scripts/ci-local.sh --gnu-sim --strict`: lint at the CI pin v0.11.0 inside the GNU-sim image → `Lint clean (77 shell files: 36 strict, 41 warnings-bar)`. The suite sweep inside the image then stopped at its first suite, `tests/test_arbiter.sh` — `fatal: cannot change to '/tmp/test-arb-93-NLbV/repo': No such file or directory` — a container-only, load-dependent scratch-dir race that also fails on the untouched `origin/main` at `9ccb249` (same signature, `/tmp/test-arb-7-2jIf/repo`), so it predates this branch and lives in files another session is working on; it is not this ticket's to fix. `tests/test_mirror.sh` run alone in the same image → `118 passed, 0 failed`, rc 0, empty stderr
- `make version-check` → `version-check: 0.6.1 == [0.6.1] ✓`
- the guide's truth bar, checked against the tree: coverage table == `ls lib/*.sh lib/*.py lib/cli/*.sh` (37 == 37), and every public function of the three new modules is named in its section

**The four mutations the spec names** (each applied once, suite run, then `git checkout --` the file; the restore re-verified 118/0):

1. the planner's sort reversed → `✗ planner 1: a 2×2 tab` — `5 passed, 4 failed`
2. Python's own `round` in place of herdr's rule → `✗ planner 8: rounding — a 25-cell height splits at row 13` — `4 passed, 5 failed`
3. the pane-count comparison made vacuous (`if false`) → `✗ e2e 9: a pane_count that disagrees with pane list (rc) (want rc=1, got rc=0)` — `76 passed, 2 failed`
4. a tab's label moved away from its creation → `✗ e2e 5: every creation is followed at once by its label` and `✗ e2e 6: the labels already written stay (want 4, got 2)` — `104 passed, 13 failed`

**Eight more**, same method:

5. the split's wrapper `argv` dropped → `✗ e2e 3: an odd folder arrives as one argv element, byte for byte` — `114 passed, 4 failed`
6. the close command never printed → `✗ e2e 6: the message prints the close command` — `115 passed, 3 failed`
7. `--focus false` left off → `✗ e2e 1: every argument of space.new is exact` — `115 passed, 3 failed`
8. a pane outside the split tree accepted → `✗ planner 9: a pane outside the split tree is refused` — `116 passed, 2 failed`
9. the planner refusing a `zoomed` tab → `✗ zoomed: a zoomed tab plans like the same tab unzoomed` — `115 passed, 2 failed`
10. the relative-folder refusal removed → `✗ e2e 9: a relative folder` — `116 passed, 1 failed`
11. the per-pane verification removed → `✗ e2e 7: a label on the wrong pane fails verification` — `114 passed, 3 failed`
12. `foreground_cwd // ""` replaced by jq's `//` → `✗ e2e 4: a pane with both fields uses foreground_cwd` — `113 passed, 4 failed`

**Two notes a reviewer should read:**

- The first form of mutation 3 (`!= -1`) made the check always-refuse: the suite went red on twenty collateral cells while the named cell stayed green — a false receipt, caught because the named cell was absent rather than red. Replaced with the vacuous form above. A "check removed" mutation must disable, not invert.
- `count_is` was called three times before it was defined: under `set -u` without `set -e` those cells printed nothing and the suite read green at 114/0 while three checks did not exist. Found because mutation 4's receipt failed to appear. Fixed; a green run's stderr is now audited empty, and the count went 114 → 118.

**R1 — a live `herdr pane layout` capture (2026-12-06, workspace `w2C` `_FortBLAST`, tab `w2C:t3`, anchor pane `w2C:p14`):**

```json
{"area":{"height":54,"width":121,"x":0,"y":0},"zoomed":false,
 "panes":[{"pane_id":"w2C:p14","rect":{"x":0,"y":0,"width":61,"height":27}},
          {"pane_id":"w2C:p13","rect":{"x":0,"y":27,"width":61,"height":27}},
          {"pane_id":"w2C:pZ","rect":{"x":61,"y":0,"width":60,"height":27}},
          {"pane_id":"w2C:p0","rect":{"x":61,"y":27,"width":60,"height":27}}],
 "splits":[{"id":"split_0_root","direction":"right","ratio":0.5,"rect":{"x":0,"y":0,"width":121,"height":54}},
           {"id":"split_1_0","direction":"down","ratio":0.5,"rect":{"x":0,"y":0,"width":61,"height":54}},
           {"id":"split_2_1","direction":"down","ratio":0.5,"rect":{"x":61,"y":0,"width":60,"height":54}}]}
```

Closes A.10 exactly as assumed: `splits[].rect` are whole regions in preorder (root, first side, second side), and every pane rect's origin equals its region's origin. The tab also exercises the rounding pin live: width 121 at ratio 0.5 → first child 61, second 60 (half away from zero); Python's `round` would mirror this tab wrongly. And it caught a real bug: live pane ids already carry the workspace (`w2C:p14`), so ids must pass through verbatim — fixed in `06eff4b`, with the suite's seed brought to the same convention.

**R2 — a real run (2026-12-06, Herdr.app open, `stampede mirror w2C` from this branch):**

- exit `0`; last line `mirrored 13 panes into space _FortBLAST (sp57c03e48bd04aec736c5e32709914f16)`; the verification printed one `✓` line per pane (`w2C:p1 → t2k … w2C:pX → t2z`).
- `hc ls --label stampede.mirror.ws=w2C --json` → **13 live terminals** (hidden_finished 7, the earlier closed half-build).
- `herdr-app shot`: the space shows 4 tabs with the workspace's exact tab names; tab 1 (`1 · _FortBLAST`) shows its single pane; tab 2 shows a **2×2 grid**, the bottom-left pane in `~/_FortBLAST/.herdr-swarm/worktrees/helper-stampede` on its swarm branch — matching the plan line for `w2C:p13`. Shots: `mirror-r2c.png`, `mirror-r2-2x2.png` (kept in the session's visualization folder).
- The first live attempt stopped cleanly at the exit guard (`herdr-app ls` answers `tabs[].terminals[]`, not the fake's invented `tabs[].panes[]`) and printed the close command; the half-built space was closed with that command and the shape fixed in `5392249` — the guard and the refusal both did their jobs on a real failure.
- The mirrored space is left open for the operator to look at; closing it (`herdr-app do space.close --id sp57c03e… --confirmed true`) is the operator's act, and until then a second mirror of `w2C` is refused.

Resolved 2026-12-06 on the branch; the pull request carries this state. Nothing merged: the merge is the operator's word.
