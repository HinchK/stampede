# fortBLAST: one definition of green — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** fortBLAST's Suite Gate checks everything its CI checks, on the same Python, from the lockfiles — so a gated commit cannot go red on CI for lint, web, interpreter or dependency reasons.

**Architecture:** `scripts/check.sh` becomes the one definition of green (a superset of `.github/workflows/ci.yml`), and the stampede profile points `TEST_CMD` at it. `.python-version` pins 3.12; `uv sync --locked` installs exactly `uv.lock`; the web `pretest` hook reinstalls whenever `package-lock.json` changes. CI itself is unchanged.

**Tech Stack:** bash, `uv` 0.14, npm / vitest / vite, GitHub Actions (read-only).

**Spec:** `~/Fun/stampede/docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md`, Part A. Repo: `~/_FortBLAST` (`Standard-Pentest/BlastFort`).

## Global Constraints

- Python 3.12 (CI `setup-uv` `python-version: "3.12"`, Dockerfile `python:3.12-slim`).
- CI (`.github/workflows/ci.yml`) is not modified.
- The gate runs `check.sh` under `env -i` with only `PATH`, `HOME`, `CI=true`, `TMPDIR`; nothing in `check.sh` may depend on other environment variables.
- The whole gate must finish inside `[gate] suite_timeout_s = 300`, including a cold `npm ci` + build.
- Ships as a GitHub PR on fortBLAST; never push or merge to `main` without explicit human approval. Never `git stash`; never `git worktree remove --force`; never touch the locked seat worktrees under `.herdr-swarm/worktrees/`.
- Conventional-commit subjects (`fix: …`), matching fortBLAST's history.

---

### Task 1: Python half — pin 3.12, install from the lock

**Files:**
- Create: `.python-version`
- Modify: `scripts/check.sh` (whole file)

**Interfaces:**
- Produces: `scripts/check.sh` whose Python steps are `uv sync --locked`, `uv run --no-sync ruff check .`, `uv run --no-sync pytest -q`. Task 2 replaces only its web line.

- [ ] **Step 1: Fresh worktree on a branch**

```bash
git -C ~/_FortBLAST fetch origin
git -C ~/_FortBLAST worktree add ~/_FortBLAST-gate-ci-parity -b fix/gate-ci-parity origin/main
cd ~/_FortBLAST-gate-ci-parity
```

A fresh worktree has no `.venv` and no `web/node_modules` — exactly what a new seat worktree looks like.

- [ ] **Step 2: Show the gaps with today's `check.sh` (expected to "pass" wrongly)**

```bash
uv run python -V
```
Expected: `Python 3.14.3` on this machine (uv picks the newest interpreter when no
`.python-version` exists) — the interpreter gap.

```bash
sed -i '' 's/^version = "0.1.0"/version = "0.1.1"/' pyproject.toml
uv run pytest -q --co >/dev/null; git status --short
```
Expected: ` M pyproject.toml` and ` M uv.lock` — plain `uv run` silently relocked. Restore:

```bash
git checkout -- pyproject.toml uv.lock
rm -rf .venv
```

- [ ] **Step 3: Pin the interpreter**

Create `.python-version`:

```
3.12
```

- [ ] **Step 4: Rewrite `scripts/check.sh` (Python half)**

```bash
#!/usr/bin/env bash
# The Suite Gate (stampede TEST_CMD) and the local pre-push check. Keep it a
# superset of .github/workflows/ci.yml, or gated commits go red on CI.
# Stops at the first failure.
set -euo pipefail
cd "$(dirname "$0")/.."

# Exactly uv.lock: fails on a stale lock and removes packages the lock dropped.
uv sync --locked
uv run --no-sync ruff check .
uv run --no-sync pytest -q
(cd web && npm test && npm run typecheck)
```

The web line swaps its order on purpose: `npm test`'s `pretest` installs `node_modules`, and
today's `typecheck`-first order fails on a missing `tsc` in a fresh worktree. Task 2 replaces
this line.

