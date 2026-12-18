# Gate ↔ CI parity warning (stampede) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `stampede up` and `stampede doctor` warn when a target repo's CI runs a tool that the Suite Gate (`TEST_CMD`) never runs.

**Architecture:** One pure function, `gate_parity_check DIR TEST_CMD`, in `lib/preflight.sh` prints `STATUS|DETAIL`. It reads the `run:` shell text from `.github/workflows/*.y*ml` with `awk`, reads `TEST_CMD` plus the in-repo files it names, and compares a fixed list of tool words with `grep -w`. `pf_check_gate_parity` records it as a preflight row for `doctor`; the launcher calls `gate_parity_check` right after `ensure_profile` and prints through `warn`.

**Tech Stack:** Bash 3.2 (`/bin/bash`), POSIX `awk`/`sed`/`grep`, shellcheck.

**Spec:** `docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md`, Part B.

## Global Constraints

- Bash 3.2 is the floor: no `mapfile`, no associative arrays, no `${var,,}`; every suite runs under `/bin/bash`.
- Advisory only: the row is `ok` or `warn`, never `error`, and never changes `preflight_exit_code`.
- Not part of `preflight_run` (on a first `up` the profile does not exist when preflight runs).
- No new dependency (no YAML parser). No seat name hardcoded in shell.
- Gate: `make check` — never `make test` alone. Production shell 0 shellcheck findings; tests 0 warnings.
- Prerequisite: MAIN-RED-1 (`tests/test_rotate.sh` D5) must land first; until then `make check` fails on that one assertion, and any other failure is this work's.
- Commit subjects carry the ticket: `… (#CI-PARITY-2)`. Ships as a GitHub PR; never push or merge to `main` without explicit human approval. Never `git stash`.

---

### Task 1: `gate_parity_check` and its suite

**Files:**
- Create: `maps/tickets/ci-parity-2-gate-vs-ci-tools.md`
- Create: `tests/test_gate_parity.sh`
- Modify: `lib/preflight.sh` (new section after `pf_check_git_repo`, before `# ── Orchestration`)

**Interfaces:**
- Consumes: `pf_record NAME STATUS DETAIL` (`lib/preflight.sh:55`).
- Produces:
  - `gate_parity_check DIR TEST_CMD` → stdout, exactly one line `ok|<detail>` or `warn|<detail>`; always returns 0.
  - `pf_check_gate_parity DIR TEST_CMD` → records row `gate-parity` with that status and detail; returns 0.
  - Private: `_pf_ci_run_text WORKFLOW`, `_pf_gate_text DIR TEST_CMD`; constant `PF_PARITY_TOOLS`.

- [ ] **Step 1: Branch and ticket**

```bash
git switch -c ci-parity-2-gate-vs-ci origin/main
```

Create `maps/tickets/ci-parity-2-gate-vs-ci-tools.md`:

```markdown
---
id: CI-PARITY-2
title: "Warn when the Suite Gate skips a tool the target repo's CI runs"
type: wayfinder:task
status: in_progress
assignee: arch
owns: lib/preflight.sh, lib/cli/stampede-doctor.sh, herdr-loop-swarm.sh, tests/test_gate_parity.sh, tests/test_cli_doctor.sh, docs/lib-guide.md, maps/tickets/ci-parity-2-gate-vs-ci-tools.md
parent: maps/dispatch-safety-and-review-policy.md
---

# CI-PARITY-2: the Suite Gate must not check less than CI

On fortBLAST the gate ran `uv run pytest -q` while CI also ran `ruff` and the web
suite; all 8 red CI runs on fortBLAST `main` (Dec 5–6) failed on `ruff` or the web
tests. Design: `docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md`, Part B.

## Done-Criteria

1. `gate_parity_check DIR TEST_CMD` in `lib/preflight.sh` warns when a workflow `run:`
   step uses a listed tool that `TEST_CMD` and the files it names never mention.
2. `stampede up` prints the warning right after `ensure_profile`; `stampede doctor`
   shows a `gate-parity` row. Neither changes an exit code.
3. `make check` green.

## Verification Step

```bash
/bin/bash tests/test_gate_parity.sh | tail -1    # N passed, 0 failed
/bin/bash tests/test_cli_doctor.sh | tail -1     # N passed, 0 failed
bin/stampede doctor ~/_FortBLAST | grep gate-parity   # warn: CI runs ruff, npm …
make check
```
```

