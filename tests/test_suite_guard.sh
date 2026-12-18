#!/usr/bin/env bash
# tests/test_suite_guard.sh — the abort sentinel (VERDICT-4).
#
# A suite that dies mid-run must exit non-zero and say so. Under the bash 3.2
# floor the two common death classes — a `set -u` unbound variable and a
# failed `source` — exit with a PENDING STATUS OF 0 (probed 2026-12-09,
# /bin/bash 3.2.57), so no trap that merely preserves $? can catch them; the
# only reliable witness is completion. This suite proves the sentinel
# mechanism on miniature suites that adopt it exactly the way the real ones
# do, and keeps two in-shell seeded pairs for its teeth.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/test-sg-$$-XXXX)

PASS=0; FAIL=0
ok()  { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }
expect() { # LABEL GOT WANT MSG
  if [[ "$3" == "$2" ]]; then ok "$1"; else bad "$1 (wanted $3, got $2)"; fi
}

# shellcheck disable=SC1091  # shared seeded-pair helper (SEEDED-1)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/seed.sh"

# This suite adopts the sentinel before its first fallible line (the source
# below), so that even its own setup death is loud rather than rc 0.
trap 'suite_guard_wrap rm -rf "$T"' EXIT
SUITE_DONE=0

# shellcheck disable=SC1091  # the helper under test (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"

# ── miniature suites ────────────────────────────────────────────────────────
mini() { # FILE BODY — write $T/FILE adopting the sentinel, with BODY as its tests
  {
    printf '#!/bin/bash\nset -euo pipefail\n'
    printf 'M=$(mktemp -d "%s/m-XXXXXX")\n' "$T"
    printf 'echo "DIR $M"\n'
    printf 'source "%s/tests/helpers/suite-guard.sh"\n' "$ROOT"
    printf 'trap %s EXIT\n' "'suite_guard_wrap rm -rf \"\$M\"'"
    printf 'SUITE_DONE=0\n'
    printf '%s\n' "$2"
  } > "$T/$1"
}

mini_plain() { # FILE BODY — the OLD shape: a bare trap, no sentinel
  {
    printf '#!/bin/bash\nset -euo pipefail\n'
    printf 'M=$(mktemp -d "%s/m-XXXXXX")\n' "$T"
    printf 'echo "DIR $M"\n'
    printf 'trap %s EXIT\n' "'rm -rf \"\$M\"'"
    printf '%s\n' "$2"
  } > "$T/$1"
}

# Each miniature runs under the suite's own interpreter, the way a real suite
# runs under whatever invoked it (/bin/bash under make test; 5.x on the Ubuntu
# leg). Pinned to /bin/bash, a bash 5 run of this suite on macOS said nothing
# about bash 5 — the minis were still 3.2's.
run_mini() { # FILE → rc; stdout in FILE.out, stderr in FILE.err
  "$BASH" "$T/$1" > "$T/$1.out" 2> "$T/$1.err" && rc=0 || rc=$?
}

aborted() { grep -q 'ABORTED before its summary' "$T/$1.err"; }
mini_dir() { awk '/^DIR /{print $2}' "$T/$1.out"; }

# ── 1. a completed suite keeps its own status ───────────────────────────────
mini 1-pass.sh 'echo one; SUITE_DONE=1; FAIL=0; (( FAIL == 0 ))'
run_mini 1-pass.sh
expect 1a "$rc" 0 "a completed passing suite keeps rc 0"
if aborted 1-pass.sh; then bad "1b no ABORTED message on a completed suite"; else ok "1b no ABORTED message on a completed suite"; fi
[[ ! -d "$(mini_dir 1-pass.sh)" ]] \
  && ok "1c the wrapped cleanup still removed the scratch dir" \
  || bad "1c scratch dir survived: $(mini_dir 1-pass.sh)"

mini 2-fail.sh 'echo one; SUITE_DONE=1; FAIL=1; (( FAIL == 0 ))'
run_mini 2-fail.sh
expect 2a "$rc" 1 "a counted failure stays rc 1"
if aborted 2-fail.sh; then bad "2b a failing summary is not an abort"; else ok "2b a failing summary is not an abort"; fi