- [ ] **Step 5: Confirm the gaps are closed**

```bash
bash scripts/check.sh && .venv/bin/python -V
```
Expected: green; `Python 3.12.x`.

```bash
sed -i '' 's/^version = "0.1.0"/version = "0.1.1"/' pyproject.toml
bash scripts/check.sh; echo "rc=$?"; git status --short
```
Expected: uv's "The lockfile at uv.lock needs to be updated, but --locked was provided" error, `rc=1`, and `git status` shows only `M pyproject.toml` (no `uv.lock`). Restore:

```bash
git checkout -- pyproject.toml
```

A lint error must stop the gate (`select` includes `F`, so an unused import is `F401`):

```bash
printf 'import os\n' > app/_ruff_probe.py
bash scripts/check.sh; echo "rc=$?"
rm app/_ruff_probe.py
```
Expected: ruff's F401 "os imported but unused" finding, `rc=1`, and no pytest output after it.

- [ ] **Step 6: Commit**

```bash
git add .python-version scripts/check.sh
git commit -m "fix: gate on Python 3.12 from uv.lock exactly, as CI does"
```

---

### Task 2: Web half — reinstall on lockfile change, test and build

**Files:**
- Modify: `web/package.json` (`scripts.pretest`)
- Modify: `scripts/check.sh` (replace the last line)
- Modify: `docs/deploy.md:76`

**Interfaces:**
- Consumes: `scripts/check.sh` from Task 1.
- Produces: final `scripts/check.sh`; `pretest` that keeps `web/node_modules` in step with `web/package-lock.json` via the stamp file `web/node_modules/.gate-lock`.

- [ ] **Step 1: Show the gap with today's `pretest` (expected to pass wrongly)**

```bash
npm --prefix web test -- --run >/dev/null && echo "baseline green"
node -e 'const f="web/package.json",p=require("./"+f);delete p.devDependencies["@testing-library/user-event"];require("fs").writeFileSync(f,JSON.stringify(p,null,2)+"\n")'
(cd web && npm install --package-lock-only --no-audit --no-fund)
npm --prefix web test -- --run >/dev/null && echo "STILL GREEN with the dependency removed"
```
Expected: `baseline green`, then `STILL GREEN …` — `test -d node_modules` skipped the install, and `FullResults.test.tsx` / `GatedResults.test.tsx` still import the removed package. Keep the removal in place for Step 3.

- [ ] **Step 2: Replace the `pretest` hook**

In `web/package.json`, set:

```json
"pretest": "cmp -s package-lock.json node_modules/.gate-lock || (npm ci && cp package-lock.json node_modules/.gate-lock)",
```

`npm ci` wipes `node_modules`, so the stamp is rewritten with every install.

- [ ] **Step 3: Confirm the removed dependency now fails**

```bash
npm --prefix web test -- --run; echo "rc=$?"
```
Expected: `npm ci` runs, then vitest fails resolving `@testing-library/user-event`; `rc` non-zero. Restore and confirm green (and that the second run skips the install):

```bash
git checkout -- web/package.json web/package-lock.json
npm --prefix web test -- --run >/dev/null && echo "green after restore"
npm --prefix web test -- --run 2>&1 | grep -c 'added [0-9]* packages' || true
```
Expected: `green after restore`, then `0` (stamp matched; no reinstall).

- [ ] **Step 4: Finish `scripts/check.sh`**

Replace the line `(cd web && npm test && npm run typecheck)` with:

```bash
# pretest reinstalls web deps whenever package-lock.json changes.
npm --prefix web test -- --run
# build runs tsc --noEmit first, so it is also the typecheck.
npm --prefix web run build
```

- [ ] **Step 5: Update `docs/deploy.md:76`**

Replace:

```
| `scripts/check.sh` | backend tests + lint, frontend typecheck + tests |
```

with:

