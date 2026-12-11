---
id: DOWN-SWEEP-1
title: "down closes only workspaces it created; the sweep never deletes ignored files"
type: wayfinder:defect
status: in_progress
assignee: claude
owns: lib/lifecycle.sh, herdr-loop-swarm.sh, scripts/worktree-sweep.sh, tests/test_worktree.sh, tests/test_worktree_sweep.sh, tests/test_frontier_launch.sh, maps/tickets/down-sweep-1-never-destroy-unowned-work.md
github_issue: 243
---

# DOWN-SWEEP-1: teardown and the sweep never destroy what they do not own

## Intended Outcome

`down` never closes a workspace the swarm did not create, and the automatic worktree sweep never deletes gitignored files.

## Background

Audit 2026-12-11 items 3 and 4. `swarm_down` resolved the workspace from the caller's cwd before the ledger, then always closed it: `down` run from another workspace in the repo closed that one, and `down` after `up` reused a workspace closed it along with unrecorded panes. The sweep judged a tree clean while ignoring gitignored files, so a merged tree holding only a `.env` was `[SAFE]` and `--apply` removed it (AUDIT-1 #6).

## Done-Criteria

- The launcher writes `workspace_created` to `seats.json`: true when it created the workspace, carried forward on re-attach to the same one.
- `swarm_down` uses the ledger's `workspace_id` while it is live and closes the workspace only when `workspace_created` is true; otherwise it closes recorded panes and keeps the workspace. A ledger without the field keeps the workspace.
- The sweep counts ignored files as dirty.

## Verification Step

- `tests/test_worktree.sh` 17a-17d, `tests/test_worktree_sweep.sh` 15a-15c and the `workspace_created` assertions in `tests/test_frontier_launch.sh` pass (all seen failing first).
- `make check` green; CI green on both legs.
