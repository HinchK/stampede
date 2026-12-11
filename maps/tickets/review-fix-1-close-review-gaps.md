---
id: REVIEW-FIX-1
title: "Close the gaps the review found in the CFG-INJ-1 and DOWN-SWEEP-1 fixes"
type: wayfinder:defect
status: in_progress
assignee: claude
owns: lib/briefs.sh, lib/standby.sh, lib/lifecycle.sh, herdr-loop-swarm.sh, CHANGELOG.md, tests/test_briefs.sh, tests/test_standby.sh, tests/test_worktree.sh, maps/tickets/review-fix-1-close-review-gaps.md
github_issue: 245
---

# REVIEW-FIX-1: the fixes hold on every path

## Intended Outcome

The CFG-INJ-1 (#241) and DOWN-SWEEP-1 (#243) fixes hold on every path, not just the launcher's.

## Background

An independent review of #242 and #244 found that `briefs.sh` and `standby.sh` masked the new config error with `eval "$(…)"`; that `up` from another workspace in the repo adopted it and orphaned the swarm's own; and that `down` trusted the ledger's workspace id without checking it still holds a pane in the repo.

## Done-Criteria

- Both callers assign `config_dump_env`'s output first and fail on its error.
- `ledger_live_workspace` returns the ledger's workspace only while it holds a pane in the repo; `swarm_down` and the launcher (when the ledger says the swarm created it) use it before the cwd lookup.
- CHANGELOG records the fixes and the three behaviour changes.

## Verification Step

- `tests/test_briefs.sh` [12], `tests/test_standby.sh` 11a and `tests/test_worktree.sh` 17e-17g fail first, then pass.
- `tests/test_frontier_launch.sh` re-attach still passes through the new path.
- `make check` green; CI green on both legs.