```
| `scripts/check.sh` | everything CI runs — ruff, pytest, web tests, web build — on Python 3.12, installed from the lockfiles. Stampede's Suite Gate runs it |
```

- [ ] **Step 6: Time a cold run against the 300 s gate budget**

```bash
rm -rf .venv web/node_modules web/dist
time bash scripts/check.sh
```
Expected: green, `real` well under 300 s. Record the time for the PR. If it is over ~240 s, stop and raise it with the human: the fix is `[gate] suite_timeout_s` in fortBLAST's local `swarm.config.toml`, not a slimmer `check.sh`.

- [ ] **Step 7: Commit**

```bash
git add web/package.json scripts/check.sh docs/deploy.md
git commit -m "fix: reinstall web deps on lockfile change; gate runs web tests and build"
```

---

### Task 3: PR, then point the gate at it

**Files:**
- Modify: `STATE.md` (operator note, in the PR)
- Local only (gitignored, after merge): `~/_FortBLAST/.herdr-swarm/profile.env`

- [ ] **Step 1: Record the operator step in `STATE.md`**

Add under the current checkpoint's operator/next-steps list:

```markdown
- Suite Gate = `scripts/check.sh` (CI superset, Python 3.12, lockfile installs). After this
  merges, set `TEST_CMD="bash scripts/check.sh"` in `.herdr-swarm/profile.env`; seat
  worktrees rebuild their 3.14 venvs as 3.12 on the first gate run.
```

```bash
git add STATE.md
git commit -m "docs: record the check.sh Suite Gate switch in STATE.md"
```

- [ ] **Step 2: Push and open the PR (do not merge)**

```bash
git push -u origin fix/gate-ci-parity
gh pr create --title "fix: make scripts/check.sh the Suite Gate — CI parity, Python 3.12, lockfile installs" --body-file - <<'EOF'
All 8 red CI runs on `main` (Dec 5–6) failed on `ruff` or the web tests — checks the stampede
Suite Gate (`uv run pytest -q`) never ran. This makes `scripts/check.sh` a superset of `ci.yml`
and the gate's command:

- `.python-version` = 3.12 (seat worktrees were gating on 3.14.3; CI is 3.12)
- `uv sync --locked` first, `--no-sync` after: a stale `uv.lock` fails, nothing relocks silently
- `pretest` reinstalls when `package-lock.json` changes (was: only when `node_modules` is missing)
- web tests + build (the build runs `tsc --noEmit`, so the separate typecheck is dropped)

Receipts (from `~/_FortBLAST-gate-ci-parity`):
- cold `time bash scripts/check.sh` → <paste real time>
- stale lock → `rc=1`, `uv.lock` untouched
- removed `@testing-library/user-event` → vitest RED after reinstall

Design: HinchK/stampede `docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md` (Part A).
EOF
```

Replace `<paste real time>` with Task 2 Step 6's `real` value before submitting. Stop: merging needs explicit human approval. Check CI on the PR: `gh pr checks --watch`.

- [ ] **Step 3: After a human merges — switch the gate (local, gitignored)**

In `~/_FortBLAST/.herdr-swarm/profile.env`, replace the line

```
TEST_CMD="uv run pytest -q"
```

with

```
TEST_CMD="bash scripts/check.sh"
```

Verify:

```bash
grep '^TEST_CMD=' ~/_FortBLAST/.herdr-swarm/profile.env
~/Fun/stampede/bin/stampede doctor ~/_FortBLAST | grep gate-parity   # once the stampede plan has landed: ✓ … names every tool CI runs
```

The next gate log under `~/_FortBLAST/.herdr-swarm/gate-logs/` must show `ruff`, pytest and vitest/vite output — quote its tail as the receipt.

- [ ] **Step 4: Remove the feature worktree**

```bash
git -C ~/_FortBLAST worktree remove ~/_FortBLAST-gate-ci-parity
```

If git refuses because the tree is not clean, find out why (`git -C ~/_FortBLAST-gate-ci-parity status --short`) and resolve it — never `--force`.
