# Suite Gate ↔ CI parity — design

**Date:** 2026-12-17 · **Status:** approved 2026-12-17 · **Ticket (product half):** CI-PARITY-2

Plans: `docs/superpowers/plans/2026-12-17-gate-ci-parity-fortblast.md` (Part A) and
`docs/superpowers/plans/2026-12-17-gate-ci-parity-stampede.md` (Part B).

## Problem

On fortBLAST (`Standard-Pentest/BlastFort`, `~/_FortBLAST`) the Suite Gate runs
`TEST_CMD="uv run pytest -q"` (cached in `.herdr-swarm/profile.env`). The repo's CI
(`.github/workflows/ci.yml`) runs on Python 3.12 and does more: `uv sync --frozen`,
`uv run ruff check .`, a collect-only guard, `uv run pytest -q`, then `npm --prefix web ci`,
`npm --prefix web test -- --run` and `npm --prefix web run build`.

Receipts (2026-12-17):

- **Reproduced from CI records.** All 8 red CI runs on fortBLAST `main` in the last
  30 (Dec 5–6) failed on `ruff check` or the web tests; none failed on `pytest`
  (`gh run view` per commit):
  - `ae7c9f5`, `6d219a7`, `9e4ac98`, `ff34774`: `ruff check` failed, so the `pytest`
    step after it never ran; the web tests failed too.
  - `802472c`, `0f450ea`, `f901783`, `d5ca314`: `pytest` passed; the web tests failed.
  - `ae7c9f5` and `6d219a7` are `Merge branch 'swarm/stampede/integration'` — merges of
    the integration line into `main`. No gate record exists for them (fortBLAST's
    `session-verdicts.jsonl` starts 2026-12-11), so whether the Suite Gate passed
    them is unknown.
- **Observed.** The seat worktrees gate on a different Python than CI: the `arch-1`,
  `arch-2` and `integration` worktree venvs are Python 3.14.3, while CI and the root
  checkout use 3.12. fortBLAST has no `.python-version`, so `uv` picks the newest
  interpreter it finds when it creates a worktree venv.
- **Reproduced in a scratch repo.** Plain `uv run` is not CI's install:
  - after a `pyproject.toml` change it rewrites `uv.lock`, dirtying the worker's tree;
  - it syncs inexactly, so a dependency removed from `pyproject.toml` and the lock
    stays importable. `uv sync --locked` removes it, and fails when the lock is stale.
- **Reproduced in a scratch repo.** fortBLAST's web `pretest` hook
  (`test -d node_modules || npm ci`) skips the install whenever `node_modules`
  exists, so a package removed from `package.json` and the lockfile stays resolvable.
  CI always installs clean.
- **Recorded.** fortBLAST's `HANDOFF.md` (2026-12-11) lists `ruff` and the web suite
  as hand-run "independent verification" next to the gated `pytest` count.
- **Checked.** Nothing else enforces checks: the repo is private on a free plan, so
  `branches/main/protection` returns 403, and `main` moves by both `promote` and
  GitHub PRs. The Suite Gate is the only pre-merge enforcement there is.

Root cause in stampede: `detect_ecosystem` (`lib/profile.sh:99`) returns the first
root marker it finds, so `pyproject.toml` hides `web/package.json`, and no detector
adds lint. A partial `TEST_CMD` passes the runnable check and nothing reports the gap.

## Part A — fortBLAST: one definition of green (fortBLAST PR)

fortBLAST already has `scripts/check.sh` (pytest, ruff, web typecheck + tests). It is a
third definition of green: it lacks the build CI runs, and its separate typecheck
repeats one the build already does (`build` is `tsc --noEmit -p tsconfig.json && vite build`).

1. **Pin Python.** Commit `.python-version` containing `3.12`, matching CI. `uv` then
   rebuilds a worktree venv on the wrong interpreter at the next sync (reproduced:
   a 3.14 venv became 3.12 on `uv sync --locked`).
2. **Rewrite `scripts/check.sh`** to cover `ci.yml`, fail-fast, cheapest first, under
   the existing `set -euo pipefail`:
   ```bash
   uv sync --locked
   uv run --no-sync ruff check .
   uv run --no-sync pytest -q
   npm --prefix web test -- --run
   npm --prefix web run build
   ```
   `uv sync --locked` installs exactly the lock and fails on a stale one;
   `--no-sync` keeps the later steps from touching `uv.lock` (reproduced).
   No separate typecheck (the build runs it) and no collect-only guard (`pytest`
   exits 5 when it collects nothing, which stops the script).
3. **Reinstall web deps when the lockfile changes, not when `node_modules` is
   missing.** Replace the `pretest` hook in `web/package.json` with:
   ```
   cmp -s package-lock.json node_modules/.gate-lock || (npm ci && cp package-lock.json node_modules/.gate-lock)
   ```
   `npm ci` wipes `node_modules`, so the stamp is always rewritten with it. This one
   rule serves developers, the gate and `check.sh` (step 2's `npm test` runs it before
   the build), so `check.sh` has no install line of its own. CI's own `npm ci` step
   writes no stamp, so `pretest` reinstalls once more on CI — an accepted cost until
   CI calls `check.sh` (out of scope).
