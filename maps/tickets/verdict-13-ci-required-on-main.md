---
id: VERDICT-13
title: "Make the CI check required on main, and close the map"
type: wayfinder:task
status: paused
assignee: human
blocked_by: VERDICT-2, VERDICT-3, VERDICT-4, VERDICT-5, VERDICT-6, VERDICT-7, VERDICT-8, VERDICT-9, VERDICT-10, VERDICT-11, VERDICT-12, VERDICT-14, ELIG-2, ELIG-3
parent: maps/verdict-trust.md
---

# VERDICT-13: CI required on main

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

> **Human ticket.** Changing branch rules and merging are not delegated (`CLAUDE.md`, git safety rules). No `owns:` is declared because nothing is dispatched.

## Intended Outcome

A pull request cannot merge into `main` unless both CI legs have run and are green. Every ticket on the map is resolved, and the checkpoint says so.

## Background

`main` has one branch ruleset, `prot`, with `deletion` and `non_fast_forward` rules and no required status checks (read on 2026-12-08). Nothing stops a merge with a cancelled or failed leg. That day the macOS leg was cancelled without a runner on four open pull requests.

A cancelled leg fails the run, so the gap is not a green check. It is that nothing requires the check, and that macOS legs are sometimes not assigned a runner at all (see [VERDICT-5](verdict-5-unverified-ci-leg-is-not-green.md)).

Decided with the driver on 2026-12-08: make the check required only once macOS legs run reliably, five consecutive macOS legs assigned a runner, so the rule does not block every merge. No auto-retry workflow.

## Done-Criteria

1. Every other ticket on the map is resolved with receipts.
2. Five consecutive CI runs, on pull requests or on `main`, have a macOS leg that ran (`runner_id` is non-zero). The resolution lists the run ids.
3. The ruleset `prot` on `main` requires `make check (macos-latest)` and `make check (ubuntu-latest)`, and the automation gate from [VERDICT-14](verdict-14-mechanical-gate-for-automation-prs.md) once it exists. The resolution records the output of `gh api repos/HinchK/stampede/rules/branches/main` before and after.
4. A probe: a draft pull request with one leg cancelled or failed cannot be merged through GitHub. The probe is closed afterwards.
5. `STATE.md` gets a checkpoint block for this map: the destination achieved, a receipt per ticket, the suite count, the next map. The map's "Decisions so far" has one line per ticket. The two glossary terms are in `CONTEXT.md`.

## Verification Step

```bash
gh api repos/HinchK/stampede/rules/branches/main --jq '.[] | .type'     # includes the required status checks rule
gh pr list --state open                                                   # nothing left from this map
sed -n '1,20p' STATE.md                                                    # the new checkpoint block
```
