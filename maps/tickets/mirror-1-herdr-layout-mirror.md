---
id: MIRROR-1
title: "stampede mirror: copy one herdr workspace layout into Herdr.app as idle shells"
type: wayfinder:task
status: in_progress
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