4. **Point the gate at it:** `TEST_CMD="bash scripts/check.sh"` in fortBLAST's
   `.herdr-swarm/profile.env` (gitignored, so a local operator step, recorded in
   fortBLAST's `STATE.md`).
5. CI stays as is. Making CI call `check.sh` is a reasonable follow-up, out of scope.

Budget: pytest is ~28 s. A cold `npm ci` plus the build must be timed once in a fresh
worktree against `[gate] suite_timeout_s = 300`; it recurs on every lockfile change.

Verification, in a seat worktree, each run through `bash scripts/check.sh`:

- with no `web/node_modules`: green, and timed;
- `.venv/bin/python -V` afterwards reports 3.12;
- a `ruff` error on a scratch branch: RED;
- a `pyproject.toml` dependency change without `uv lock`: RED, and `git status`
  shows `uv.lock` unmodified;
- a web package removed from `package.json` and the lockfile while still imported: RED.

## Part B — stampede: warn when the gate covers less than CI (stampede PR)

Prerequisite: `main` is red on MAIN-RED-1 (`tests/test_rotate.sh` D5, 91 passed / 1
failed on `b6a12dc`), so `make check` cannot go green for this PR until that lands.

`lib/preflight.sh` gains `gate_parity_check DIR TEST_CMD`, which prints one
`STATUS|DETAIL` line, and `pf_check_gate_parity DIR TEST_CMD`, which records that line
as an advisory `gate-parity` preflight row. Neither is part of `preflight_run`: on a
repo's first `up` the profile does not exist yet when preflight runs
(`herdr-loop-swarm.sh:215`, before `ensure_profile` at `:239`). Two callers:

- `stampede up` calls `gate_parity_check "$PWD" "$TEST_CMD"` right after
  `ensure_profile`, once `TEST_CMD` is settled, and prints it through `warn` when it warns.
- `stampede doctor` calls `pf_check_gate_parity` after `preflight_run`, with `TEST_CMD`
  from `read_profile_var` (`lib/profile.sh`), so the row appears in the matrix.

Behavior:

- Empty `TEST_CMD` → `ok`, "no profile yet" (the fail-closed profile check owns that case).
- Collects the shell text of `run:` steps from `<repo>/.github/workflows/*.yml` and
  `*.yaml` with a line-based `awk` read — single-line `run:` and block scalars
  (`run: |`, `run: >-`), where a block ends at the first line indented no deeper than
  the `run` key, so a sibling `env:` is never read as shell. No YAML dependency.
  No workflows → `ok`, "no CI workflows to compare".
- Tool words come from a fixed list: `pytest ruff mypy black flake8 npm pnpm yarn bun
  vitest jest eslint tsc cargo go make`, matched as whole words (`grep -w`), so `go`
  never matches inside `cargo`.
- The gate's text is `TEST_CMD` plus every relative in-repo file it names
  (`bash scripts/check.sh`, `./scripts/x`), plus the Makefile when it runs `make`.
- Shell comment lines are dropped from both texts, so `# TODO: add ruff` is not coverage.
- Any CI tool word absent from the gate's text → `warn`:
  `CI runs ruff, npm that the Suite Gate (TEST_CMD=…) does not — promoted commits can go red on CI`.
  Otherwise `ok`.

Always `warn`, never `error`: the check is a heuristic, and a false error would block
`up`. It never changes `preflight_exit_code`. Known blind spots, stated in a `shortcut:`
comment: a tool run through a `uses:` action (`astral-sh/ruff-action`) is invisible, and
a named file counts whole (a Makefile's other targets included).

Prototyped under `/bin/bash` 3.2 (2026-12-17): nine cases pass, and against fortBLAST
today it returns `warn|CI runs ruff, npm …`; against fortBLAST's CI with Part A's
`check.sh` it returns `ok`.

Tests: a new `tests/test_gate_parity.sh` (bash 3.2) — fortBLAST's exact shape (warn),
a `check.sh` superset (ok), `./` path (ok), a `make test` indirection (ok), no
workflows (ok), no profile (ok), a block scalar with a sibling `env:` (only the block
counts), `go` vs `cargo` (warn), a comment-only mention (warn), the row never changing
`preflight_exit_code`, and `up` calling the check after `ensure_profile`. Plus one case
in `tests/test_cli_doctor.sh`: `doctor` shows the row and still exits 0. Gate: `make check`.

Docs: the `lib/preflight.sh` entry in `docs/lib-guide.md`. `docs/command-reference.md`
does not list doctor output.

## Not doing

- Deriving `TEST_CMD` from CI automatically — CI steps depend on the runner
  (`setup-node`, services, secrets); a warning plus the operator's script is honest.
- Multi-ecosystem detection in `detect_ecosystem` — the parity warning catches the
  same failure without changing what `ensure_profile` writes for every repo.
- Anything for this repo's own shipping — it ships by GitHub PRs and is not in scope.

## Delivery

Two independent PRs, either order: fortBLAST (Part A) and stampede (Part B, ticket
`maps/tickets/ci-parity-2-gate-vs-ci-tools.md`). Neither touches a base branch
without review.