- [ ] **Step 2: Write the failing suite**

Create `tests/test_gate_parity.sh`:

```bash
#!/usr/bin/env bash
# tests/test_gate_parity.sh — CI-PARITY-2: warn when a repo's CI runs a tool
# the Suite Gate (TEST_CMD) never runs.
#
#   cells 1–9    gate_parity_check on scratch repos
#   cell 10      the row is advisory: preflight_exit_code stays 0
#   cell 11      the launcher checks after ensure_profile, once TEST_CMD is settled
set -euo pipefail

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
PASS=0; FAIL=0
ok()  { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ %s\n' "$1"; FAIL=$((FAIL + 1)); }
# shellcheck disable=SC1091  # module under test
source "$SCRIPT_DIR/lib/preflight.sh"

D=$(mktemp -d /tmp/test-gate-parity-XXXX)
trap 'suite_guard_wrap rm -rf "$D"' EXIT

# repo NAME — a fresh scratch repo in $R with an empty workflows dir.
repo() { R="$D/$1"; mkdir -p "$R/.github/workflows" "$R/scripts"; }
# expect LABEL TEST_CMD WANT — gate_parity_check on $R prints exactly WANT.
expect() {
  local got
  got=$(gate_parity_check "$R" "$2")
  if [[ "$got" == "$3" ]]; then ok "$1"; else bad "$1: got [$got]"; fi
}
WARN_TAIL="does not — promoted commits can go red on CI"

echo "==> gate_parity_check (CI-PARITY-2)"

# [1] fortBLAST's shape: the gate runs pytest only.
repo fort
cat > "$R/.github/workflows/ci.yml" <<'EOF'
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv sync --frozen
      - run: uv run ruff check .
      - name: Assert tests were collected
        run: uv run pytest -q --collect-only | grep -Eq 'collected'
      - run: uv run pytest -q
  web:
    steps:
      - run: npm --prefix web ci
EOF
FORT="$R"
expect "fortBLAST shape warns on ruff and npm" "uv run pytest -q" \
  "warn|CI runs ruff, npm that the Suite Gate (TEST_CMD=uv run pytest -q) ${WARN_TAIL}"

# [2] [3] a script the gate names counts, with or without ./
printf 'uv sync --locked\nuv run --no-sync ruff check .\nuv run --no-sync pytest -q\nnpm --prefix web test\n' \
  > "$R/scripts/check.sh"
expect "check.sh superset is ok" "bash scripts/check.sh" "ok|the Suite Gate names every tool CI runs"
expect "./ path is ok" "./scripts/check.sh" "ok|the Suite Gate names every tool CI runs"

# [4] make pulls in the Makefile
repo mk
printf 'jobs:\n  t:\n    steps:\n      - run: make test\n      - run: ruff check .\n' > "$R/.github/workflows/ci.yaml"
printf 'test:\n\truff check . && pytest -q\n' > "$R/Makefile"
expect "make indirection is ok" "make test" "ok|the Suite Gate names every tool CI runs"

# [5] [6] nothing to compare
repo none
rmdir "$R/.github/workflows"
expect "no workflows is ok" "pytest -q" "ok|no CI workflows to compare"
expect "no profile is ok" "" "ok|no profile yet"

# [7] a block scalar ends at a sibling key: env values are not shell
repo blk
cat > "$R/.github/workflows/ci.yml" <<'EOF'
jobs:
  t:
    steps:
      - run: |
          npm ci
          npm test
        env:
          TOOL: ruff
      - name: lint
        run: >-
          npx eslint .
EOF
expect "block scalars read, sibling env ignored" "npm test" \
  "warn|CI runs eslint that the Suite Gate (TEST_CMD=npm test) ${WARN_TAIL}"

# [8] whole words: go is not inside cargo
repo words
printf 'jobs:\n  t:\n    steps:\n      - run: go test ./...\n' > "$R/.github/workflows/ci.yml"
expect "go is not matched inside cargo" "cargo test" \
  "warn|CI runs go that the Suite Gate (TEST_CMD=cargo test) ${WARN_TAIL}"

# [9] a comment is not coverage
repo cmt
printf 'jobs:\n  t:\n    steps:\n      - run: ruff check .\n      - run: pytest -q\n' > "$R/.github/workflows/ci.yml"
printf '#!/bin/sh\n# TODO: add ruff\npytest -q\n' > "$R/scripts/check.sh"
expect "a comment-only mention still warns" "sh scripts/check.sh" \
  "warn|CI runs ruff that the Suite Gate (TEST_CMD=sh scripts/check.sh) ${WARN_TAIL}"

# [10] the row is advisory
# shellcheck disable=SC2034  # accumulators read inside lib/preflight.sh
{ PF_RESULTS=""; PF_REMEDIATION=""; PF_COUNT_OK=0; PF_COUNT_WARN=0; PF_COUNT_ERR=0; }
pf_check_gate_parity "$FORT" "uv run pytest -q"
if grep -q '^gate-parity|warn|CI runs ruff, npm' <<<"$PF_RESULTS" \
   && [[ "$PF_COUNT_WARN" -eq 1 && "$PF_COUNT_ERR" -eq 0 ]] && preflight_exit_code; then
  ok "gate-parity row is a warning and preflight still passes"
else
  bad "row/exit: [$PF_RESULTS] warn=$PF_COUNT_WARN err=$PF_COUNT_ERR"
fi

# [11] the launcher checks after ensure_profile
launcher="$SCRIPT_DIR/herdr-loop-swarm.sh"
ep=$(grep -n 'ensure_profile "\$PWD" 1' "$launcher" | head -n1 | cut -d: -f1)
gp=$(grep -n 'gate_parity_check "\$PWD"' "$launcher" | head -n1 | cut -d: -f1)
if [[ -n "$ep" && -n "$gp" && "$gp" -gt "$ep" ]]; then
  ok "up checks gate parity after ensure_profile (lines $ep < $gp)"
else
  bad "up: ensure_profile at [${ep}], gate_parity_check at [${gp}]"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
[[ "$FAIL" -eq 0 ]]
```

