# Herdr Layout Mirror — As-Built Plan (MIRROR-1)

**Status:** executed 2026-12-06 on the branch `mirror-1/herdr-layout-mirror`, on the operator's
direct instruction to build it out. This file is the record of what was built and how each
piece was verified; it was written as built, not as a proposal.

**Goal:** `stampede mirror <herdr-workspace-id> [--dry-run]` copies one `herdr` workspace's
layout into Herdr.app as idle shells: the same tabs, the same pane arrangement, one login
shell per pane in its folder.

**Spec:** [2026-12-06 herdr layout mirror design](../specs/2026-12-06-herdr-layout-mirror-design.md)
— approved with no amendments; §8 binds. **Ticket:** [MIRROR-1](../../../maps/tickets/mirror-1-herdr-layout-mirror.md).

**A note on how this was built.** A first prototype of all seven files had been built and
verified outside the repository, and was deleted from `/tmp` by another session before it
could be committed. The files on this branch were rewritten from the approved spec and the
lost suite's design, in the task order below, test-first at every boundary, and every gate
was re-run on the result. Nothing from the lost prototype is claimed as verified here.

## Task order as executed

Each task's suite insert went in first and was run red before its code was written, then
green, then linted, then committed — with one exception noted in the receipts.

| Task | Commit | What landed |
|---|---|---|
| 0 — branch, worktree, ticket | `7b23c37` | worktree `/Users/hinchk/Fun/stampede-mirror-1`, branch from `main`; ticket `in_progress`; partition check clean (FAKE-1 and HYG-1 had been resolved on `main` by then) |
| 1 — the planner | `c584d14` | `tests/test_mirror.sh` v1 (8 planner cells, red) then `lib/mirror_plan.py` (green 9/0) |
| 2 — the fakes | `11d9145` | `tests/lib/fake_herdr_app.py` (one program behind the `herdr-app` and `hc` shims), the shared fake herdr's `pane layout` answer, `Makefile` `py_compile`; 28/0; the six suites that share the fake herdr stay green |
| 3 — the read side | `a3f0853` | `lib/cli/stampede-mirror.sh` and `lib/mirror.sh` v1: tools, read, checks, plan, dry run, every refusal; 78/0, and the same 78/0 under `/usr/bin/jq` 1.7.1 |
| 4 — the build side | `a7fb41c` | the build functions and the final `mirror_run`: space, tabs, splits, labels at once, verification; 118/0 |
| 5 — riders and gates | (this commit) | `CHANGELOG.md`, `docs/lib-guide.md` (37 files, three sections), ADR 0021 + index row, `CONTEXT.md` §17, the receipts below |

## Global constraints honored

- Exit codes 0/1/2 as the spec's §4.A; `-h`/`--help` exit 0.
- The bash 3.2 floor: no associative arrays, no `mapfile`; every external command's exit
  status is checked.
- `herdr` sees only `workspace list`, `tab list`, `pane list`, `pane layout`. The only
  writes anywhere are `do space.new`, `do tab.new`, `do pane.split` and `hc label`.
- `space.new` and `tab.new` always pass `--focus false`; an empty name is omitted.
- Every terminal is labelled immediately after the command that creates it; the labels are
  the record and the already-mirrored check.
- No file is written in the target repository or in `.herdr-swarm/`; the planner is pure.
- jq parses on 1.7: the split `argv` uses parenthesized `([…] + $shell)`.

## What is deliberately not here

- No push and no pull request: the operator's word.
- No live receipts R1/R2 (spec §5): both read a live `herdr` session and are the
  operator's acts before the ticket resolves.
- The native `hc` backend for stampede itself: a separate design, not started.
- The ADR README's missing 0019/0020 rows: older than this ticket.
