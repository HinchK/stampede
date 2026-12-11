---
id: CLAUDE-MD-1
title: "Make the command reference reachable and tidy CLAUDE.md"
type: wayfinder:doc
status: resolved
assignee: claude
owns: CLAUDE.md, docs/command-reference.md, maps/tickets/claude-md-1-reachable-command-reference.md
github_issue: 238
---

# CLAUDE-MD-1: every CLAUDE.md pointer leads somewhere a clone has

## Intended Outcome

Every pointer in `CLAUDE.md` leads somewhere a fresh clone has, and the file carries no machine-specific content.

## Background

`ce01ec8` moved the raw lint/compile commands and the per-module `lib/*.sh` CLI surface out of `CLAUDE.md` into a `stampede-command-reference` skill under `.agents/skills/`. `.agents/` is gitignored (`.gitignore:21`), so a clone does not have the skill, and Claude Code does not load skills from there. The moved content could not be reached.

The skill could not simply move to `.claude/skills/`: `.claude/` is gitignored too (`.gitignore:14`) and the repo tracks nothing under it. So the content moves to a tracked doc, `docs/command-reference.md`, which `CLAUDE.md` names and which is read only when needed. The local `.agents` skill still works for its owner.

The same audit found the `lib/arbiter.sh` caller list missing `herdr-loop-swarm.sh`, and a "Foreign agent configs" section describing one person's machine.

## Done-Criteria

- `docs/command-reference.md` is tracked with the skill's command content, and `CLAUDE.md` links to it.
- The arbiter caller list names `herdr-loop-swarm.sh`.
- The "Foreign agent configs" section is gone from `CLAUDE.md`.

## Verification Step

- `git ls-files docs/command-reference.md` prints the path.
- `grep -o "docs/command-reference.md" CLAUDE.md | wc -l` → 2 (link text and target).
- `grep -c "Foreign agent configs" CLAUDE.md` → 0.
- `grep -c 'herdr-loop-swarm.sh`)' CLAUDE.md` → 1.
- `make check` is green.

## Resolution

Resolved 2026-12-11 by #239 (`873161a`, merged as `bd755cf`); #238 closed by that merge.

Receipts, run on `main` at `bd755cf`:

- `docs/command-reference.md` is tracked.
- `docs/command-reference.md` appears twice in `CLAUDE.md` (link text and target).
- `grep -c "Foreign agent configs" CLAUDE.md` → 0
- `grep -c 'herdr-loop-swarm.sh`)' CLAUDE.md` → 1
- CI on #239: `make check` passed on macos-latest (6m59s) and ubuntu-latest (6m30s). Local `make check`: 40 suites, 1455 passed, 0 failed.

Open risk: the local, gitignored `.agents/skills/stampede-command-reference` copy duplicates `docs/command-reference.md` and can drift. Delete it or point it at the doc.