- [ ] **Step 3: Run it to confirm it fails**

Run: `/bin/bash tests/test_gate_parity.sh`
Expected: `gate_parity_check: command not found`, then `suite ABORTED before its summary (pending rc=127)` from the suite guard.

- [ ] **Step 4: Implement in `lib/preflight.sh`**

Insert after the closing `}` of `pf_check_git_repo` and before `# ── Orchestration`:

```bash
# ── Gate parity ────────────────────────────────────────────────────────────
# A Suite Gate that skips a tool the repo's CI runs lets a promote turn main
# red (fortBLAST, Dec 5–6: every red run failed on ruff or the web suite).
# shortcut: a heuristic, so it only ever warns. A tool run through a `uses:`
# action (astral-sh/ruff-action) is invisible, and a file the gate names counts
# whole — a Makefile's other targets included.
PF_PARITY_TOOLS="pytest ruff mypy black flake8 npm pnpm yarn bun vitest jest eslint tsc cargo go make"

# _pf_ci_run_text WORKFLOW — the shell text of every `run:` step, block
# scalars included. A block ends at the first line indented no deeper than
# the `run` key, so a sibling `env:` is never read as shell.
_pf_ci_run_text() { # WORKFLOW
  awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    BEGIN { blk = -1 }
    blk >= 0 {
      if ($0 ~ /^[[:space:]]*$/) next
      if (indent($0) > blk) { print; next }
      blk = -1
    }
    /^[[:space:]]*(-[[:space:]]+)?run:/ {
      match($0, /run:/); key = RSTART - 1
      line = $0
      sub(/^[[:space:]]*(-[[:space:]]+)?run:[[:space:]]*/, "", line)
      if (line ~ /^[|>][-+]?[[:space:]]*$/) { blk = key; next }
      print line
    }' "$1"
}

# _pf_gate_text DIR TEST_CMD — TEST_CMD, every relative in-repo file it
# names, and the Makefile when it runs make.
_pf_gate_text() { # DIR TEST_CMD
  local dir="$1" cmd="$2" tok f
  local toks=()
  printf '%s\n' "$cmd"
  read -r -a toks <<<"$cmd"
  for tok in "${toks[@]}"; do
    f="$dir/${tok#./}"
    if [[ "$tok" != /* && -f "$f" ]]; then cat "$f"; fi
    if [[ "$tok" == make ]]; then
      for f in "$dir/GNUmakefile" "$dir/Makefile" "$dir/makefile"; do
        if [[ -f "$f" ]]; then cat "$f"; fi
      done
    fi
  done
  return 0
}

# gate_parity_check DIR TEST_CMD — one "STATUS|DETAIL" line: warn when a CI
# workflow runs a listed tool (whole word) that the gate's text never names.
# Comment lines count on neither side.
gate_parity_check() { # DIR TEST_CMD
  local dir="$1" cmd="$2" wf ci="" gate tool missing=""
  if [[ -z "${cmd//[[:space:]]/}" ]]; then
    printf 'ok|no profile yet\n'
    return 0
  fi
  for wf in "$dir"/.github/workflows/*.yml "$dir"/.github/workflows/*.yaml; do
    [[ -f "$wf" ]] || continue
    ci+=$(_pf_ci_run_text "$wf")$'\n'
  done
  if [[ -z "${ci//[[:space:]]/}" ]]; then
    printf 'ok|no CI workflows to compare\n'
    return 0
  fi
  ci=$(sed '/^[[:space:]]*#/d' <<<"$ci")
  gate=$(_pf_gate_text "$dir" "$cmd" | sed '/^[[:space:]]*#/d')
  for tool in $PF_PARITY_TOOLS; do
    grep -qw -- "$tool" <<<"$ci" || continue
    grep -qw -- "$tool" <<<"$gate" || missing+="${missing:+, }${tool}"
  done
  if [[ -n "$missing" ]]; then
    printf 'warn|CI runs %s that the Suite Gate (TEST_CMD=%s) does not — promoted commits can go red on CI\n' \
      "$missing" "$cmd"
  else
    printf 'ok|the Suite Gate names every tool CI runs\n'
  fi
}

# pf_check_gate_parity DIR TEST_CMD — gate_parity_check as the gate-parity
# row. Not part of preflight_run: on a first `up` no profile exists yet.
pf_check_gate_parity() { # DIR TEST_CMD
  local out
  out=$(gate_parity_check "$1" "$2")
  pf_record "gate-parity" "${out%%|*}" "${out#*|}"
}
```