mini 5-deliberate.sh 'echo skipping; SUITE_DONE=1; exit 2'
run_mini 5-deliberate.sh
expect 5a "$rc" 2 "a deliberate early exit keeps its own rc"
if aborted 5-deliberate.sh; then bad "5b a deliberate early exit is not an abort"; else ok "5b a deliberate early exit is not an abort"; fi

# ── 2. a suite that dies mid-run is red and says so ─────────────────────────
mini 3-unbound.sh 'echo one; echo "$NOPE_GUARD"; echo two'
run_mini 3-unbound.sh
expect 3a "$rc" 1 "an unbound-variable death exits 1, not the pending 0"
if aborted 3-unbound.sh; then ok "3b the death is named: ABORTED before its summary"; else bad "3b no ABORTED message"; fi
[[ ! -d "$(mini_dir 3-unbound.sh)" ]] \
  && ok "3c cleanup still ran for the dead suite" \
  || bad "3c scratch dir survived the death"

mini 4-source.sh "source \"$T/absent.sh\""
run_mini 4-source.sh
expect 4a "$rc" 1 "a failed source exits 1, not the pending 0"
if aborted 4-source.sh; then ok "4b the failed source is named as an abort"; else bad "4b no ABORTED message"; fi

mini 6-operand.sh 'false || echo "$NOPE_OPERAND"; echo after'
run_mini 6-operand.sh
expect 6a "$rc" 1 "a death inside a || operand is red"
if aborted 6-operand.sh; then ok "6b the ||-operand death is named as an abort"; else bad "6b no ABORTED message"; fi

# ── 3. the old shape is the false green this ticket exists to close ─────────
# The control's rc is the interpreter's to give, not this suite's to pick. On
# the 3.2 floor an unbound death carries a PENDING status of 0, so the old
# trap's successful rm is the script's status: rc 0, the false green itself.
# Bash 4+ keeps the status that was in effect when the trap fired, so there
# the old shape is already red. Both are pinned, by the same boundary 12d
# uses below — each says why the 3.2 leg needs the sentinel.
mini_plain 9-old.sh 'echo one; echo "$NOPE_GUARD"; echo two'
run_mini 9-old.sh
if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
  expect 9a "$rc" 0 "control: the old bare trap false-greens on the 3.2 floor (rc 0 over the same death)"
else
  expect 9a "$rc" 1 "control: on bash ${BASH_VERSINFO[0]} the old bare trap is already red (the false green is the 3.2 floor's)"
fi
[[ ! -d "$(mini_dir 9-old.sh)" ]] \
  && ok "9b control: the old trap still cleans up (the status, not the cleanup, was the bug)" \
  || bad "9b control: old trap left the scratch dir"

# ── 4. seeded pairs (SEEDED-1): the sentinel's two decisions have teeth ─────
# (a) the flag check. Seeded to compare against 0, a completed call aborts.
sg_a_body='( SUITE_DONE=1; suite_guard_wrap true )'
if eval "$sg_a_body" >/dev/null 2>&1; then ok "10a healthy half: a completed call exits 0"
else bad "10a healthy half: a completed call did not exit 0"; fi
if with_seeded_defect suite_guard_wrap 's/== 1 \]\]; then/== 0 ]]; then/' "$sg_a_body"; then
  ok "10b seeded half: without the flag check a completed call aborts (teeth proven)"
else
  bad "10b seeded half: the seed changed nothing or the body passed anyway"
fi

# (b) the abort exit. Seeded to exit the pending rc instead of 1, the
# pending-0 death class (an unbound variable, a failed source) is green again.
sg_b_body='! ( SUITE_DONE=0; suite_guard_wrap true )'
if eval "$sg_b_body" >/dev/null 2>&1; then ok "11a healthy half: an aborting call exits non-zero"
else bad "11a healthy half: an aborting call exited 0"; fi
if with_seeded_defect suite_guard_wrap 's/^    exit 1$/    exit "$rc"/' "$sg_b_body"; then
  ok "11b seeded half: exiting the pending rc instead of 1 re-opens the false green (teeth proven)"
else
  bad "11b seeded half: the seed changed nothing or the body passed anyway"
fi

