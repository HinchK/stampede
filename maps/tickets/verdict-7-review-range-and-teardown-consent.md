---
id: VERDICT-7
title: "lib/lifecycle.sh integrity: the review fast path judges the whole change, and down asks before it retires anything"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-4
owns: lib/lifecycle.sh, lib/common.sh, herdr-loop-swarm.sh, tests/test_review_loop.sh, tests/test_worktree.sh
parent: maps/verdict-trust.md
---

# VERDICT-7: review range and teardown consent

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

A ticket is called docs-only only when its whole change is docs. `down` never removes a worktree it has not asked about. A stopped gate is fixed by a command that exists.

## Background

Line numbers are as of `main` at `5d13d85`.

**The review fast path.** `lib/lifecycle.sh:161-174` (`_review_commit_is_docs_only`) runs `git diff-tree --no-commit-id --name-only -r "$1"`: the gated commit against its parent, and nothing else. `:187-196` then enqueues without a review round. This repository's own commit shape (code, then a ticket-status or CHANGELOG commit) makes the tip docs-only. The BLOCK, fix, re-verdict round has the same shape. Reproduced on 2026-12-08: a branch that adds `lib/danger.sh` and then `maps/tickets/t-1.md` is classified docs-only. `tests/test_review_loop.sh:179-182` covers single commits only.

**Consent.** `lib/lifecycle.sh:634-643`: when `find_workspace_by_cwd` returns nothing, `swarm_down` prints "retiring isolated worktrees only", calls `_swarm_retire_worktrees`, and returns. That is ahead of the confirmation gate at `:684-689`, whose own comment is "D1: never close anything unattended without --yes". `:82-94` swallow every herdr failure, so "no workspace" is also what an unreachable daemon looks like. Reproduced on 2026-12-08 with a realistic ledger (worktree directory named after the seat), a dirty worktree, a `herdr` that exits 1, stdin at `/dev/null` and no `--yes`: exit 0, no prompt, worktree removed. The work survived, in a salvage copy and a checkpoint branch. Every test call passes `assume_yes=1` (`tests/test_worktree.sh:363, :439, :477, :498`), so the gate has no test.

**The remedy.** `herdr-loop-swarm.sh:805` tells the operator to "re-run stampede gate-on". `bin/stampede gate-on` answers "stampede: unknown command: gate-on".

Decided with the driver on 2026-12-08:

- "the change" is `_gate_base <sha>..<sha>`, the supervisor's existing "where the worker branched" rule (merge-base with the integration ref, else with `HEAD`);
- `down` prompts first and aborts closed when it is non-interactive without `--yes`;
- "daemon unreachable" is not "no workspace".

## Done-Criteria

1. `_review_commit_is_docs_only` takes the range from the base to the sha. The base comes from the same derivation as `_gate_base` in `loop-bot-herd.sh`, moved into `lib/common.sh` as one helper both callers use. When no base resolves, the ticket takes the full review path. The path allowlist is unchanged.
2. Seeded pairs in `tests/test_review_loop.sh`: a code commit followed by a docs commit (expect a review round, never `docs_fast_path`); a single docs commit (expect the fast path, as today); no resolvable base (expect the full path).
3. `swarm_down`, in the no-workspace branch: print the worktrees it would retire, ask the question the gate already asks, and refuse when `assume_yes` is 0 and stdin cannot answer. With `--yes` it proceeds as it does today.
4. `find_workspace_by_cwd` distinguishes "daemon unreachable" from "no workspace". When every herdr query fails, `down` stops with the daemon message and retires nothing. It does not print "Already clean" for a daemon it could not ask.
5. `herdr-loop-swarm.sh:805` names a command that exists: the supervisor form `REPO_DIR=<repo> bash loop-bot-herd.sh gate-on`, as `docs/user-guide.md` documents it. Give `stampede` the subcommand only if the driver asks. The two proxy messages in the same file, `:355` and `:723`, say the proxy launches "in Ops tab" or "in the Ops pane"; in bounded mode it is the Logs-tab cell (`:600-606`), so they say that.
6. Seeded pairs in `tests/test_worktree.sh`: `swarm_down "$REPO" 0 0` with stdin at `/dev/null` in the no-workspace branch (expect rc 1, the worktree intact, no salvage directory); the same in the workspace branch; a failing `herdr` (expect the daemon message and nothing retired).
7. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`. The `CLAUDE.md` sentence "asks before closing anything" is true again without editing it.

Out of scope: merging the two `down` parsers; `stampede` wrappers for the other supervisor subcommands; headless worktrees that `down` lists but never retires (fog on the map).

## Verification Step

```bash
/bin/bash tests/test_review_loop.sh && /bin/bash tests/test_worktree.sh
grep -n '_swarm_retire_worktrees' lib/lifecycle.sh       # every call site follows a confirmation or an explicit --yes
grep -n 'gate-on' herdr-loop-swarm.sh | head -3          # the remedy names a command that runs
make check
```
