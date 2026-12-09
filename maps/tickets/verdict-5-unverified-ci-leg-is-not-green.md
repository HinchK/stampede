---
id: VERDICT-5
title: "A CI leg that never got a runner is unverified, not green: repo-state says so, and the workflow is bounded"
type: wayfinder:task
status: paused
assignee: arch
blocked_by: VERDICT-4
owns: scripts/repo-state.sh, tests/test_repo_state.sh, .github/workflows/ci.yml
parent: maps/verdict-trust.md
---

# VERDICT-5: unverified is not green

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

When a CI leg is cancelled because GitHub never assigned it a runner, `scripts/repo-state.sh` says UNVERIFIED. A hung suite cannot hold a runner for six hours.

## Background

On 2026-12-08 the macOS legs of pull requests #206, #207 (twice), #208 and #211 ended `cancelled` after 15m00s to 15m02s with `runner_id: 0` and no steps. The annotation on each was "The job was not acquired by Runner of type hosted even after multiple attempts", with a notice about capacity on macOS arm64 runners. `macos-latest` resolved to `macos-26-arm64`.

That is GitHub's hosted capacity. It is not the plan's concurrency limit (the account peaked at three concurrent macOS jobs, under the documented five) and not `cancel-in-progress` (each branch had one run; a re-run 30 minutes later was cancelled the same way). No documented rule gives the fifteen minutes.

The run ends `failure`, so the check is not green. The loss is that macOS verification is absent, and `scripts/repo-state.sh` (DOG-17) prints CI as best-effort without saying why a leg did not run.

`.github/workflows/ci.yml` sets no `timeout-minutes`. A hung suite holds both runners for the six-hour default.

Decided with the driver on 2026-12-08: no auto-retry workflow (it would need `actions: write`); both legs stay on every pull request; making the check required on `main` is [VERDICT-13](verdict-13-ci-required-on-main.md), the last ticket.

## Done-Criteria

1. `scripts/repo-state.sh` reads the latest CI run for the branch and prints, per leg, `ran`, `failed`, or `UNVERIFIED (not acquired by a runner)`. A run with any UNVERIFIED leg is summarised as unverified, never as passing. The script stays read-only and uses nothing beyond the `gh` calls it already makes.
2. `timeout-minutes: 30` on the `check` job, with a comment saying why: a hung suite must not hold a runner, and 30 is four times the slowest leg observed.
3. Tests in `tests/test_repo_state.sh` cover the three leg states from fixture JSON, with no network, following the suite's existing `gh`-absent fixture (CI-FIX-2).
4. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: auto-retry; a `verdict` job (a cancelled leg already fails the run); changing the matrix or `cancel-in-progress`; required status checks; pinning a macOS label (fog on the map).

## Verification Step

```bash
/bin/bash tests/test_repo_state.sh
scripts/repo-state.sh . | sed -n '/ci/,/dirty/p'      # on a branch whose last run has a cancelled leg: UNVERIFIED
grep -n 'timeout-minutes' .github/workflows/ci.yml    # one line
make check
```