# ── 5. a real suite's mid-run death is red, and make test names it ─────────
# VERDICT-4 criterion 2 — the ticket's own repro shape: a planted unbound
# variable in a scratch COPY of a real suite (tests/test_arbiter.sh, the
# ticket's target) must exit non-zero under /bin/bash, and make test must
# name the suite. Both shapes are derived from the LIVE file: the guarded
# copy as it ships, and a bare copy with the sentinel adoption
# sed-reverted — the old shape. That derivation is the pair: if the
# adoption is ever reverted in the real suites, 12a/12b fail here.
PAIR_DIR="$T/v4pair"
mkdir -p "$PAIR_DIR/helpers"
cp "$ROOT/tests/helpers/suite-guard.sh" "$PAIR_DIR/helpers/suite-guard.sh"
cp "$ROOT/tests/test_arbiter.sh" "$PAIR_DIR/guarded.sh"
# plant the death right after the suite's EXIT trap (as the ticket did)
awk '{ print; if ($0 ~ /^trap '\''suite_guard_wrap cleanup'\'' EXIT$/) print "echo \"$NOPE_V4_PAIR\"" }' \
  "$PAIR_DIR/guarded.sh" > "$PAIR_DIR/guarded.sh.new" && mv "$PAIR_DIR/guarded.sh.new" "$PAIR_DIR/guarded.sh"
run_mini v4pair/guarded.sh
expect 12a "$rc" 1 "a planted unbound death in a copy of test_arbiter.sh exits 1, not the pending 0"
if aborted v4pair/guarded.sh; then ok "12b the death is named: ABORTED before its summary"; else bad "12b no ABORTED message from the real-suite copy"; fi

# the reverted (old) shape: silent, and on the bash 3.2 floor, a false green
sed -e '/shared abort sentinel (VERDICT-4)/d' \
    -e '/helpers\/suite-guard.sh/d' \
    -e '/^SUITE_DONE=0$/d' \
    -e 's|trap '\''suite_guard_wrap cleanup'\'' EXIT|trap cleanup EXIT|' \
    -e '/^SUITE_DONE=1$/d' \
    "$ROOT/tests/test_arbiter.sh" > "$PAIR_DIR/bare.sh"
awk '{ print; if ($0 ~ /^trap cleanup EXIT$/) print "echo \"$NOPE_V4_PAIR\"" }' \
  "$PAIR_DIR/bare.sh" > "$PAIR_DIR/bare.sh.new" && mv "$PAIR_DIR/bare.sh.new" "$PAIR_DIR/bare.sh"
run_mini v4pair/bare.sh
if aborted v4pair/bare.sh; then bad "12c the old shape never names its death — it did"; else ok "12c the reverted shape stays silent (no ABORTED message)"; fi
if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
  # the exact false green this ticket exists to close (bash 3.2 pending rc 0)
  expect 12d "$rc" 0 "control: the reverted copy still false-greens on the 3.2 floor"
fi

# make test reports the aborting suite by name
if make -C "$ROOT" test TESTS="$PAIR_DIR/guarded.sh" >"$T/v4pair/make.out" 2>"$T/v4pair/make.err"; then
  bad "12e make test should fail on the aborting suite copy"
elif grep -qF "FAILED: $PAIR_DIR/guarded.sh" "$T/v4pair/make.err"; then
  ok "12e make test names the aborting suite (FAILED: …/v4pair/guarded.sh)"
else
  bad "12e make test failed without naming the suite: $(tail -2 "$T/v4pair/make.err")"
fi

# ── 6. adoption is total ────────────────────────────────────────────────────
# VERDICT-4 criterion 1: every suite that has an EXIT trap. A suite added
# later with a bare trap would quietly reopen the false green, so the claim
# is read from the live tree — the same glob make test runs — not remembered.
bare=""
for suite in "$ROOT"/tests/test_*.sh; do
  if grep -qE '^[[:space:]]*trap .* EXIT' "$suite" && ! grep -q 'suite_guard_wrap' "$suite"; then
    bare+=" $(basename "$suite")"
  fi
done
if [[ -z "$bare" ]]; then
  ok "13a every tests/test_*.sh with an EXIT trap wraps it in suite_guard_wrap"
else
  bad "13a suites with a bare EXIT trap (no sentinel):${bare}"
fi

# ── summary ────────────────────────────────────────────────────────────────
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
