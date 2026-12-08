---
id: CI-PIN-2
title: "Pin shellcheck v0.12.0 and fix the SC2337 grep -q pipe races"
type: wayfinder:task
status: resolved
assignee: human
owns: .github/workflows/ci.yml, loop-bot-herd.sh, lib/arbiter.sh, lib/briefs.sh, lib/partition.sh, lib/worktree.sh, lib/cli/stampede-init.sh, tests/test_async_gate.sh, tests/test_partition.sh, tests/test_seat_missing.sh, tests/test_seating.sh, tests/test_setup.sh, tests/test_tickets.sh, tests/test_worktree.sh
---

# CI-PIN-2 -- shellcheck v0.12.0, and no grep -q at the end of a pipe under pipefail

## Intended Outcome

`make lint` is clean under the shellcheck version CI pins, and that version is the current
release, so a dev machine on the current Homebrew build does not fail the 0-warning bar.

## Background

shellcheck 0.12.0 adds SC2337: under `pipefail`, `cmd | grep -q PAT` can report no match
when it did match. `grep -q` exits at the first match, the producer can take SIGPIPE, and
the pipeline then takes the producer's 141. CI pinned v0.11.0, so the 62 such sites (9 in
`lib/` and the launchers, 53 in `tests/`) linted clean in CI and failed locally.

## Done-Criteria

1. `SC_VERSION: v0.12.0` in `.github/workflows/ci.yml`.
2. Every SC2337 site reads its input as `grep … < <(cmd)` or `grep … <<<"$var"`.
3. `make check` is clean under local shellcheck 0.12.0 with no `SHELLCHECK_OPTS` exclusions.

## Verification Step

`make check` and `scripts/ci-local.sh --strict` locally; CI green on the PR.