`grep … <<<"$ci"` (a here-string, not `printf | grep -q`) matters: under `pipefail`, `grep -q` exiting early can SIGPIPE the writer and turn a match into a failure.

- [ ] **Step 5: Run cells 1–10 to confirm they pass (cell 11 still fails)**

Run: `/bin/bash tests/test_gate_parity.sh`
Expected: `10 passed, 1 failed`; the failure is cell 11 (`gate_parity_check at []`), which Task 2 closes.

- [ ] **Step 6: Lint**

Run: `shellcheck lib/preflight.sh && shellcheck --severity=warning tests/test_gate_parity.sh`
Expected: no output (production shell is strict; tests are held to warnings, as in `make lint`).

- [ ] **Step 7: Commit**

```bash
git add lib/preflight.sh tests/test_gate_parity.sh maps/tickets/ci-parity-2-gate-vs-ci-tools.md
git commit -m "feat: gate_parity_check compares the Suite Gate with CI's tools (#CI-PARITY-2)"
```

---

### Task 2: `up` and `doctor` surface it; lib-guide

**Files:**
- Modify: `herdr-loop-swarm.sh:239-240` (after `ensure_profile` and its `good "Profile — …"` line)
- Modify: `lib/cli/stampede-doctor.sh:166-167` (between `preflight_run` and `preflight_report_text`)
- Modify: `tests/test_cli_doctor.sh` (new case [12] before the final `printf` summary)
- Modify: `docs/lib-guide.md` (coverage-table row at ~95; `### lib/preflight.sh` entry at ~436-464)

