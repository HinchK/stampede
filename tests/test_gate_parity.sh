#!/usr/bin/env bash
# tests/test_gate_parity.sh — Suite Gate vs CI tool coverage (CI-PARITY-2)
#
# Hermetic scratch repos. The check is advisory: a warn never becomes an
# error, and it is not part of preflight_run.
#
set -euo pipefail

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0

TEST_DIR=$(mktemp -d /tmp/test-gparity-$$-XXXX)
TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
PASS=0
FAIL=0

cleanup() { rm -rf "$TEST_DIR"; }
trap 'suite_guard_wrap cleanup' EXIT

ok()  { printf '  ✓ [%s] %s\n' "$1" "$2"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ [%s] %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }
expect() { # LABEL DESC EXACT
  if [[ "$LINE" == "$3" ]]; then ok "$1" "$2"; else bad "$1" "$2 — got: $LINE"; fi
}

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/preflight.sh"

echo "── gate-parity suite (scratch: $TEST_DIR)"

repo() { # NAME — print a fresh repo dir
  local d="$TEST_DIR/$1"
  mkdir -p "$d"
  printf '%s\n' "$d"
}

wf() { # REPO BODY — write .github/workflows/ci.yml
  mkdir -p "$1/.github/workflows"
  printf '%s\n' "$2" > "$1/.github/workflows/ci.yml"
}

LINE=""
run_check() { # REPO TEST_CMD
  LINE=$(gate_parity_check "$1" "$2")
}

# fortBLAST's shape: pytest is the gate, CI also runs ruff and npm.
R=$(repo blast)
wf "$R" 'name: CI
on: [push]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: uv run ruff check .
      - run: uv run pytest -q
      - run: npm --prefix web test -- --run
      - run: npm --prefix web run build'
run_check "$R" "uv run pytest -q"
expect 1 "fortBLAST shape warns" \
  'warn|CI runs ruff, npm that the Suite Gate (TEST_CMD=uv run pytest -q) does not — promoted commits can go red on CI'

# A check.sh that names every CI tool is ok, including via ./scripts/check.sh.
R=$(repo superset)
wf "$R" 'jobs:
  test:
    steps:
      - run: uv run ruff check .
      - run: uv run pytest -q
      - run: npm test'
mkdir -p "$R/scripts"
printf '%s\n' 'ruff check .' 'pytest -q' 'npm test' > "$R/scripts/check.sh"
run_check "$R" "bash scripts/check.sh"
expect 2a "check.sh superset is ok" 'ok|the Suite Gate names every tool CI runs'
run_check "$R" "./scripts/check.sh"
expect 2b "./ path is the same file" 'ok|the Suite Gate names every tool CI runs'

# make test pulls the Makefile in whole.
R=$(repo via-make)
wf "$R" 'jobs:
  test:
    steps:
      - run: ruff check .
      - run: npm test'
printf '%s\n' 'test:' '	ruff check .' '	npm test' > "$R/Makefile"
run_check "$R" "make test"
expect 3 "make test indirection is ok" 'ok|the Suite Gate names every tool CI runs'

# No workflows, and no profile, are each ok and say why.
R=$(repo bare)
run_check "$R" "pytest -q"
expect 4 "no workflows" 'ok|no CI workflows to compare'
wf "$R" 'jobs:
  test:
    steps:
      - run: ruff check .'
run_check "$R" ""
expect 5 "empty TEST_CMD" 'ok|no profile yet'

# A block scalar stops at the sibling env key. cargo lives only in env.
R=$(repo block)
wf "$R" 'jobs:
  test:
    steps:
      - name: suite
        run: |
          pytest -q
        env:
          TOOL: cargo
      - run: echo done'
run_check "$R" "pytest -q"
expect 6 "env sibling is not shell" 'ok|the Suite Gate names every tool CI runs'

# A folded block is shell; the sibling env value is not. npm is covered, eslint is not, ruff is only in env.
R=$(repo folded)
wf "$R" 'jobs:
  t:
    steps:
      - run: |
          npm ci
          npm test
        env:
          TOOL: ruff
      - name: lint
        run: >-
          npx eslint .'
run_check "$R" "npm test"
expect 6b "folded block counts, env does not" \
  'warn|CI runs eslint that the Suite Gate (TEST_CMD=npm test) does not — promoted commits can go red on CI'

# go is its own word. cargo in the gate must not satisfy it.
R=$(repo goword)
wf "$R" 'jobs:
  t:
    steps:
      - run: go test ./...'
run_check "$R" "cargo test"
expect 7b "go is not covered by cargo" \
  'warn|CI runs go that the Suite Gate (TEST_CMD=cargo test) does not — promoted commits can go red on CI'

# cargo must not also be reported as go.
R=$(repo cargo)
wf "$R" 'jobs:
  test:
    steps:
      - run: cargo test'
run_check "$R" "true"
expect 7 "cargo is missing and go is not" \
  'warn|CI runs cargo that the Suite Gate (TEST_CMD=true) does not — promoted commits can go red on CI'

# A comment is not coverage, on the gate side or the CI side.
R=$(repo comments)
wf "$R" 'jobs:
  test:
    steps:
      - run: |
          # just a note
          ruff check .'
mkdir -p "$R/scripts"
printf '%s\n' '# ruff check .' 'echo fine' > "$R/scripts/check.sh"
run_check "$R" "bash scripts/check.sh"
expect 8 "comment-only mention still warns" \
  'warn|CI runs ruff that the Suite Gate (TEST_CMD=bash scripts/check.sh) does not — promoted commits can go red on CI'

# The row is a warning. It must not flip the preflight verdict.
R=$(repo verdict)
wf "$R" 'jobs:
  test:
    steps:
      - run: ruff check .'
PF_RESULTS=""
# shellcheck disable=SC2034  # pf_record in the sourced lib reads these
PF_REMEDIATION=""
# shellcheck disable=SC2034
PF_COUNT_OK=0
# shellcheck disable=SC2034
PF_COUNT_WARN=0
# shellcheck disable=SC2034
PF_COUNT_ERR=0
pf_check_gate_parity "$R" "pytest -q"
case "$PF_RESULTS" in
  'gate-parity|warn|'*) ok 9a "recorded as warn" ;;
  *) bad 9a "got: $PF_RESULTS" ;;
esac
if preflight_exit_code; then ok 9b "preflight_exit_code stays 0"; else bad 9b "verdict flipped"; fi

# up calls the check once TEST_CMD is settled, not inside preflight_run.
LAUNCHER="$SCRIPT_DIR/herdr-loop-swarm.sh"
ensure_at=$(grep -n 'ensure_profile "\$PWD" 1' "$LAUNCHER" | head -n1 | cut -d: -f1)
parity_at=$(grep -n 'gate_parity_check "\$PWD" "\$TEST_CMD"' "$LAUNCHER" | head -n1 | cut -d: -f1)
if [[ -n "$ensure_at" && -n "$parity_at" && "$parity_at" -gt "$ensure_at" && $((parity_at - ensure_at)) -le 8 ]]; then
  ok 10 "up calls gate_parity_check after ensure_profile"
else
  bad 10 "ensure=$ensure_at parity=$parity_at"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
[[ "$FAIL" -eq 0 ]]
