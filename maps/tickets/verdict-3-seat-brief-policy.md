---
id: VERDICT-3
title: "Seat-brief policy from the recovered stash: done-criteria preamble and context-budget cap"
type: wayfinder:task
status: resolved
assignee: arch
blocked_by: VERDICT-1
owns: briefs/
parent: maps/verdict-trust.md
---

# VERDICT-3: seat-brief policy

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