**Interfaces:**
- Consumes: `gate_parity_check DIR TEST_CMD`, `pf_check_gate_parity DIR TEST_CMD` (Task 1); `read_profile_var KEY FILE` (`lib/profile.sh:37`); `warn MSG` (`lib/common.sh:101`).
- Produces: user-visible `⚠ Gate parity — CI runs …` line on `up`; `gate-parity` row in `doctor`.

- [ ] **Step 1: Write the failing doctor case**

In `tests/test_cli_doctor.sh`, insert before `printf '\n%d passed, %d failed\n'`:

```bash
# [12] gate parity (CI-PARITY-2): a TEST_CMD that skips a tool the repo's CI
# runs shows a gate-parity warning, and the warning never fails doctor.
mkdir -p "$SCRATCH/project/.herdr-swarm" "$SCRATCH/project/.github/workflows"
printf 'TEST_CMD="uv run pytest -q"\n' > "$SCRATCH/project/.herdr-swarm/profile.env"
printf 'jobs:\n  t:\n    steps:\n      - run: uv run ruff check .\n      - run: uv run pytest -q\n' \
  > "$SCRATCH/project/.github/workflows/ci.yml"
out=$("$REPO_ROOT/bin/stampede" doctor "$SCRATCH/project" 2>&1); rc=$?
check "gate-parity warning keeps doctor rc 0" 0 "$rc"
[[ "$out" == *"gate-parity"*"CI runs ruff that the Suite Gate"* ]] \
  && ok "doctor shows the gate-parity row" || bad "no gate-parity row: $out"
```

- [ ] **Step 2: Run both suites to confirm the new checks fail**

Run: `/bin/bash tests/test_cli_doctor.sh | tail -3; /bin/bash tests/test_gate_parity.sh | tail -1`
Expected: doctor `✗ no gate-parity row: …` (rc check passes); gate-parity `10 passed, 1 failed`.

- [ ] **Step 3: Wire `doctor`**

In `lib/cli/stampede-doctor.sh`, replace:

```bash
  preflight_run
  preflight_report_text
```

with:

```bash
  preflight_run
  # shellcheck disable=SC1091  # sibling lib: read_profile_var
  source "$root/lib/profile.sh"
  local test_cmd
  test_cmd=$(read_profile_var TEST_CMD "$repo/.herdr-swarm/profile.env") || test_cmd=""
  pf_check_gate_parity "$repo" "$test_cmd"
  preflight_report_text
```

(`|| test_cmd=""`: under `pipefail`, `read_profile_var` fails when the file has no `TEST_CMD` line.)

- [ ] **Step 4: Wire `up`**

In `herdr-loop-swarm.sh`, directly after
`good "Profile — repo: ${REPO:-local-only} · test: ${TEST_CMD} · ecosystem: ${ECOSYSTEM} · docs: ${DOCS_DIR}"`, insert:

```bash
# Checked here, not in preflight_run: TEST_CMD is settled only once
# ensure_profile has run. Advisory — it never stops a boot.
parity=$(gate_parity_check "$PWD" "$TEST_CMD")
[[ "${parity%%|*}" == warn ]] && warn "Gate parity — ${parity#*|}"
```

