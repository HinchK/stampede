---
id: VERDICT-3
title: "Seat-brief policy from the recovered stash: done-criteria preamble and context-budget cap"
type: wayfinder:task
status: paused
assignee: arch
blocked_by: VERDICT-1
owns: briefs/
parent: maps/verdict-trust.md
---

# VERDICT-3: seat-brief policy

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

Every seat brief tells its agent to state the three-line preamble before non-trivial work, and to write a checkpoint and ask for rotation at two compactions or about 300k tokens.

## Background

Commit `c80e3e4` of draft pull request #207 was recovered on 2026-12-08 from a stash made 2026-12-06. It appends a section, "Done-Criteria, Verification & Context-Budget Cap", to seven briefs: `arch`, `looper`, `looper-standby`, `overseer-pm`, `reviewer`, `worker-docs`, `worker-gh`. `briefs/looper.in.md` also gains a wait-hygiene bullet: never poll with `schedule` + `manage_task` loops under the Antigravity CLI.

It is the rule `CONTEXT.md` §6 already requires of tickets ("mandatory 3-line preambles"), applied to the briefs.

It is separate from the code commit ([VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md)) because the Cursor stack rewrites prompt delivery in the same briefs (#213). After [VERDICT-1](verdict-1-land-the-cursor-docs-stack.md) the two no longer overlap.

`owns: briefs/` covers the seven templates (`briefs/*.in.md`) and the six static twins (`briefs/arch.md`, `looper.md`, `overseer-pm.md`, `reviewer.md`, `worker-docs.md`, `worker-gh.md`).

## Done-Criteria

1. `c80e3e4` is rebased onto `main` after VERDICT-1 and opened as its own pull request. The seven templates carry the section once each. The static twins are updated to match, or the pull request says why a twin is left alone.
2. The Antigravity polling bullet is read against `docs/adr/0017-herdr-native-coordination-primitives.md` (wait hygiene). If the ADR contradicts it, the ADR wins and the bullet is dropped.
3. The reviewer returns PASS, both CI legs have run and are green, and the change is merged.
4. One `[Unreleased]` bullet in `CHANGELOG.md`.

## Verification Step

```bash
grep -c 'Done-Criteria, Verification & Context-Budget Cap' briefs/*.in.md | grep -v ':1$'    # expect no output
make check
```

## State at suspension

Recorded 2026-12-09 when the [map](../verdict-trust.md#suspended) was suspended.

- **Work done.** `c80e3e4` was cherry-picked onto `main` (`4d93758`) and pushed as `f1dfc6d` on `claudio/done-criteria-preamble-5365c3`. It applied cleanly: 86 lines across seven `briefs/*.in.md` files, only that commit (`bf1f01b` is already on `main`). No pull request is open and nothing is merged. `make check` passed (lint clean on 77 shell files, 39 suites, 1499 assertions, 0 failing); `make version-check` passes at 0.7.0. CI has not run on it. No `CHANGELOG.md` entry was added, and it belongs in the pull request.
- **Done-Criteria 1, the static twins.** Seats load briefs rendered from the `.in.md` templates (`lib/seating.sh:191-193`), so the committed `briefs/*.md` twins are not read, and the branch left them alone. The pull request must still say so, as the criterion asks.
- **Findings from the review of that branch, to settle before opening the pull request.**
  1. The commit message says "every seat brief", but five briefs added to `main` since the stash was made do not get the section: `arch-frontier`, `docs-frontier`, `gh-frontier`, `pm-frontier` and `helper`. New installs are seated from the frontier briefs. *Checked on the branch: the section is in exactly seven files, none of these five.*
  2. The new context-budget rule tells a seat to write `STATE.md`. On an isolated `arch` seat that file is outside the ticket's `owns:`, which breaks the clean-working-tree rule. A file under `.herdr-swarm/` would not. *Not checked.*
  3. The three-line preamble repeats rules the `looper`, `arch` and `looper-standby` briefs already carry. What is new is the context limit and the ban on polling loops under the Antigravity CLI. *Not checked.*
  4. `TimerCondition` at `briefs/looper.in.md:93` is named nowhere else in the repository. *Checked.*
- **To resume.** Rebase the branch onto `main`, settle findings 1 and 2, add the `[Unreleased]` bullet, open the pull request.
