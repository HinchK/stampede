#!/usr/bin/env bash
# tests/test_suite_sentinel.sh — a suite that dies before its summary is red, under /bin/bash 3.2 and 5.
# shellcheck disable=SC2016  # assertion bodies are single-quoted eval strings
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRATCH=$(mktemp -d)
source "$ROOT/tests/helpers/sentinel.sh"
source "$ROOT/tests/helpers/seed.sh"
suite_trap 'rm -rf "$SCRATCH"'

PASS=0
FAIL=0
ok()  { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ %s\n' "$1"; FAIL=$((FAIL + 1)); }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
seeded() { # NAME FN SED BODY — the body is red with the seed planted
  local rc=0
  with_seeded_defect "$2" "$3" "$4" || rc=$?
  case "$rc" in
    0) ok "$1" ;;
    1) bad "$1 (no teeth: passed with the seed planted)" ;;
    *) bad "$1 (seed rotted)" ;;
  esac
}

BASH_MAJOR=$(/bin/bash -c 'echo "${BASH_VERSINFO[0]}"')

echo '==> 1: suite_exit decides by the flag, never by $?'
exit_of() { ( "$@" ) >/dev/null 2>"$SCRATCH/exit.err" && echo 0 || echo $?; }
aborted_is_red() { [[ $(exit_of suite_exit 0 '') == 1 ]] && grep -q 'ABORTED before its summary' "$SCRATCH/exit.err"; }
check '1a: rc 0 with the flag unset exits 1 and says ABORTED' aborted_is_red
seeded '1a: seeded — an exit that trusts $? loses the abort' suite_exit 's/exit 1;/exit "$rc";/' aborted_is_red
check '1b: a finished suite keeps rc 0' '[[ $( (SUITE_DONE=1; exit_of suite_exit 0 "") ) == 0 ]]'
check '1c: a failed summary keeps its status and prints no ABORTED' \
  '[[ $(exit_of suite_exit 1 "") == 1 ]] && ! grep -q ABORTED "$SCRATCH/exit.err"'
check '1d: the trap body runs before the verdict' \
  '( suite_exit 1 "touch \"$SCRATCH/body-ran\"" ) 2>/dev/null; [[ -f "$SCRATCH/body-ran" ]]'

echo '==> 2: a planted abort in a real suite, through make test'
plant() { # DEFECT [HELPER-SED] — DEFECT goes after suite_trap in a scratch tree; sets RUN_RC, RUN_OUT
  local tree="$SCRATCH/tree"
  rm -rf "$tree"; mkdir -p "$tree"
  cp -R "$ROOT/tests" "$ROOT/lib" "$ROOT/Makefile" "$tree/"
  awk -v d="$1" '{print} /^suite_trap /{print d}' "$ROOT/tests/test_tickets.sh" > "$tree/tests/test_tickets.sh"
  if [[ -n "${2:-}" ]]; then
    sed "$2" "$ROOT/tests/helpers/sentinel.sh" > "$tree/tests/helpers/sentinel.sh"
    if cmp -s "$ROOT/tests/helpers/sentinel.sh" "$tree/tests/helpers/sentinel.sh"; then
      echo 'plant: helper seed matched nothing' >&2; return 2
    fi
  fi
  RUN_RC=0
  RUN_OUT=$(make -C "$tree" test TESTS=tests/test_tickets.sh 2>&1) || RUN_RC=$?
}
OLD_SHAPE='s/exit 1$/exit "$rc"/'

plant 'exit 0'
[[ "$RUN_RC" != 0 && "$RUN_OUT" == *'✖ FAILED: tests/test_tickets.sh'* && "$RUN_OUT" == *'ABORTED before its summary'* ]] \
  && ok '2a: a suite that exits 0 mid-run fails, and make test names it' || bad "2a: rc=$RUN_RC out=$RUN_OUT"
plant 'exit 0' "$OLD_SHAPE"
[[ "$RUN_RC" == 0 && "$RUN_OUT" == *'All suites green (1)'* ]] \
  && ok '2a: seeded — without the sentinel the same run is green' || bad "2a seeded: rc=$RUN_RC out=$RUN_OUT"

plant 'echo "$NOPE_UNBOUND_VAR_XYZ"'
[[ "$RUN_RC" != 0 && "$RUN_OUT" == *'✖ FAILED: tests/test_tickets.sh'* ]] \
  && ok '2b: an unbound variable after the trap fails, and make test names it' || bad "2b: rc=$RUN_RC out=$RUN_OUT"
if [[ "$BASH_MAJOR" == 3 ]]; then
  plant 'echo "$NOPE_UNBOUND_VAR_XYZ"' "$OLD_SHAPE"
  [[ "$RUN_RC" == 0 && "$RUN_OUT" == *'All suites green (1)'* ]] \
    && ok '2b: seeded — on bash 3.2 the old shape reports the dead suite green' || bad "2b seeded: rc=$RUN_RC out=$RUN_OUT"
else
  printf '  · 2b seeded half needs /bin/bash 3.2 (this host has %s); bash 5 exits 1 here on its own\n' "$BASH_MAJOR"
fi

echo '==> 3: every suite with an EXIT trap goes through the sentinel'
missing=""
for f in "$ROOT"/tests/test_*.sh; do
  grep -qE '^[[:space:]]*trap .* EXIT' "$f" && missing="$missing ${f##*/}(plain trap)"
  if grep -q '^suite_trap ' "$f" || grep -q '^ *suite_trap ' "$f"; then
    [[ "$(tail -n 1 "$f")" == suite_done ]] || missing="$missing ${f##*/}(last line)"
  fi
done
[[ -z "$missing" ]] && ok '3a: no plain EXIT trap; suite_done is the last line wherever suite_trap is used' \
  || bad "3a:$missing"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 )) || exit 1
suite_done