- [ ] **Step 5: Run both suites to confirm they pass**

Run: `/bin/bash tests/test_gate_parity.sh | tail -1; /bin/bash tests/test_cli_doctor.sh | tail -1`
Expected: `11 passed, 0 failed` and `… passed, 0 failed`.

- [ ] **Step 6: Live check against fortBLAST (read-only)**

Run: `bin/stampede doctor ~/_FortBLAST | grep gate-parity`
Expected: `⚠ gate-parity        CI runs ruff, npm that the Suite Gate (TEST_CMD=uv run pytest -q) does not — promoted commits can go red on CI` (until fortBLAST's Part A plan lands; then `✓ gate-parity … the Suite Gate names every tool CI runs`). Quote the actual line in the PR.

- [ ] **Step 7: Update `docs/lib-guide.md`**

Coverage-table row for `preflight.sh`: change the description to
`dependency verification before launch, startup hygiene, and Suite Gate ↔ CI parity`.

In `### lib/preflight.sh`:
- Consumers line: `herdr-loop-swarm.sh` (`preflight_run`, `gate_parity_check`) and `lib/cli/stampede-doctor.sh` (`preflight_run`, `pf_check_gate_parity`). Tests: add `test_gate_parity.sh` for parity.
- Contract line: `Three underscore helpers` → `Five underscore helpers`.
- Public functions, after the `preflight_hygiene` bullet group, add:

```markdown
  - `gate_parity_check DIR TEST_CMD` — one `STATUS|DETAIL` line: `warn` when a
    `.github/workflows` `run:` step uses a listed tool (whole word) that `TEST_CMD` and the
    relative files it names never mention. Advisory; `up` prints it right after
    `ensure_profile`. Blind to `uses:` actions.
  - `pf_check_gate_parity DIR TEST_CMD` — the same as the `gate-parity` row; `doctor` calls
    it. Never part of `preflight_run`: on a first `up` no profile exists yet.
```

Reopen the rendered entry and check the bullets nest under **Public functions**.

- [ ] **Step 8: Gate and commit**

Run: `make check`
Expected: green. Before MAIN-RED-1 lands, the only failure allowed is `tests/test_rotate.sh` D5 — quote the summary line if so and do not open the PR until it is green.

```bash
git add herdr-loop-swarm.sh lib/cli/stampede-doctor.sh tests/test_cli_doctor.sh docs/lib-guide.md
git commit -m "feat: up and doctor warn when the Suite Gate skips a tool CI runs (#CI-PARITY-2)"
```

---

### Task 3: Open the PR

- [ ] **Step 1: Mark the ticket and push the branch**

Set `status: resolved` in `maps/tickets/ci-parity-2-gate-vs-ci-tools.md` only after `make check` is green.

```bash
git add maps/tickets/ci-parity-2-gate-vs-ci-tools.md
git commit -m "docs: resolve CI-PARITY-2 (#CI-PARITY-2)"
git push -u origin ci-parity-2-gate-vs-ci
```

- [ ] **Step 2: Open the PR (do not merge)**

```bash
gh pr create --title "feat: warn when the Suite Gate skips a tool CI runs (#CI-PARITY-2)" --body-file - <<'EOF'
Adds a `gate-parity` advisory to `stampede up` (after `ensure_profile`) and `stampede doctor`:
it warns when a target repo's `.github/workflows` `run:` steps use a tool that `TEST_CMD`
never runs. Design: docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md (Part B).

Receipts:
- `/bin/bash tests/test_gate_parity.sh` → <paste summary line>
- `/bin/bash tests/test_cli_doctor.sh` → <paste summary line>
- `bin/stampede doctor ~/_FortBLAST | grep gate-parity` → <paste line>
- `make check` → <paste summary>
EOF
```

Replace each `<paste …>` with the real output before submitting. Stop here: merging needs explicit human approval.
