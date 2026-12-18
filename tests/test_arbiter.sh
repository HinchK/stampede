#!/usr/bin/env bash
# tests/test_arbiter.sh — automated suite for lib/arbiter.sh (P2-4)
# Scratch git repo in /tmp/test-arb-$$; cleans up after itself. Exit 0 = pass.
#
# shellcheck disable=SC2016  # assertion bodies are single-quoted eval strings
# shellcheck disable=SC2034  # vars are consumed inside those eval strings
set -euo pipefail

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0

# GATE-1 hygiene: $HERDR_PANE_ID is exported into every Herdr-managed pane
# (agent seats AND the supervisor's gate pane), and arbiter_promote now
# refuses when it finds a live agent in the calling pane. The suite is
# hermetic by design, so scrub the ambient identity here. With no pane id,
# promote and grant-session allow only a terminal. The allow-path calls
# below take their stdin from a pty; the rest of the suite does not, because
# a tty stdin changes how the gate's process group receives signals.
unset HERDR_PANE_ID

TEST_DIR=$(mktemp -d /tmp/test-arb-$$-XXXX)
TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
REPO="$TEST_DIR/repo"
Q="$REPO/.herdr-swarm/integration.jsonl"
SV="$REPO/.herdr-swarm/session-verdicts.jsonl"
IREF="refs/heads/swarm/ptest/integration"
PASS=0
FAIL=0

cleanup() {
  [[ -n "${PTY_HOLDER:-}" ]] && kill "$PTY_HOLDER" 2>/dev/null || true
  rm -rf "$TEST_DIR"
}
trap 'suite_guard_wrap cleanup' EXIT
if [[ ! -t 0 ]]; then
  python3 -c '
import os, pty, signal, sys, time
master, slave = pty.openpty()
open(sys.argv[1], "w").write(os.ttyname(slave))
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
time.sleep(3600)
' "$TEST_DIR/pty.name" &
  PTY_HOLDER=$!
  for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [[ -s "$TEST_DIR/pty.name" ]] && break
    sleep 0.05
  done
  PTY_PATH=$(cat "$TEST_DIR/pty.name")
fi
# Already a terminal: the allow-path redirects can use it directly.
PTY_PATH="${PTY_PATH:-/dev/stdin}"

ok()   { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad()  { printf '  ✗ %s\n' "$1"; FAIL=$((FAIL + 1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
ck()   { # TICKET WANT_STATUS LABEL
  got=$(jq -r -s --arg t "$1" '[.[] | select((.ticket|tostring) == $t)] | .[-1].status // "none"' "$Q" 2>/dev/null || printf 'err')
  if [[ "$got" == "$2" ]]; then ok "$3"; else bad "$3 (wanted $2, got $got)"; fi
}
cks()  { # STRING-TICKET WANT_STATUS LABEL — repo ticket ids are strings (P3-4-spec)
  got=$(jq -r -s --arg t "$1" '[.[] | select((.ticket|tostring) == $t)] | .[-1].status // "none"' "$Q" 2>/dev/null || printf 'err')
  if [[ "$got" == "$2" ]]; then ok "$3"; else bad "$3 (wanted $2, got $got)"; fi
}

# shellcheck disable=SC1091  # sibling lib under test
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/arbiter.sh"

# The gate under test needs a bound: timeout(1), gtimeout(1), or the Python
# fallback in lib/gate_timeout.py (GATE-HERM-2). Fail once, with the remedy,
# instead of cascading into a dozen downstream assertion failures that all
# blame the arbiter for a missing binary (DOG-15).
if ! resolve_gate_timeout; then
  printf 'test_arbiter: cannot run — no runnable timeout(1) and no Python for lib/gate_timeout.py (remedy above)\n' >&2
  SUITE_DONE=1
  exit 1
fi

commit_at() { # DIR MSG — commit all in DIR, print sha
  git -C "$1" add -A >/dev/null
  git -C "$1" -c user.email=t@t -c user.name=t commit -q -m "$2"
  git -C "$1" rev-parse HEAD
}

export REPO_DIR="$REPO" STATE_DIR="$REPO/.herdr-swarm" PROJECT_SLUG="ptest" BASE_BRANCH="main"

echo "── arbiter suite (scratch: $REPO)"

# ── fixture ────────────────────────────────────────────────────────────────
mkdir -p "$REPO"
git -C "$REPO" init -q -b main
printf '#!/bin/sh\nexit 0\n' > "$REPO/check.sh"
printf '.herdr-swarm/\n' > "$REPO/.gitignore"
sha_base=$(commit_at "$REPO" baseline)
export TEST_CMD="sh ./check.sh"

git -C "$REPO" branch "swarm/ptest/seat-a" main
git -C "$REPO" branch "swarm/ptest/seat-b" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wa" "swarm/ptest/seat-a"
printf 'alpha\n' > "$TEST_DIR/wa/alpha.txt"
SHA_A=$(commit_at "$TEST_DIR/wa" "seat-a work")
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wb" "swarm/ptest/seat-b"
printf 'bravo\n' > "$TEST_DIR/wb/bravo.txt"
SHA_B=$(commit_at "$TEST_DIR/wb" "seat-b work")
git -C "$REPO" branch "swarm/ptest/seat-c" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wc" "swarm/ptest/seat-c"

# ── 1. enqueue + supersession ──────────────────────────────────────────────
arbiter_enqueue 201 seat-a "$SHA_A"
arbiter_enqueue 202 seat-b "$SHA_B"
check "enqueue appends two queued records" \
  '[[ $(jq -s "[.[] | select(.status == \"queued\")] | length" "$Q") == 2 ]]'
check "queue stays JSONL (one object per line)" \
  '[[ $(jq -s "length" "$Q") == $(grep -c . "$Q") ]]'

arbiter_enqueue 201 seat-a "$SHA_A"          # identical re-enqueue
check "identical re-enqueue does not supersede" \
  '[[ $(jq -s "[.[] | select(.status == \"superseded\")] | length" "$Q") == 0 ]]'

git -C "$REPO" worktree add -q --detach "$TEST_DIR/wa2" "swarm/ptest/seat-a" 2>/dev/null || true
printf 'a2\n' > "$TEST_DIR/wa2/a2.txt"
SHA_A2=$(commit_at "$TEST_DIR/wa2" "seat-a v2")
arbiter_enqueue 201 seat-a "$SHA_A2"          # newer sha for same ticket
check "newer sha supersedes older queued record" \
  '[[ $(jq -s --arg s1 "$SHA_A" "[.[] | select(.sha == \$s1)] | map(select(.status == \"superseded\")) | length" "$Q") == 1 ]]'
# restore deterministic state: drop the A2 records, requeue A
jq -s --arg s2 "$SHA_A2" 'map(select(.sha != $s2)) | .[]' "$Q" > "$Q.tmp" && mv "$Q.tmp" "$Q"
arbiter_enqueue 201 seat-a "$SHA_A"
git -C "$REPO" worktree remove --force "$TEST_DIR/wa2" >/dev/null 2>&1 || true

# ── 2. drain: ff integration + diverged merge ─────────────────────────────
# ARB-SLUG-1: the integration ref is initialized EXPLICITLY — this fixture
# used to rely on drain's implicit create-if-missing, which is exactly the
# phantom-branch mechanism this suite now proves is gone.
arbiter_init_ref >/dev/null 2>&1
arbiter_drain 2>/dev/null
ck 201 integrated "drain: #201 integrated"
ck 202 integrated "drain: #202 integrated"
check "#201 gated sha is reachable from integration ref" \
  'git -C "$REPO" merge-base --is-ancestor "$SHA_A" '"$IREF"''
check "#202 gated sha is reachable from integration ref" \
  'git -C "$REPO" merge-base --is-ancestor "$SHA_B" '"$IREF"''
check "records log full-sha CAS integration_before" \
  '[[ $(jq -r -s --arg t3 201 "[.[] | select((.ticket|tostring) == \$t3 and .status == \"integrated\")] | .[0].integration_before | length" "$Q") == 40 ]]'
check "integration tree contains both seats' files (merge or ff chain)" '
  integ=$(git -C "$REPO" rev-parse '"$IREF"')
  git -C "$REPO" cat-file -p "${integ}:alpha.txt" | grep -q alpha \
    && git -C "$REPO" cat-file -p "${integ}:bravo.txt" | grep -q bravo'
check "main untouched by drain" \
  '[[ $(git -C "$REPO" rev-parse main) == "$sha_base" ]]'

# ── 2b. INTEG-REC-1: integration files a durable green verdict ─────────────
# #201 exercised the fast-forward path, #202 the off-branch --no-ff merge —
# both must land a supervisor-schema green record in session-verdicts.jsonl
# so ROUTE-5 docs sweeps find their precondition without a supervisor harvest.
check "drain created the session verdict log" \
  '[[ -f "$SV" ]]'
check "#201 (ff path) filed green verdict: full sha, exit 0, INTEGRATED line" \
  'jq -e -s --arg t 201 --arg s "$SHA_A" "any(.[]; (.ticket|tostring) == \$t and .sha == \$s and .seat == \"seat-a\" and .suite == \"green\" and .exit_code == 0 and .verdict == (\"INTEGRATED #\" + \$t + \" \" + \$s))" "$SV" >/dev/null'
check "#202 (merge path) filed green verdict: full sha, exit 0, INTEGRATED line" \
  'jq -e -s --arg t 202 --arg s "$SHA_B" "any(.[]; (.ticket|tostring) == \$t and .sha == \$s and .seat == \"seat-b\" and .suite == \"green\" and .exit_code == 0 and .verdict == (\"INTEGRATED #\" + \$t + \" \" + \$s))" "$SV" >/dev/null'

# 2c. canonicalisation: a short-sha enqueue still records the FULL 40-char sha
git -C "$REPO" branch "swarm/ptest/seat-n" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wn" "swarm/ptest/seat-n"
printf 'november\n' > "$TEST_DIR/wn/november.txt"
SHA_N=$(commit_at "$TEST_DIR/wn" "seat-n work")
arbiter_enqueue 214 seat-n "${SHA_N:0:7}"
arbiter_drain 2>/dev/null
ck 214 integrated "short-sha record still integrates"
check "verdict record carries the canonical full 40-char sha" \
  '[[ $(jq -r -s --arg t 214 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0].sha | length" "$SV") == 40 ]]'
check "canonical sha equals the committed full sha" \
  '[[ $(jq -r -s --arg t 214 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0].sha" "$SV") == "$SHA_N" ]]'

# ── 2d. HASH-1: evidence hash + host/pid on integration verdict rows ──────
check "#201 verdict row carries host (non-empty) and numeric pid" \
  'jq -e -s --arg t 201 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0] | (.host | type == \"string\" and length > 0) and (.pid | type == \"number\")" "$SV" >/dev/null'
EXPECT_A_SHA=$(shasum -a 256 "$REPO/.herdr-swarm/gate-logs/arbiter-201-${SHA_A:0:7}.log" | awk '{print $1}')
check "#201 gate_log_sha256 matches an independent shasum -a 256 of the gate log" \
  '[[ $(jq -r -s --arg t 201 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0].gate_log_sha256 // \"none\"" "$SV") == "'"$EXPECT_A_SHA"'" ]]'
# ungated integration (no TEST_CMD): host/pid still recorded, no hash fabricated
git -C "$REPO" branch "swarm/ptest/seat-p" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wp" "swarm/ptest/seat-p"
printf 'papa\n' > "$TEST_DIR/wp/papa.txt"
SHA_P=$(commit_at "$TEST_DIR/wp" "seat-p work")
TEST_CMD="" arbiter_enqueue 215 seat-p "$SHA_P" >/dev/null 2>&1
TEST_CMD="" arbiter_drain 2>/dev/null
ck 215 integrated "ungated integration completes (no TEST_CMD)"
check "#215 ungated row: host/pid present, gate_log_sha256 absent (never fabricated)" \
  'jq -e -s --arg t 215 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0] | (.host | type == \"string\" and length > 0) and (.pid | type == \"number\") and (.gate_log_sha256 == null)" "$SV" >/dev/null'
# ── 2e. SESSION-1: every ledger row carries the telemetry session_id ───────
# `army score` joins trace, verdicts and queue on one session id; rows that
# omit it can never be session-scored.
SESS_WANT=$(cat "$REPO/.herdr-swarm/telemetry-session")
check "telemetry session id was minted for the arbiter state dir" \
  '[[ "$SESS_WANT" == swarm-* ]]'
check "#201 verdict row carries the telemetry session_id" \
  '[[ $(jq -r -s --arg t 201 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0].session_id // \"none\"" "$SV") == "$SESS_WANT" ]]'
check "#215 ungated verdict row carries the session_id too" \
  '[[ $(jq -r -s --arg t 215 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | .[0].session_id // \"none\"" "$SV") == "$SESS_WANT" ]]'
check "every integration.jsonl row carries the session_id" \
  'jq -e -s --arg s "$SESS_WANT" "length > 0 and all(.[]; .session_id == \$s)" "$Q" >/dev/null'

# ── 2f. SESSION-1 after review: telemetry never gates a queue write ────────
# The session id is metadata. When it cannot be minted (here: the session
# file's path is a directory), an enqueue, a status rewrite and a verdict
# record must all still succeed, and no row may carry an EMPTY session_id:
# "" is neither absent nor a join key. Each call runs in a fresh bash under
# the library's own `set -euo pipefail`, the way the drain calls it: a failed
# mint inside the writer must not abort a write that never needed the id.
ARB_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/arbiter.sh"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/w2f" main
printf 'foxtrot\n' > "$TEST_DIR/w2f/foxtrot.txt"
SHA_2F=$(commit_at "$TEST_DIR/w2f" "2f work")
printf 'golf\n' > "$TEST_DIR/w2f/golf.txt"
SHA_2G=$(commit_at "$TEST_DIR/w2f" "2g work")
SESS_FILE="$REPO/.herdr-swarm/telemetry-session"
mv "$SESS_FILE" "$TEST_DIR/telemetry-session.keep"
mkdir "$SESS_FILE"
rc_enq=$(bash -c 'source "$1"; arbiter_enqueue 2FM seat-a "$2"' _ "$ARB_LIB" "$SHA_2F" >/dev/null 2>&1; printf '%s' "$?")
rc_st=$(bash -c 'source "$1"; _arb_set_status 2FM "$2" integration_red "{\"gate\":{\"failed_suite\":\"tests/x.sh\"}}"' _ "$ARB_LIB" "$SHA_2F" >/dev/null 2>&1; printf '%s' "$?")
rc_vr=$(bash -c 'source "$1"; _arb_cfg; _arb_verdict_record 2FM seat-a "$2"' _ "$ARB_LIB" "$SHA_2F" >/dev/null 2>&1; printf '%s' "$?")
rmdir "$SESS_FILE"; mv "$TEST_DIR/telemetry-session.keep" "$SESS_FILE"
check "2f enqueue succeeds when the session id cannot be minted (rc=$rc_enq)" '[[ "$rc_enq" == 0 ]]'
check "2f a status rewrite succeeds when the session id cannot be minted (rc=$rc_st)" '[[ "$rc_st" == 0 ]]'
check "2f a verdict record succeeds when the session id cannot be minted (rc=$rc_vr)" '[[ "$rc_vr" == 0 ]]'
cks 2FM integration_red "2f the RED integration outcome is on record despite the failed mint"
check "2f no row anywhere carries an empty session_id" \
  '! jq -e -s "any(.[]; .session_id == \"\")" "$Q" "$SV" >/dev/null'
check "2f the rows written without a mint carry no session_id at all (absent, not some other value)" \
  'jq -e -s "[.[] | select((.ticket|tostring) == \"2FM\")] | (length > 0) and all(.[]; .session_id == null)" "$Q" "$SV" >/dev/null'

# ── 2g. SESSION-1: a caller-supplied session_id wins; a non-object row is refused
_arb_queue_write record '{"ts":1,"ticket":"2G1","seat":"seat-a","sha":"'"$SHA_2F"'","status":"queued","session_id":"swarm-custom"}' >/dev/null
check "2g record keeps a caller-supplied session_id" \
  '[[ $(jq -r -s "[.[] | select((.ticket|tostring) == \"2G1\")] | .[0].session_id" "$Q") == "swarm-custom" ]]'
_arb_queue_write enqueue '{"ts":2,"ticket":"2G2","seat":"seat-a","sha":"'"$SHA_2G"'","status":"queued","session_id":"swarm-custom"}' >/dev/null
check "2g enqueue keeps a caller-supplied session_id" \
  '[[ $(jq -r -s "[.[] | select((.ticket|tostring) == \"2G2\")] | .[0].session_id" "$Q") == "swarm-custom" ]]'
Q_BEFORE=$(wc -l < "$Q" | tr -d ' ')
_arb_queue_write record 'null' >/dev/null 2>&1 && rc_null=0 || rc_null=1
check "2g a non-object row is refused (rc=$rc_null) and the queue is left as it was" \
  '[[ "$rc_null" == 1 && $(wc -l < "$Q" | tr -d " ") == "$Q_BEFORE" ]]'

# ── 2h. seeded pair: without the session_id the join key is absent ─────────
# shellcheck disable=SC1091  # shared seeded-pair helper (SEEDED-1)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/seed.sh"
# Each half uses its own ticket and reads that ticket's LAST row, so the row
# the healthy half wrote cannot satisfy the seeded half.
sd2e_body='
  _arb_cfg
  _arb_verdict_record "$SD_T" seat-a "$SHA_A"
  jq -e -s --arg t "$SD_T" "[.[] | select((.ticket|tostring) == \$t)] | .[-1] | (.session_id // \"none\") != \"none\"" "$SV" >/dev/null
'
SD_T=2ES
if eval "$sd2e_body" >/dev/null 2>&1; then ok "2h healthy half: the verdict row carries the session id"
else bad "2h healthy half: no session id on a healthy verdict row"; fi
SD_T=2ET
if with_seeded_defect _arb_verdict_record 's/{session_id: \$sid}/{}/' "$sd2e_body"; then
  ok "2h seeded half: without the field the join key is absent (teeth proven)"
else
  bad "2h seeded half: the session id survived the seed, or the seed rotted"
fi
unset SD_T

# 2f to 2h leave the ledgers as the later sections expect them.
jq -c 'select(((.ticket | tostring) | test("^2(FM|G[12])$")) | not)' "$Q" > "$Q.tmp" && mv "$Q.tmp" "$Q"
jq -c 'select(((.ticket | tostring) | test("^2(FM|E[ST])$")) | not)' "$SV" > "$SV.tmp" && mv "$SV.tmp" "$SV"

# legacy rows without the fields keep parsing (HASH-1 backward compat)
printf '{"ts": 1, "ticket": "LEG-1", "sha": "deadbeef", "seat": "s-old", "suite": "green", "exit_code": 0}\n' >> "$SV"
check "legacy row without evidence fields reads clean via // empty" \
  '[[ -z $(jq -r -s --arg t LEG-1 "[.[] | select(.ticket == \$t)] | .[0].gate_log_sha256 // empty" "$SV") ]] && jq -e -s --arg t LEG-1 "any(.[]; .ticket == \$t and .suite == \"green\")" "$SV" >/dev/null'

# ── 3. conflict handling ───────────────────────────────────────────────────
printf 'ALPHA-CONFLICT\n' > "$TEST_DIR/wc/alpha.txt"
SHA_C=$(commit_at "$TEST_DIR/wc" "seat-c conflicting work")
arbiter_enqueue 203 seat-c "$SHA_C"
arbiter_drain 2>/dev/null
ck 203 conflict "conflicting branch recorded as conflict"
check "conflict files NO green verdict record (#203)" \
  '[[ $(jq -s --arg t 203 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | length" "$SV") == 0 ]]'
check "conflict record lists the file" \
  '[[ $(jq -r -s --arg t2 203 "[.[] | select((.ticket|tostring) == \$t2)] | .[-1].files[0]" "$Q") == "alpha.txt" ]]'
check "integration ref unmoved after conflict" \
  '[[ $(git -C "$REPO" rev-parse '"$IREF"') != "$SHA_C" ]]'
check "arbiter worktree clean after merge --abort" \
  '[[ -z "$(git -C "$REPO/.herdr-swarm/worktrees/integration-ptest" status --porcelain)" ]]'

# ── 4. integration_red leaves the ref unmoved ──────────────────────────────
printf 'RED\n' > "$TEST_DIR/wc/red.flag"
printf '#!/bin/sh\nif [ -f red.flag ]; then printf "\\342\\234\\226 FAILED: tests/test_fake.sh\\n" >&2; exit 1; fi\nexit 0\n' > "$TEST_DIR/wc/check.sh"
rm -f "$TEST_DIR/wc/alpha.txt"
SHA_R=$(commit_at "$TEST_DIR/wc" "breaks combined suite")
REF_BEFORE=$(git -C "$REPO" rev-parse "$IREF")
arbiter_enqueue 204 seat-c "$SHA_R"
RED_ERR=$(arbiter_drain 2>&1 >/dev/null)
ck 204 integration_red "RED combined tree recorded as integration_red"
# ARB-RED-MSG-1 (#168): the RED names the failing suite, in the message and the row.
check "RED message names the failing suite" \
  '[[ "$RED_ERR" == *"#204 integration gate RED in tests/test_fake.sh"* ]]'
check "integration_red row carries gate.failed_suite" \
  '[[ $(jq -r -s --arg t 204 "[.[] | select((.ticket|tostring) == \$t and .status == \"integration_red\")] | last | .gate.failed_suite" "$Q") == tests/test_fake.sh ]]'
check "RED integration files NO green verdict record (#204)" \
  '[[ $(jq -s --arg t 204 "[.[] | select((.ticket|tostring) == \$t and .suite == \"green\")] | length" "$SV") == 0 ]]'
check "integration ref NOT advanced on RED" \
  '[[ $(git -C "$REPO" rev-parse '"$IREF"') == "$REF_BEFORE" ]]'

# ── 4b. an ungateable gate is NOT a RED verdict (DOG-15) ───────────────────
# macOS ships no timeout(1), so `timeout N sh -c "$TEST_CMD"` exits 127 where
# coreutils is absent. That used to be recorded as integration_red —
# condemning a combined tree the gate had never actually measured, which is
# the one failure mode the gate exists to prevent. A gate that cannot run must
# leave the record queued, must not move the ref, and must still integrate
# normally once the binary is available.
git -C "$REPO" branch "swarm/ptest/seat-e" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/we" "swarm/ptest/seat-e"
printf 'echo\n' > "$TEST_DIR/we/echo.txt"
SHA_E=$(commit_at "$TEST_DIR/we" "seat-e work")
REF_PRE_UNGATED=$(git -C "$REPO" rev-parse "$IREF")
arbiter_enqueue 208 seat-e "$SHA_E"

export TIMEOUT_BIN="$TEST_DIR/no-such-timeout"   # resolver rejects it strictly
arbiter_drain 2>/dev/null
ck 208 queued "ungateable gate leaves the record queued (not integration_red)"
check "no integration_red recorded when the gate could not run" \
  '[[ $(jq -r -s --arg t 208 "[.[] | select((.ticket|tostring) == \$t and .status == \"integration_red\")] | length" "$Q") == 0 ]]'
check "missing timeout runner records an inconclusive gate without an exit code" \
  'jq -es "any(.[]; .ticket == \"208\" and .status == \"queued\" and .gate.result == \"undetermined\" and .gate.exit_code == null and .gate.log == null)" "$Q" >/dev/null'
check "integration ref unmoved when the gate could not run" \
  '[[ $(git -C "$REPO" rev-parse '"$IREF"') == "$REF_PRE_UNGATED" ]]'
unset TIMEOUT_BIN                                 # resolver re-probes PATH

# The same candidate can fail an assertion, hit a deadline, or never start
# its test executable. Only the assertion failure calls for worker repair.
TEST_CMD='test ! -f echo.txt' arbiter_drain 2>/dev/null
ck 208 integration_red "candidate assertion failure is integration_red"
check "assertion failure records exit 1" \
  'jq -es "any(.[]; .ticket == \"208\" and .status == \"integration_red\" and .gate.exit_code == 1)" "$Q" >/dev/null'
check "assertion failure leaves the integration ref unchanged" \
  '[[ $(git -C "$REPO" rev-parse "$IREF") == "$REF_PRE_UNGATED" ]]'

arbiter_enqueue 208 seat-e "$SHA_E"
TIMEOUT_ERR=$(SUITE_TIMEOUT_S=1 TEST_CMD='sleep 5' arbiter_drain 2>&1 >/dev/null)
ck 208 queued "timed-out gate stays queued for retry"
check "timed-out gate reports UNDETERMINED and records its exit code" \
  '[[ "$TIMEOUT_ERR" == *"UNDETERMINED"*"timed out"* ]] &&
   jq -es --arg sha "$SHA_E" "any(.[]; .ticket == \"208\" and .sha == \$sha and .status == \"queued\" and .gate.result == \"undetermined\" and .gate.exit_code == 124)" "$Q" >/dev/null'
check "timeout is visible in the Ops trace" \
  'jq -es "any(.[]; .event_type == \"arbiter.gate_unavailable\" and .ticket_num == \"208\" and .payload.exit_code == 124)" "$STATE_DIR"/traces/*.jsonl >/dev/null'
check "timeout leaves the integration ref unchanged" \
  '[[ $(git -C "$REPO" rev-parse "$IREF") == "$REF_PRE_UNGATED" ]]'

arbiter_enqueue 208 seat-e "$SHA_E"   # idempotent while the same candidate is queued
MISSING_ERR=$(TEST_CMD='./missing-test-executable' arbiter_drain 2>&1 >/dev/null)
ck 208 queued "missing test executable leaves the same candidate queued"
check "missing executable reports UNDETERMINED and records exit 127" \
  '[[ "$MISSING_ERR" == *"UNDETERMINED"*"not found"* ]] &&
   jq -es --arg sha "$SHA_E" "any(.[]; .ticket == \"208\" and .sha == \$sha and .status == \"queued\" and .gate.result == \"undetermined\" and .gate.exit_code == 127)" "$Q" >/dev/null'
check "missing executable leaves the integration ref unchanged" \
  '[[ $(git -C "$REPO" rev-parse "$IREF") == "$REF_PRE_UNGATED" ]]'
check "inconclusive attempts created no worker handback or green verdict" \
  '[[ $(jq -s "[.[] | select(.ticket == \"208\" and .status == \"integration_red\")] | length" "$Q") == 1 ]] &&
   jq -es "all(.[]; .ticket != \"208\" or .suite != \"green\")" "$SV" >/dev/null'

# A script invoked through sh can also be missing. dash returns 2 here, so
# check the runner diagnostic rather than treating every suite exit 2 as red.
# It is also the third UNDETERMINED result in a row for this record
# (GATE-TIMEOUT-1): the drain sets it aside as `escalated` instead of letting
# it head the queue forever.
MISSING_SCRIPT_ERR=$(TEST_CMD='sh ./missing-test-script' arbiter_drain 2>&1 >/dev/null)
check "third UNDETERMINED result in a row sets the record aside as escalated, with its evidence" \
  '[[ "$MISSING_SCRIPT_ERR" == *"ESCALATED to the human"* ]] &&
   jq -es "any(.[]; .ticket == \"208\" and .status == \"escalated\" and .undetermined_streak == 3 and .gate.result == \"undetermined\" and (.gate.exit_code == 127 or .gate.exit_code == 2))" "$Q" >/dev/null &&
   [[ $(git -C "$REPO" rev-parse "$IREF") == "$REF_PRE_UNGATED" ]]'

# The way back is a plain enqueue: it files a fresh queued record for the
# same (ticket, sha), and that record gates normally.
arbiter_enqueue 208 seat-e "$SHA_E"
arbiter_drain 2>/dev/null
ck 208 integrated "same candidate integrates when the test command is restored"
check "successful retry clears the queued gate failure" \
  'jq -es "any(.[]; .ticket == \"208\" and .status == \"integrated\" and .gate == null and .undetermined_streak == null)" "$Q" >/dev/null &&
   git -C "$REPO" merge-base --is-ancestor "$SHA_E" "$IREF"'
check "a retry preserves the earlier red gate log and files new green evidence" \
  'old_log=$(jq -rs "map(select(.ticket == \"208\" and .status == \"integration_red\")) | last | .gate.log" "$Q") &&
   new_log=$(jq -rs "map(select(.ticket == \"208\" and .suite == \"green\")) | last | .log" "$SV") &&
   [[ "$new_log" != "$old_log" && -f "$new_log" && -f "$old_log" ]]'

# ── 5. CAS: tip moved during the gate → retry ──────────────────────────────
# The gate command races the CAS: it advances the integration ref to a NEW
# commit (not I0), so the compare-and-swap must reject.
printf '#!/bin/sh\nc=$(git commit-tree HEAD^{tree} -p HEAD -m racer)\ngit update-ref refs/heads/swarm/ptest/integration "$c"; exit 0\n' > "$TEST_DIR/wc/check.sh"
rm -f "$TEST_DIR/wc/red.flag"
SHA_M=$(commit_at "$TEST_DIR/wc" "gate mutates ref")
arbiter_enqueue 205 seat-c "$SHA_M"
arbiter_drain 2>/dev/null
ck 205 retry "concurrent ref move during gate → CAS retry"

# repair the integration line: the racer's check.sh is still in the tree;
# land an exit-0 gate so later scenarios gate cleanly
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/wc/check.sh"
SHA_FIX=$(commit_at "$TEST_DIR/wc" "restore gate after racer")
arbiter_enqueue 207 seat-c "$SHA_FIX"
arbiter_drain 2>/dev/null
ck 207 integrated "post-racer repair integrated"

# ── 6. gated sha, not branch tip ───────────────────────────────────────────
git -C "$REPO" branch "swarm/ptest/seat-d" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wd" "swarm/ptest/seat-d"
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/wd/check.sh"
printf 'v1\n' > "$TEST_DIR/wd/feature.txt"
SHA_D1=$(commit_at "$TEST_DIR/wd" "gated state")
arbiter_enqueue 206 seat-d "$SHA_D1"
printf 'v2-sneaky\n' > "$TEST_DIR/wd/feature.txt"
commit_at "$TEST_DIR/wd" "post-verdict tip commit" >/dev/null
arbiter_drain 2>/dev/null
ck 206 integrated "gated sha integrated despite newer branch tip"
check "integration contains GATED content, not tip" \
  'git -C "$REPO" cat-file -p "${SHA_D1}:feature.txt" | grep -q "v1"'

# ── 7. promotion (local mode) — human-gated (DOG-12) ───────────────────────
# 7a. unconfirmed promote refuses with the human-action message and moves nothing
MAIN_BEFORE=$(git -C "$REPO" rev-parse main)
if arbiter_promote >/dev/null 2>"$TEST_DIR/promote-refusal.txt" < "$PTY_PATH"; then bad "unconfirmed promote refused"; else ok "unconfirmed promote refused"; fi
if grep -qi "human" "$TEST_DIR/promote-refusal.txt" \
   && grep -q -- "--confirm" "$TEST_DIR/promote-refusal.txt" \
   && grep -q "PROMOTE_CONFIRM=1" "$TEST_DIR/promote-refusal.txt"; then
  ok "refusal names the required human action"
else
  bad "refusal names the required human action"
fi
check "main unmoved after unconfirmed promote" \
  '[[ $(git -C "$REPO" rev-parse main) == "$MAIN_BEFORE" ]]'
check "refusal flips no records to promoted" \
  '[[ $(jq -s "[.[] | select(.status == \"promoted\")] | length" "$Q") == 0 ]]'

# 7b. dirty-root guard still applies WITH explicit confirmation
printf 'dirty\n' > "$REPO/stray.txt"
if arbiter_promote --confirm >/dev/null 2>&1 < "$PTY_PATH"; then bad "dirty root promote refused"; else ok "dirty root promote refused"; fi
rm "$REPO/stray.txt"

# 7c. confirmed promote (env form) behaves exactly as the pre-guardrail promote
( export PROMOTE_CONFIRM=1; arbiter_promote >/dev/null 2>&1 < "$PTY_PATH" )
check "confirmed promote ff-advances main to integration" \
  '[[ $(git -C "$REPO" rev-parse main) == $(git -C "$REPO" rev-parse '"$IREF"') ]]'
check "root tree clean after promote" \
  '[[ -z "$(git -C "$REPO" status --porcelain)" ]]'
check "integrated records marked promoted" \
  '[[ $(jq -s "[.[] | select(.status == \"promoted\")] | length" "$Q") -ge 2 ]]'

# ── 7d. promote pane-identity gate (GATE-1) — fail-closed ──────────────────
# The gate's own logic runs against a stubbed `herdr` with HERDR_PANE_ID set
# per-command; the wiring is proven by REDEFINING _arb_promote_pane_check
# after sourcing (spec §4) — there is deliberately no env bypass to toggle.
PANE_ERR="$TEST_DIR/pane-check.txt"
MAIN_7D=$(git -C "$REPO" rev-parse main)

herdr() { # stub: one recognized agent parked in pane wT:p9
  [[ "${1:-}" == "agent" && "${2:-}" == "list" ]] \
    && printf '{"result":{"agents":[{"name":"stub-agent","pane_id":"wT:p9"}]}}\n' \
    || return 1
}

# (a) pane occupied by a recognized agent: refuse, naming the pane, move nothing
if HERDR_PANE_ID="wT:p9" arbiter_promote --confirm >/dev/null 2>"$PANE_ERR"; then
  bad "agent-occupied pane: promote refused"
else
  ok "agent-occupied pane: promote refused"
fi
grep -q "occupied by a recognized agent" "$PANE_ERR" && grep -q "wT:p9" "$PANE_ERR" \
  && ok "agent-pane refusal names pane + reason" \
  || bad "agent-pane refusal names pane + reason"
check "agent-pane refusal moved no ref" \
  '[[ $(git -C "$REPO" rev-parse main) == "$MAIN_7D" ]]'

# (b) herdr query fails: refuse (ambiguous state is not safe state)
herdr() { return 1; }
if HERDR_PANE_ID="wT:p9" arbiter_promote --confirm >/dev/null 2>"$PANE_ERR"; then
  bad "unqueryable pane: promote refused"
else
  ok "unqueryable pane: promote refused"
fi
grep -q "could not query herdr agent state" "$PANE_ERR" \
  && ok "query-failure refusal explains itself" \
  || bad "query-failure refusal explains itself"

# (c) Herdr-managed pane with no agent attached: allow (ff no-op completes)
herdr() { # stub: agent exists, but in some other pane
  [[ "${1:-}" == "agent" && "${2:-}" == "list" ]] \
    && printf '{"result":{"agents":[{"name":"stub-agent","pane_id":"wT:p1"}]}}\n' \
    || return 1
}
if HERDR_PANE_ID="wT:p9" arbiter_promote --confirm >/dev/null 2>&1; then
  ok "agentless managed pane: promote allowed"
else
  bad "agentless managed pane: promote allowed"
fi

# (d) wiring: a refusing pane check gates BOTH the local and --pr paths
saved_check=$(declare -f _arb_promote_pane_check)
_arb_promote_pane_check() { return 1; }
arbiter_promote --confirm >/dev/null 2>&1 \
  && bad "wiring: local promote gated by pane check" \
  || ok "wiring: local promote gated by pane check"
arbiter_promote --pr --confirm >/dev/null 2>&1 \
  && bad "wiring: --pr promote gated by pane check" \
  || ok "wiring: --pr promote gated by pane check"
eval "$saved_check"

# (e) unstubbed check, no Herdr context, on a terminal: allow (as 7b/7c)
unset -f herdr
arbiter_promote --confirm >/dev/null 2>&1 < "$PTY_PATH" \
  && ok "no pane context: unstubbed check allows" \
  || bad "no pane context: unstubbed check allows"

# (f) no pane and no terminal: the headless-worker shape. Refuse.
if arbiter_promote --confirm </dev/null >/dev/null 2>"$TEST_DIR/notty.txt"; then
  bad "non-tty promote --confirm refused"
else
  ok "non-tty promote --confirm refused"
fi
grep -q "not a terminal" "$TEST_DIR/notty.txt" \
  && ok "non-tty refusal says to use a shell" \
  || bad "non-tty refusal text: $(cat "$TEST_DIR/notty.txt")"
if arbiter_grant_session --ttl 60 </dev/null >/dev/null 2>&1; then
  bad "non-tty grant-session refused"
else
  ok "non-tty grant-session refused"
fi

# ── 7f. session-scoped promote grant (GRANT-1) ─────────────────────────────
# The grant is the human's one-per-session opt-in: creation is pane-gated
# exactly like promote, a valid grant waives pane check + confirm for
# promote calls, expiry/revoke/malformed files behave as no grant at all.
GRANT="$REPO/.herdr-swarm/promote-grant.json"

# (a) grant creation from a non-agent context writes the structured file
rm -f "$GRANT"
arbiter_grant_session --ttl 600 >/dev/null 2>&1 < "$PTY_PATH" \
  && ok "grant-session succeeds from non-agent context" \
  || bad "grant-session refused from non-agent context"
jq -e --arg p "no-herdr-context" \
  '(.granted_at | type == "number") and (.expires_at | type == "number") and (.granted_from_pane == $p) and (.expires_at - .granted_at == 600)' \
  "$GRANT" >/dev/null 2>&1 \
  && ok "grant file carries granted_at/expires_at/TTL/pane origin" \
  || bad "grant file malformed: $(cat "$GRANT" 2>/dev/null)"

# (b) grant creation from an agent pane refuses, writes nothing
herdr() { # stub: agent parked in this pane
  [[ "${1:-}" == "agent" && "${2:-}" == "list" ]] \
    && printf '{"result":{"agents":[{"name":"stub-agent","pane_id":"wT:p9"}]}}\n' \
    || return 1
}
if HERDR_PANE_ID="wT:p9" arbiter_grant_session --ttl 600 >/dev/null 2>&1; then
  bad "grant-session refuses from agent pane"
else
  ok "grant-session refuses from agent pane"
fi
rm -f "$GRANT"
if HERDR_PANE_ID="wT:p9" arbiter_grant_session --ttl 600 >/dev/null 2>&1; then :; fi
[[ ! -f "$GRANT" ]] \
  && ok "refused grant writes no file" || bad "refused grant wrote a file"

# (c) valid grant: promote needs neither --confirm nor a clean pane
arbiter_grant_session --ttl 600 >/dev/null 2>&1 < "$PTY_PATH"
if HERDR_PANE_ID="wT:p9" arbiter_promote >/dev/null 2>&1; then
  ok "grant-gated promote succeeds from an agent pane, no flags"
else
  bad "grant-gated promote refused (grant not honored)"
fi
rm -f "$GRANT"

# (d) expiry: a past expires_at behaves as no grant
jq -cn --argjson now "$(date +%s)" '{granted_at: ($now - 7200), expires_at: ($now - 3600), granted_from_pane: "no-herdr-context"}' > "$GRANT"
if HERDR_PANE_ID="wT:p9" arbiter_promote >/dev/null 2>&1; then
  bad "expired grant still authorizes promote"
else
  ok "expired grant behaves as no grant"
fi
# malformed file likewise
printf 'not json at all\n' > "$GRANT"
if HERDR_PANE_ID="wT:p9" arbiter_promote >/dev/null 2>&1; then
  bad "malformed grant file still authorizes promote"
else
  ok "malformed grant file behaves as no grant"
fi
rm -f "$GRANT"

# (e) revoke: pane-gated itself, and a revoked session refuses promote again
arbiter_grant_session --ttl 600 >/dev/null 2>&1 < "$PTY_PATH"
if HERDR_PANE_ID="wT:p9" arbiter_revoke_session >/dev/null 2>&1; then
  bad "revoke-session refuses from agent pane"
else
  ok "revoke-session refuses from agent pane"
fi
[[ -f "$GRANT" ]] \
  && ok "agent-paned revoke left the grant in place" || bad "agent-paned revoke deleted the grant"
arbiter_revoke_session >/dev/null 2>&1 < "$PTY_PATH"
[[ ! -f "$GRANT" ]] \
  && ok "revoke-session removes the grant file" || bad "grant survived revoke"
if arbiter_promote >/dev/null 2>&1 < "$PTY_PATH"; then
  bad "post-revoke promote without confirm refuses"
else
  ok "post-revoke promote without confirm refuses"
fi
unset -f herdr

# ── 8. PR body generation (no network) ─────────────────────────────────────
arbiter_pr_body "$REPO/.herdr-swarm/pr-body.md"
check "PR body lists integrated tickets with Closes lines" \
  'grep -q "Closes #206" "$REPO/.herdr-swarm/pr-body.md"'

# ── 9. string ticket ids (repo vocabulary: frontmatter id like P3-4-spec) ──
# The queue must accept the ids maps/tickets actually uses — the pm branch
# reconciliation enqueues them verbatim.
git -C "$REPO" branch "swarm/ptest/seat-s" "$sha_base"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/ws" "swarm/ptest/seat-s"
printf 'sigma\n' > "$TEST_DIR/ws/sigma.txt"
SHA_S=$(commit_at "$TEST_DIR/ws" "seat-s work")
if arbiter_enqueue "P3-4-spec" seat-s "$SHA_S" 2>/dev/null; then ok "string ticket enqueues"; else bad "string ticket enqueues"; fi
arbiter_drain >/dev/null 2>&1
cks "P3-4-spec" integrated "string ticket drains to integrated"
check "string ticket merge commit references the string id" \
  'git -C "$REPO" log --format=%s -1 "$(git -C "$REPO" rev-parse '"$IREF"')" | grep -q "integrate #P3-4-spec"'
if arbiter_enqueue "P3-4-spec" seat-s "$SHA_S" 2>/dev/null; then ok "string re-enqueue tolerated"; else bad "string re-enqueue tolerated"; fi

# ── 10. auto-wire: enqueue triggers drain in the same call (PROVE-4) ───────
# A green enqueue must not sit queued until an operator runs drain. The
# trigger is exercised end-to-end: ff integration with no separate drain
# call, conflict hand-back, CLI parity, and lock serialization.
arbiter_drain 2>/dev/null   # section 9's tolerated re-enqueue left a queued record
MAIN_AUTO=$(git -C "$REPO" rev-parse main)
check "queued_count predicate: 0 on a drained queue" \
  '[[ $(arbiter_queued_count) == 0 ]]'

git -C "$REPO" branch "swarm/ptest/seat-f" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wf" "swarm/ptest/seat-f"
printf 'foxtrot-alpha\n' > "$TEST_DIR/wf/alpha.txt"
printf 'foxtrot\n' > "$TEST_DIR/wf/foxtrot.txt"
SHA_F=$(commit_at "$TEST_DIR/wf" "seat-f work")
check "queued_count predicate: 1 after an enqueue" \
  'arbiter_enqueue 209 seat-f "$SHA_F" >/dev/null 2>&1; [[ $(arbiter_queued_count) == 1 ]]'
arbiter_enqueue_and_drain 209 seat-f "$SHA_F" 2>/dev/null
ck 209 integrated "auto-wire: enqueue_and_drain integrates without a separate drain"
check "auto-wire advanced the integration ref past main" \
  'git -C "$REPO" merge-base --is-ancestor "$SHA_F" '"$IREF"' && [[ $(git -C "$REPO" rev-parse '"$IREF"') != "$MAIN_AUTO" ]]'
check "auto-wire leaves the queue drained" \
  '[[ $(arbiter_queued_count) == 0 ]]'
check "auto-wire never touches main" \
  '[[ $(git -C "$REPO" rev-parse main) == "$MAIN_AUTO" ]]'

# conflict during auto-drain: aborted + recorded + ref unmoved (ADR 0009
# invariant unchanged — the arbiter never resolves conflicts itself)
git -C "$REPO" branch "swarm/ptest/seat-g" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wg" "swarm/ptest/seat-g"
printf 'ALPHA-CONFLICT\n' > "$TEST_DIR/wg/alpha.txt"
SHA_G=$(commit_at "$TEST_DIR/wg" "seat-g conflicting work")
REF_PRE_G=$(git -C "$REPO" rev-parse "$IREF")
arbiter_enqueue_and_drain 210 seat-g "$SHA_G" 2>/dev/null
ck 210 conflict "auto-wire conflict aborts and records (no automatic resolution)"
check "auto-wire conflict leaves the integration ref unmoved" \
  '[[ $(git -C "$REPO" rev-parse '"$IREF"') == "$REF_PRE_G" ]]'
check "auto-wire conflict lists the conflicting file" \
  '[[ $(jq -r -s --arg t2 210 "[.[] | select((.ticket|tostring) == \$t2)] | .[-1].files[0]" "$Q") == "alpha.txt" ]]'
check "auto-wire conflict never touches main" \
  '[[ $(git -C "$REPO" rev-parse main) == "$MAIN_AUTO" ]]'

# CLI enqueue now preserves a human drain decision. seat-g's follow-up
# restores alpha.txt to its base content so the merge is clean.
printf 'alpha\n' > "$TEST_DIR/wg/alpha.txt"
printf 'golf\n' > "$TEST_DIR/wg/golf.txt"
SHA_G2=$(commit_at "$TEST_DIR/wg" "seat-g clean work")
bash "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/arbiter.sh" \
  enqueue 211 seat-g "$SHA_G2" >/dev/null 2>&1
ck 211 queued "CLI enqueue leaves the candidate queued"
bash "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/arbiter.sh" drain >/dev/null 2>&1
ck 211 integrated "explicit CLI drain integrates the candidate"
check "CLI drain never touches main" \
  '[[ $(git -C "$REPO" rev-parse main) == "$MAIN_AUTO" ]]'

# serialization: while another drain holds arbiter.lock, enqueue_and_drain
# defers (record stays queued, ref unmoved) and the record integrates once
# the lock frees — auto-wiring adds no new lock, it reuses the existing one.
git -C "$REPO" branch "swarm/ptest/seat-h" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wh" "swarm/ptest/seat-h"
printf 'hotel\n' > "$TEST_DIR/wh/hotel.txt"
SHA_H=$(commit_at "$TEST_DIR/wh" "seat-h work")
mkdir -p "$REPO/.herdr-swarm/arbiter.lock"
printf '%s\n' "$$" > "$REPO/.herdr-swarm/arbiter.lock/pid"   # live holder: this shell
REF_PRE_H=$(git -C "$REPO" rev-parse "$IREF")
ARBITER_TMP_SLEEP=0.02   # bounded loser wait: 50 tries × 0.02s ≈ 1s
arbiter_enqueue_and_drain 212 seat-h "$SHA_H" 2>/dev/null
ck 212 queued "drain defers while another drain holds the lock"
check "deferred auto-wire leaves the integration ref unmoved" \
  '[[ $(git -C "$REPO" rev-parse '"$IREF"') == "$REF_PRE_H" ]]'
rm -rf "$REPO/.herdr-swarm/arbiter.lock"
arbiter_drain 2>/dev/null
ck 212 integrated "deferred record integrates once the lock frees"

# ── 11. killed drain process does not block later drains (PROVE-7) ─────────
# PROVE-4's auto-drain originally ran `arbiter_drain` inside a forked
# subshell, where bash's $$ still reports the parent — so arbiter_lock
# recorded the supervisor's pid as holder, and a drain killed mid-gate left
# a lock that never went stale. The drain must run as its own process
# (lock pid == the drain job's pid), and a dead holder must be evictable.
ARB_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/arbiter.sh"
git -C "$REPO" branch "swarm/ptest/seat-k" main
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wk" "swarm/ptest/seat-k"
printf 'kilo\n' > "$TEST_DIR/wk/kilo.txt"
SHA_K=$(commit_at "$TEST_DIR/wk" "seat-k work")
arbiter_enqueue 213 seat-k "$SHA_K" >/dev/null 2>&1
# spawn a real drain process whose gate sleeps, so it holds arbiter.lock.
# VERDICT-4: the kill must end the drain's whole process GROUP. A bare
# `kill -9 $pid` leaves the gate child (the runner + sh running TEST_CMD)
# alive and reparented; on 2026-12-08 that orphan was still running when
# arbiter_enqueue_and_drain recovered the lock and the 213 assertion below
# failed once on Ubuntu (passed on the re-run) — the flake this closes.
# set -m makes the drain its own process-group leader; the gate records
# its pid so the kill is observable; the group's stderr redirect swallows
# bash's "Killed" job notice.
_drain_tree_kill() { # PID [GATE_PID_FILE] — SIGKILL the drain's whole tree (VERDICT-4)
  # Two groups: the drain's own (set -m made it a leader), and the gate
  # tree's — GNU timeout, the gate runner (lib/common.sh gate_exec), makes
  # itself a NEW process-group leader for the command it bounds, so the
  # gate is never inside the drain's group (probed 2026-12-09: drain pgid
  # 5907, gate pgid 5962). Killing only the drain pid — the old shape —
  # left the gate alive and reparented, racing the recovering drain.
  local gate_pid="" gate_pgid=""
  if [[ -n "${2:-}" && -s "$2" ]]; then
    gate_pid=$(cat "$2" 2>/dev/null || true)
    [[ -n "$gate_pid" ]] && gate_pgid=$(ps -o pgid= -p "$gate_pid" 2>/dev/null | tr -d '[:space:]')
  fi
  kill -9 -- "-$1" 2>/dev/null || true
  [[ -n "$gate_pgid" ]] && kill -9 -- "-$gate_pgid" 2>/dev/null || true
  return 0
}
GATE_PID_FILE="$TEST_DIR/drain-gate.pid"
set -m
TEST_CMD="echo \$\$ > '$GATE_PID_FILE'; sleep 5" bash "$ARB_LIB" drain >>"$TEST_DIR/drain-killed.log" 2>&1 &
KILLED_PID=$!
set +m
n=0
until [[ -f "$REPO/.herdr-swarm/arbiter.lock/pid" ]] || (( n >= 50 )); do sleep 0.1; n=$((n + 1)); done
check "separate-process drain records its OWN pid in the lock" \
  '[[ "$(cat "$REPO/.herdr-swarm/arbiter.lock/pid" 2>/dev/null)" == "$KILLED_PID" ]]'
# the gate child must EXIST before the kill, or the check below is vacuous
n=0
until [[ -s "$GATE_PID_FILE" ]] || (( n >= 50 )); do sleep 0.1; n=$((n + 1)); done
{ _drain_tree_kill "$KILLED_PID" "$GATE_PID_FILE"; wait "$KILLED_PID" 2>/dev/null || true; } 2>/dev/null
check "the killed drain's gate child died with it (both process groups, VERDICT-4)" \
  '! kill -0 "$(cat "$GATE_PID_FILE" 2>/dev/null)" 2>/dev/null'
check "killed drain leaves the lock behind (stale holder)" \
  '[[ -d "$REPO/.herdr-swarm/arbiter.lock" ]]'
arbiter_enqueue_and_drain 213 seat-k "$SHA_K" 2>/dev/null
ck 213 integrated "stale lock evicted — killed drain does not block later drains"
check "recovering drain acquires and releases the lock cleanly" \
  '[[ ! -d "$REPO/.herdr-swarm/arbiter.lock" ]]'

# ── 11b. seeded pair (VERDICT-4): the tree kill is the whole fix ───────────
# Same shape as the drain above: a parent shell with a live child it waits
# on (the trailing true keeps the parent from exec-ing into the child, so
# the pid file records the child, not the job). Killed through the same
# function. Seeded back to the OLD shape — a bare pid kill, no groups —
# the child survives, reparented: the orphaned gate child of the
# 2026-12-08 race. One sed, two substitutions: the drain-group kill
# becomes the pid kill, and the gate-group kill becomes a no-op.
pair_tree_kill_body='
set -m
bash -c "sh -c '\''echo \$\$ > '"$TEST_DIR"'/pair-gate.pid; sleep 5'\''; true" & KP=$!
set +m
sleep 0.4
_drain_tree_kill "$KP" "'$TEST_DIR'/pair-gate.pid"
wait "$KP" 2>/dev/null || true
sleep 0.2
! kill -0 "$(cat "'$TEST_DIR'"/pair-gate.pid 2>/dev/null)" 2>/dev/null
'
if eval "$pair_tree_kill_body" >/dev/null 2>&1; then
  ok "11b healthy: the tree kill ends the child with the parent"
else
  bad "11b healthy: the miniature kill-tree scenario failed"
fi
if with_seeded_defect _drain_tree_kill \
  's#kill -9 -- "-$1"#kill -9 "$1"#; s#kill -9 -- "-$gate_pgid"#true#' \
  "$pair_tree_kill_body"; then
  ok "11b seeded: the old bare pid kill leaves the child alive — it loses the race (teeth proven)"
else
  bad "11b seeded: the old-shape seed changed nothing or the child died anyway"
fi

# ── 10. fail-closed integration ref + canonical slug (ARB-SLUG-1) ──────────
# A slug that resolves to a missing integration ref (wrong source, typo, or
# the supervisor/launcher disagreement that created a phantom fork rooted at
# main) must REFUSE — never fall back to base and never create the ref.
PHANTOM_REF="refs/heads/swarm/phantom-slug/integration"
SHA_PH=$(git -C "$REPO" rev-parse main)
printf '{"ts": 1, "ticket": "PH-1", "seat": "seat-x", "sha": "%s", "status": "queued"}\n' "$SHA_PH" >> "$Q"
PH_ERR="$TEST_DIR/phantom-refusal.txt"
if PROJECT_SLUG=phantom-slug arbiter_drain >/dev/null 2>"$PH_ERR"; then
  bad "10a missing integration ref: drain refuses"
else
  ok "10a missing integration ref: drain refuses"
fi
grep -q "REFUSED" "$PH_ERR" && grep -q "init-ref" "$PH_ERR" \
  && ok "10b refusal names the ref and the explicit init remedy" \
  || bad "10b refusal text: $(head -2 "$PH_ERR")"
check "10c no phantom branch created by the refusal" \
  '! git -C "$REPO" show-ref --verify --quiet '"$PHANTOM_REF"''
ck PH-1 queued "10d queued record untouched by the refused drain"

# explicit one-time init creates it; re-init refuses
if PROJECT_SLUG=phantom-slug arbiter_init_ref >/dev/null 2>&1; then
  ok "10e init-ref creates the missing integration ref"
else
  bad "10e init-ref failed"
fi
check "10f init rooted the ref at the base branch" \
  '[[ "$(git -C "$REPO" rev-parse '"$PHANTOM_REF"')" == "$SHA_PH" ]]'
if PROJECT_SLUG=phantom-slug arbiter_init_ref >/dev/null 2>&1; then
  bad "10g re-init of an existing ref refuses"
else
  ok "10g re-init of an existing ref refuses"
fi

# with the ref initialized, the queued record drains cleanly
PROJECT_SLUG=phantom-slug arbiter_drain >/dev/null 2>&1
ck PH-1 integrated "10h drain proceeds once the ref exists explicitly"

# slug resolution precedence: explicit env > [swarm] name > basename
slug_of() { ( eval "$1 _arb_cfg" >/dev/null 2>&1; printf '%s' "${ARB_SLUG:-}" ); }
[[ "$(slug_of 'PROJECT_SLUG=env-slug; SWARM_CONFIG_NAME=cfg-name;')" == "env-slug" ]] \
  && ok "10i explicit PROJECT_SLUG wins" || bad "10i precedence: $(slug_of 'PROJECT_SLUG=env-slug; SWARM_CONFIG_NAME=cfg-name;')"
[[ "$(slug_of 'unset PROJECT_SLUG; SWARM_CONFIG_NAME=cfg-name;')" == "cfg-name" ]] \
  && ok "10j config [swarm] name is the canonical default" || bad "10j config name not honored"
[[ "$(slug_of 'unset PROJECT_SLUG; unset SWARM_CONFIG_NAME;')" == "repo" ]] \
  && ok "10k basename is the last-resort fallback" || bad "10k fallback: $(slug_of 'unset PROJECT_SLUG; unset SWARM_CONFIG_NAME;')"

# ── 12. a stuck arbiter worktree is never gated as the candidate ───────────
# A failed checkout used to leave the old tree in place, gated green.
git -C "$REPO" branch "swarm/ptest/seat-w" "$IREF"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/ww" "swarm/ptest/seat-w"
printf '#!/bin/sh\nexit 1\n' > "$TEST_DIR/ww/check.sh"
SHA_W=$(commit_at "$TEST_DIR/ww" "seat-w breaks the suite")
IREF_S0=$(git -C "$REPO" rev-parse "$IREF")
ARB_WT_LOCK="$(git -C "$REPO/.herdr-swarm/worktrees/integration-ptest" rev-parse --absolute-git-dir)/index.lock"
: > "$ARB_WT_LOCK"
arbiter_enqueue 216 seat-w "$SHA_W"
arbiter_drain 2>/dev/null
ck 216 queued "stuck arbiter worktree: record left queued, never gated"
check "stuck arbiter worktree: stall is visible in telemetry" 'grep -q "arbiter worktree unusable" "$REPO"/.herdr-swarm/traces/*.jsonl'
check "stuck arbiter worktree: integration ref unmoved" \
  '[[ "$(git -C "$REPO" rev-parse '"$IREF"')" == "$IREF_S0" ]]'
rm -f "$ARB_WT_LOCK"
arbiter_drain 2>/dev/null
ck 216 integration_red "worktree freed: the candidate's own suite is gated (RED)"

# A worktree dir without its .git link resolves to the ROOT repo.
ROOT_HEAD_S0=$(git -C "$REPO" rev-parse --abbrev-ref HEAD)
mv "$REPO/.herdr-swarm/worktrees/integration-ptest/.git" "$TEST_DIR/arb-wt-gitlink"
jq -s -c 'map(if .ticket == "216" then .status = "queued" else . end) | .[]' "$Q" > "$Q.tmp" && mv "$Q.tmp" "$Q"
arbiter_drain 2>/dev/null
ck 216 queued "unlinked arbiter worktree: record left queued"
check "unlinked arbiter worktree: root checkout stays on its branch" \
  '[[ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" == "$ROOT_HEAD_S0" ]]'
mv "$TEST_DIR/arb-wt-gitlink" "$REPO/.herdr-swarm/worktrees/integration-ptest/.git"
arbiter_drain 2>/dev/null
ck 216 integration_red "worktree relinked: drain resumes"

# ── 11: seeded-regression pair — CAS drops expected-old (SEEDED-1) ─────────
# The pair discipline (tests/helpers/seed.sh): the §5 race scenario must go
# RED when the compare-and-swap is seeded into a plain update-ref — the
# exact silent concurrency-loser ADR 0009 exists to reject. The healthy
# half replays the race (gate advances the ref mid-run → CAS rejects,
# record retry); the seeded half plants the defect in _arb_integrate and
# asserts the SAME retry assertion fails (the racer's tip is overwritten).
# shellcheck disable=SC1091  # shared seeded-pair helper (SEEDED-1)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/seed.sh"

printf '#!/bin/sh\nc=$(git commit-tree HEAD^{tree} -p HEAD -m racer-sd1)\ngit update-ref '"$IREF"' "$c"; exit 0\n' > "$TEST_DIR/wc/check.sh"
SHA_SD1=$(commit_at "$TEST_DIR/wc" "sd racer 1")
arbiter_enqueue sd1 seat-sd "$SHA_SD1"
arbiter_drain 2>/dev/null
ck sd1 retry "healthy half: concurrent ref move during gate → CAS retry"

SHA_SD2=$(commit_at "$TEST_DIR/wc" "sd racer 2")
arbiter_enqueue sd2 seat-sd "$SHA_SD2"
sd2_last() { jq -r -s --arg t sd2 '[.[] | select((.ticket|tostring) == $t)] | .[-1].status // "none"' "$Q" 2>/dev/null; }
if with_seeded_defect _arb_queue_write \
  's/update-ref "\$ARB_REF" "\$candidate" "\$i0"/update-ref "$ARB_REF" "$candidate"/' \
  'arbiter_drain >/dev/null 2>&1; [[ "$(sd2_last)" == "retry" ]]'; then
  ok "seeded half: retry assertion FAILS when expected-old is dropped (teeth proven)"
else
  bad "seeded half: assertion passed despite dropped expected-old — no teeth"
fi
# the seed's drain overwrote the racer's tip; nothing follows that reads it

# ── ARB-NUM: legacy numeric-ticket rows must transition (found 2026-11-06) ──
# Pre-ARB-STR enqueues wrote numeric ids via --argjson (auto-queue mode uses
# GitHub issue numbers). jq's == is type-strict, so the queue's raw
# `.ticket == $t` comparisons could never match those rows: status writes
# silently no-opped and every drain re-processed the record — one empty merge
# commit per pass. Seed the exact bytes --argjson wrote and prove all three
# transitions now match across the type gap.
num_seed() { # TICKET SHA — append a raw numeric queued record
  jq -cn --argjson ts "$(date +%s)" --argjson t "$1" --arg seat seat-num --arg sha "$2" \
    '{ts:$ts, ticket:$t, seat:$seat, sha:$sha, status:"queued"}' >> "$Q"
}
num_seed 77 "$SHA_A"
ck 77 queued "legacy numeric row seeded queued"
_arb_set_status 77 "$SHA_A" conflict >/dev/null 2>&1
ck 77 conflict "status write lands on a numeric row (pre-fix: silent no-op)"
num_seed 78 "$SHA_A"
# a re-verdict needs a sha not already integrated (ARB-DUP-1 refuses those)
SHA_N=$(git -C "$REPO" -c user.email=t@t -c user.name=t commit-tree "$sha_base^{tree}" -p "$sha_base" -m reverdict-78)
arbiter_enqueue 78 seat-num "$SHA_N" >/dev/null 2>&1
check "numeric row superseded by string re-verdict" \
  '[[ $(jq -s "[.[] | select((.ticket|tostring) == \"78\" and .status == \"superseded\")] | length" "$Q") == 1 ]]'
check "exactly one queued row remains for 78" \
  '[[ $(jq -s "[.[] | select((.ticket|tostring) == \"78\" and .status == \"queued\")] | length" "$Q") == 1 ]]'
num_seed 79 "$SHA_A"
arbiter_enqueue 79 seat-num "$SHA_A" >/dev/null 2>&1
check "string enqueue at the same (ticket, sha) is a duplicate, not an append" \
  '[[ $(jq -s "[.[] | select((.ticket|tostring) == \"79\")] | length" "$Q") == 1 ]]'

# ── ARB-DRAIN-1: a conflict must not block independent work behind it ──────
# earlier sections leave queued numeric rows at the head; retire them so this pass starts at 301
jq -r -s '.[] | select(.status == "queued") | "\(.ticket) \(.sha)"' "$Q" | while read -r qt qs; do _arb_set_status "$qt" "$qs" superseded >/dev/null 2>&1; done
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wx" main
printf 'ALPHA-HEADLINE\n' > "$TEST_DIR/wx/alpha.txt"
SHA_X=$(commit_at "$TEST_DIR/wx" "head-of-line conflicting work")
# based on the integration tip with a clean gate: earlier sections left a racer check.sh in the tree
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wy" "$IREF"
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/wy/check.sh"
printf 'independent\n' > "$TEST_DIR/wy/independent-drain1.txt"
SHA_Y=$(commit_at "$TEST_DIR/wy" "independent work behind the conflict")
arbiter_enqueue 301 seat-x "$SHA_X"
arbiter_enqueue 302 seat-y "$SHA_Y"
arbiter_drain 2>/dev/null
ck 301 conflict "head-of-line record is marked conflict"
ck 302 integrated "independent record behind it still integrates in the same pass"

# ── ARB-DUP-1: one sha, one ticket; integrated shas are not re-queued ──────
rows_for() { jq -s --arg t "$1" '[.[] | select((.ticket|tostring) == $t)] | length' "$Q"; }
check "already-integrated sha is refused at enqueue" \
  '! arbiter_enqueue 303 seat-y "$SHA_Y" 2>/dev/null'
check "refused integrated sha leaves no queue row" '[[ $(rows_for 303) == 0 ]]'
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wz" "$IREF"
printf 'dup\n' > "$TEST_DIR/wz/dup-drain1.txt"
SHA_Z=$(commit_at "$TEST_DIR/wz" "dup candidate")
arbiter_enqueue 304 seat-z "$SHA_Z"
check "sha queued under another ticket is refused" \
  '! arbiter_enqueue 305 seat-z "$SHA_Z" 2>/dev/null'
check "refused duplicate-sha ticket leaves no queue row" '[[ $(rows_for 305) == 0 ]]'
ck 304 queued "the original ticket stays queued"
check "same (ticket, sha) re-enqueue is still an idempotent no-op" \
  'arbiter_enqueue 304 seat-z "$SHA_Z" 2>/dev/null'

# (the earlier ARB-DUP-1 ticket 304 is still queued, so this pass gates two records)
# ── ARB-LOCK-1: progress line per gate; lock refusal names holder + stopped state ──
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wprog" "$IREF"
printf 'progress\n' > "$TEST_DIR/wprog/progress-lock1.txt"
SHA_P1=$(commit_at "$TEST_DIR/wprog" "progress candidate")
arbiter_enqueue 306 seat-p "$SHA_P1"
prog=$(arbiter_drain 2>&1 >/dev/null)
check "drain announces each gate before running it" \
  '[[ "$prog" == *"gating #306 (seat-p @ ${SHA_P1:0:7}) [2/2 queued"* ]]'
# bash 3.2 runs the inherited EXIT trap (rm -rf $TEST_DIR) in a killed `sleep &` child; exec sheds it
( trap - EXIT; exec sleep 300 ) & STOPPED_PID=$!
kill -STOP "$STOPPED_PID"
mkdir -p "$STATE_DIR/arbiter.lock"
printf '%s\n' "$STOPPED_PID" > "$STATE_DIR/arbiter.lock/pid"
refusal=$(ARBITER_TMP_SLEEP=0.01 arbiter_drain 2>&1 >/dev/null)
kill -CONT "$STOPPED_PID" 2>/dev/null; kill "$STOPPED_PID" 2>/dev/null; wait "$STOPPED_PID" 2>/dev/null || true
rm -rf "$STATE_DIR/arbiter.lock"
check "lock refusal names the holder pid" '[[ "$refusal" == *"holder pid $STOPPED_PID"* ]]'
check "lock refusal warns that a stopped holder is stopped" '[[ "$refusal" == *"STOPPED (Ctrl+Z)"* && "$refusal" == *"kill -CONT $STOPPED_PID"* ]]'
# ── 20. hermetic gate: the runner's swarm context never reaches the suite ──
HERM_STATE="$TEST_DIR/herm-state"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wherm" "swarm/ptest/integration"
printf 'herm\n' > "$TEST_DIR/wherm/herm.txt"
SHA_HERM=$(commit_at "$TEST_DIR/wherm" "seat-h work")
STATE_DIR="$HERM_STATE" arbiter_enqueue 230 seat-h "$SHA_HERM" >/dev/null 2>&1
HERDR_PANE_ID=wX:p1 STAMPEDE_CONFIG_FILE=/live/swarm.config.toml STATE_DIR="$HERM_STATE" \
  TEST_CMD='test -z "${REPO_DIR-}${STATE_DIR-}${PROJECT_SLUG-}${HERDR_PANE_ID-}${STAMPEDE_CONFIG_FILE-}"' \
  arbiter_drain 2>/dev/null
check "integration gate sees no REPO_DIR/STATE_DIR/slug/HERDR_*/config from its runner" \
  '[[ $(jq -r -s "map(select((.ticket|tostring) == \"230\")) | .[-1].status" "$HERM_STATE/integration.jsonl") == integrated ]]'

# ── 21. one conflict does not halt the pass: independent work behind it lands
DL_STATE="$TEST_DIR/dl-state"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wdl1" main
printf 'clash\n' > "$TEST_DIR/wdl1/alpha.txt"          # add/add vs integrated alpha.txt
SHA_DL1=$(commit_at "$TEST_DIR/wdl1" "conflicting work")
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wdl2" "swarm/ptest/integration"
printf 'independent\n' > "$TEST_DIR/wdl2/indep.txt"
SHA_DL2=$(commit_at "$TEST_DIR/wdl2" "independent work")
STATE_DIR="$DL_STATE" arbiter_enqueue 240 seat-x "$SHA_DL1" >/dev/null 2>&1
STATE_DIR="$DL_STATE" arbiter_enqueue 241 seat-y "$SHA_DL2" >/dev/null 2>&1
TEST_CMD="exit 0" STATE_DIR="$DL_STATE" arbiter_drain 2>/dev/null   # own gate: earlier sections leave a ref-racing check.sh in the tree
dl_status() { jq -r -s --arg t "$1" 'map(select((.ticket|tostring) == $t)) | .[-1].status' "$DL_STATE/integration.jsonl"; }
check "head-of-line conflict is recorded" '[[ $(dl_status 240) == conflict ]]'
check "independent record behind the conflict integrates in the same pass" '[[ $(dl_status 241) == integrated ]]'

# ── 22. the bound and the profile, through arbiter_drain (GATE-HERM-2) ─────
# With timeout(1) and gtimeout(1) hidden, lib/gate_timeout.py is the only
# bound left, so every gate in this section runs through the fallback.
# shellcheck disable=SC1091  # shared test helper
source "$(dirname "${BASH_SOURCE[0]}")/helpers/timeout-fixture.sh"
unset TIMEOUT_BIN GATE_TIMEOUT_KIND GATE_TIMEOUT_BIN GATE_TIMEOUT_PY   # nothing earlier may have pinned a binary
G22_REAL_PATH="$PATH"
G22_FIX="$TEST_DIR/nopath"
hide_timeout_binaries "$G22_FIX"
# The suite the gate runs: it records, in its own TMPDIR, that directory and
# what it was allowed to see.
cat > "$TEST_DIR/g22-check.sh" <<'G22CHK'
#!/bin/sh
printf '%s\n' "$TMPDIR" > "$TMPDIR/tmpdir"
printf '%s|%s|%s|%s|%s\n' "${PROFILE_VAR:-}" "${LIT:-}" "${REPO_DIR:-}" "${PROJECT_SLUG:-}" "${CI:-}" > "$TMPDIR/env"
exit 0
G22CHK
git -C "$REPO" worktree add -q --detach "$TEST_DIR/w22" "swarm/ptest/integration"
cp "$TEST_DIR/g22-check.sh" "$TEST_DIR/w22/check.sh"
SHA_22=$(commit_at "$TEST_DIR/w22" "seat-i work")
g22_status() { jq -r -s --arg t "$2" 'map(select((.ticket|tostring) == $t)) | .[-1].status // "none"' "$1/integration.jsonl" 2>/dev/null || printf 'err'; }
g22_ck() { # STATE_DIR TICKET WANT_STATUS LABEL
  got=$(g22_status "$1" "$2")
  if [[ "$got" == "$3" ]]; then ok "$4"; else bad "$4 (wanted $3, got $got)"; fi
}
g22_log() { ls -t "$1"/gate-logs/arbiter-"$2"-*.log 2>/dev/null | head -n 1; }
g22_ref() { git -C "$REPO" rev-parse "$IREF"; }

export PATH="$G22_FIX"
( ! command -v timeout && ! command -v gtimeout ) \
  && ok "22a the fixture hides timeout(1) and gtimeout(1)" || bad "22a the fixture does not hide the binaries"
( resolve_gate_timeout && [[ "$GATE_TIMEOUT_KIND" == python ]] ) \
  && ok "22a the arbiter's only bound here is lib/gate_timeout.py" || bad "22a the resolver did not pick the fallback"

# a. The suite starts, and the integration gate gets a TMPDIR of its own.
G22A="$TEST_DIR/g22a"
STATE_DIR="$G22A" arbiter_enqueue 250 seat-i "$SHA_22" >/dev/null 2>&1
STATE_DIR="$G22A" arbiter_drain 2>/dev/null
g22_ck "$G22A" 250 integrated "22a the suite starts through arbiter_drain with only lib/gate_timeout.py to bound it"
check "22a the integration gate runs with its own TMPDIR" \
  '[[ "$(cat "$G22A/gate-tmp/integration/tmpdir")" == "$G22A/gate-tmp/integration" ]]'
check "22a a missing default profile is one line at the end of the gate log" \
  '[[ "$(tail -n 1 "$(g22_log "$G22A" 250)")" == "gate: profile $REPO/.herdr-swarm/profile.env not found — no toolchain variables passed" ]]'

# b. Timeout through the fallback: undetermined, exit code 124, ref unmoved.
printf '#!/bin/sh\nsleep 5\n' > "$TEST_DIR/w22/check.sh"
SHA_22T=$(commit_at "$TEST_DIR/w22" "slow suite")
G22B="$TEST_DIR/g22b"
STATE_DIR="$G22B" arbiter_enqueue 251 seat-i "$SHA_22T" >/dev/null 2>&1
REF_22B=$(g22_ref)
T22=$(SUITE_TIMEOUT_S=1 STATE_DIR="$G22B" arbiter_drain 2>&1 >/dev/null)
g22_ck "$G22B" 251 queued "22b an over-deadline suite through the fallback leaves the record queued"
check "22b the fallback's expiry is UNDETERMINED, and records exit code 124" \
  '[[ "$T22" == *"UNDETERMINED"*"timed out"* ]] &&
   jq -es "any(.[]; .ticket == \"251\" and .status == \"queued\" and .gate.result == \"undetermined\" and .gate.exit_code == 124)" "$G22B/integration.jsonl" >/dev/null'
check "22b the ref is unmoved" '[[ "$(g22_ref)" == "$REF_22B" ]]'

# c. Nothing usable at the gate: the binaries are hidden and the fallback
#    runner is absent. PYTHON_BIN=/nonexistent cannot stage this: the arbiter
#    maintains its own locks through the same interpreter (_arb_reap_lock),
#    so a host without Python never loads the arbiter at all. A missing runner
#    has to be "cannot run": as an exit 2 it would be read as a failing suite.
cp "$TEST_DIR/g22-check.sh" "$TEST_DIR/w22/check.sh"
printf 'c\n' > "$TEST_DIR/w22/c.txt"
SHA_22C=$(commit_at "$TEST_DIR/w22" "seat-i work, again")
mkdir -p "$TEST_DIR/g22-empty-lib"
G22C="$TEST_DIR/g22c"
C22_ERR=$(
  export _COMMON_DIR="$TEST_DIR/g22-empty-lib"
  STATE_DIR="$G22C" arbiter_enqueue 252 seat-i "$SHA_22C" >/dev/null 2>&1
  STATE_DIR="$G22C" arbiter_drain 2>&1 >/dev/null
)
g22_ck "$G22C" 252 queued "22c nothing usable leaves the record queued"
check "22c the inconclusive gate carries no exit code and no log" \
  'jq -es "any(.[]; .ticket == \"252\" and .status == \"queued\" and .gate.result == \"undetermined\" and .gate.exit_code == null and .gate.log == null)" "$G22C/integration.jsonl" >/dev/null'
check "22c the ref is unmoved" '[[ "$(g22_ref)" == "$REF_22B" ]]'
check "22c no RED is recorded for a tree the gate never measured" \
  '[[ $(jq -s "[.[] | select(.ticket == \"252\" and .status == \"integration_red\")] | length" "$G22C/integration.jsonl") == 0 ]]'
check "22c the remedy names all three ways to bound a gate" \
  '[[ "$C22_ERR" == *"TIMEOUT_BIN="* && "$C22_ERR" == *coreutils* && "$C22_ERR" == *"lib/gate_timeout.py"* ]]'

# d. An explicit TIMEOUT_BIN stays strict though the fallback is available.
G22D="$TEST_DIR/g22d"
(
  export TIMEOUT_BIN=/nonexistent
  STATE_DIR="$G22D" arbiter_enqueue 253 seat-i "$SHA_22C" >/dev/null 2>&1
  STATE_DIR="$G22D" arbiter_drain 2>/dev/null
)
g22_ck "$G22D" 253 queued "22d TIMEOUT_BIN=/nonexistent leaves the record queued though Python is available"
check "22d the ref is unmoved" '[[ "$(g22_ref)" == "$REF_22B" ]]'

# e. A standalone drain reads the default profile: approved variables reach
#    the suite, denied ones do not, and REPO_DIR stays absent.
mkdir -p "$REPO/.herdr-swarm"
cat > "$REPO/.herdr-swarm/profile.env" <<'G22PRF'
PROFILE_VAR="from-profile"
TOOLCHAIN_VARS="PROFILE_VAR LIT=lit-value REPO_DIR=/leak PROJECT_SLUG=leak HERDR_X=1"
G22PRF
printf 'e\n' > "$TEST_DIR/w22/e.txt"
SHA_22E=$(commit_at "$TEST_DIR/w22" "seat-i work, once more")
G22E="$TEST_DIR/g22e"
STATE_DIR="$G22E" arbiter_enqueue 254 seat-i "$SHA_22E" >/dev/null 2>&1
STATE_DIR="$G22E" arbiter_drain 2>/dev/null
g22_ck "$G22E" 254 integrated "22e a standalone drain gates through the suite with the default profile"
check "22e the profile's approved variables reach the suite, denied ones do not, and REPO_DIR is absent" \
  '[[ "$(cat "$G22E/gate-tmp/integration/env")" == "from-profile|lit-value|||true" ]]'
check "22e the gate log names what the profile passed" \
  '[[ "$(tail -n 1 "$(g22_log "$G22E" 254)")" == "gate: profile $REPO/.herdr-swarm/profile.env passed: PROFILE_VAR LIT" ]]'
rm -f "$REPO/.herdr-swarm/profile.env"

export PATH="$G22_REAL_PATH"

# ── 23. GATE-TIMEOUT-1: the gate budget is a project setting ───────────────
# [gate] suite_timeout_s in swarm.config.toml, exported by lib/config.sh as
# CONFIG_GATE_SUITE_TIMEOUT_S and read by the supervisor. The supervisor's own
# SUITE_TIMEOUT_S still wins, 300 stays the default, and the knob is named
# apart from [headless] worker_timeout_s (a whole worker turn, not one test run).
ARB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GT_CFG_ERR="$TEST_DIR/gt-cfg.err"
gt_cfg() { # TOML → the export block lib/config.sh prints; its stderr in $GT_CFG_ERR
  ( unset CONFIG_GATE_SUITE_TIMEOUT_S; bash "$ARB_ROOT/lib/config.sh" dump gt "$1" ) 2>"$GT_CFG_ERR"
}
# Each block is captured to a file before it is asserted on: `cmd | grep -q`
# races under pipefail (SC2337) — grep exits at the match and can SIGPIPE
# the writer.
GT_BLOCK="$TEST_DIR/gt-export-block.txt"
gt_binds() { grep -qx "export CONFIG_GATE_SUITE_TIMEOUT_S=$1" "$GT_BLOCK"; }
gt_shows() { grep CONFIG_GATE_ "$GT_BLOCK" || printf 'nothing'; }   # what a failed assertion saw
printf '[swarm]\nname = "x"\n' > "$TEST_DIR/gt-nogate.toml"
printf '[swarm]\nname = "x"\n[gate]\nsuite_timeout_s = 900\n' > "$TEST_DIR/gt-gate.toml"
printf '[gate]\nsuite_timeout_s = 0\n' > "$TEST_DIR/gt-zero.toml"
printf '[gate]\nsuite_timeout_s = "900"\n' > "$TEST_DIR/gt-string.toml"
printf '[gate]\nsuite_timeout_s = 900\n[headless]\nworker_timeout_s = 600\n' > "$TEST_DIR/gt-apart.toml"

gt_cfg "$TEST_DIR/gt-nogate.toml" > "$GT_BLOCK" && gt_binds 300 \
  && ok "23a no [gate] table: the exported budget is the unchanged default, 300" \
  || bad "23a no [gate] table: wanted CONFIG_GATE_SUITE_TIMEOUT_S=300, got: $(gt_shows)"
gt_cfg "$TEST_DIR/gt-gate.toml" > "$GT_BLOCK" && gt_binds 900 \
  && ok "23b [gate] suite_timeout_s = 900 is exported by lib/config.sh" \
  || bad "23b [gate] suite_timeout_s = 900: got: $(gt_shows)"
if gt_cfg "$TEST_DIR/gt-zero.toml" >/dev/null; then bad "23c suite_timeout_s = 0 must fail closed at binding time"; else ok "23c suite_timeout_s = 0 fails closed at binding time"; fi
check "23d the refusal names the key" 'grep -q "gate.suite_timeout_s must be an integer" "$GT_CFG_ERR"'
if gt_cfg "$TEST_DIR/gt-string.toml" >/dev/null; then bad "23e a truthy string must fail closed"; else ok "23e suite_timeout_s = \"900\" (a string) fails closed"; fi
check "23f that refusal names the key too" 'grep -q "gate.suite_timeout_s must be an integer" "$GT_CFG_ERR"'
(
  export CONFIG_GATE_SUITE_TIMEOUT_S=120
  eval "$(bash "$ARB_ROOT/lib/config.sh" dump gt "$TEST_DIR/gt-gate.toml")"
  [[ "$CONFIG_GATE_SUITE_TIMEOUT_S" == 120 ]]
) && ok "23g a CONFIG_GATE_SUITE_TIMEOUT_S already in the environment survives the dump (HL-CFG-1 hierarchy)" \
  || bad "23g the dump clobbered a preset CONFIG_GATE_SUITE_TIMEOUT_S"
gt_cfg "$ARB_ROOT/swarm.config.toml" > "$GT_BLOCK" && gt_binds 300 \
  && ok "23h the shipped swarm.config.toml binds the unchanged default, 300" \
  || bad "23h shipped config: got: $(gt_shows)"
check "23i and names the knob explicitly, where an operator looks" \
  'grep -qE "^\[gate\]$" "$ARB_ROOT/swarm.config.toml" && grep -qE "^suite_timeout_s = 300$" "$ARB_ROOT/swarm.config.toml"'
gt_cfg "$TEST_DIR/gt-apart.toml" > "$GT_BLOCK" && grep -qx "export CONFIG_HEADLESS_WORKER_TIMEOUT_S=600" "$GT_BLOCK" \
  && gt_binds 900 \
  && ok "23j named apart from [headless] worker_timeout_s: the two budgets bind independently" \
  || bad "23j the gate budget and the worker-turn budget are not kept apart: $(gt_shows)"

# The supervisor is sourced the way tests/test_autopilot.sh and
# tests/test_partition.sh source it. `set -- status` comes first on purpose: a
# sourced script reads the CALLER's positional parameters, and inside this
# helper `${1:-watch}` would start the real poll loop.
GT_SUP="$TEST_DIR/gt-sup"
mkdir -p "$GT_SUP/.herdr-swarm"
git init -q -b main "$GT_SUP"
git -C "$GT_SUP" -c user.name=T -c user.email=t@e commit -q --allow-empty -m base
printf 'REPO=""\nREPO_LOCAL_ONLY=1\nTEST_CMD="git --version"\n' > "$GT_SUP/.herdr-swarm/profile.env"
gt_sup_bind() { # CONFIG ENV-ASSIGNMENTS → "SUITE_TIMEOUT_S<TAB>ARB_TIMEOUT_S" as the supervisor binds them
  (
    cp "$1" "$GT_SUP/swarm.config.toml"
    # nothing inherited: each case states its whole environment in "$2"
    unset SUITE_TIMEOUT_S CONFIG_GATE_SUITE_TIMEOUT_S STAMPEDE_CONFIG_FILE
    eval "$2"
    export REPO_DIR="$GT_SUP" STATE_DIR="$GT_SUP/.herdr-swarm"
    set -- status
    source "$ARB_ROOT/loop-bot-herd.sh" >/dev/null 2>&1
    _arb_cfg
    printf '%s\t%s\n' "${SUITE_TIMEOUT_S:-<unset>}" "${ARB_TIMEOUT_S:-<unset>}"
  )
}
gt_got=$(gt_sup_bind "$TEST_DIR/gt-gate.toml" ':')
if [[ "$gt_got" == $'900\t900' ]]; then
  ok "23k the supervisor reads [gate] suite_timeout_s: 900 is its SUITE_TIMEOUT_S and the arbiter's budget"
else bad "23k supervisor over a 900 config: wanted 900/900, got $(printf '%q' "$gt_got")"; fi
gt_got=$(gt_sup_bind "$TEST_DIR/gt-gate.toml" 'export SUITE_TIMEOUT_S=1200')
if [[ "$gt_got" == $'1200\t1200' ]]; then
  ok "23l SUITE_TIMEOUT_S in the supervisor's environment still wins over the config (1200 over 900)"
else bad "23l env override: wanted 1200/1200, got $(printf '%q' "$gt_got")"; fi
gt_got=$(gt_sup_bind "$TEST_DIR/gt-nogate.toml" ':')
if [[ "$gt_got" == $'300\t300' ]]; then
  ok "23m no [gate] table and nothing in the environment: the supervisor's budget is the unchanged 300"
else bad "23m defaults: wanted 300/300, got $(printf '%q' "$gt_got")"; fi

# A drain that never saw the supervisor's variable. `stampede arbiter drain`
# evals the config and then runs `bash lib/arbiter.sh drain`, so the arbiter
# reads the exported binding itself; SUITE_TIMEOUT_S still wins over it.
GT23="$TEST_DIR/gt23-state"
mkdir -p "$GT23"
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wgt23" "$IREF"
printf 'gt23-a\n' > "$TEST_DIR/wgt23/gt23-a.txt"
SHA_23A=$(commit_at "$TEST_DIR/wgt23" "gt23: first fast candidate")
printf 'gt23-b\n' > "$TEST_DIR/wgt23/gt23-b.txt"
SHA_23B=$(commit_at "$TEST_DIR/wgt23" "gt23: second fast candidate")
STATE_DIR="$GT23" arbiter_enqueue 255 seat-gt "$SHA_23A" >/dev/null
GT23_ERR=$( ( unset SUITE_TIMEOUT_S; export CONFIG_GATE_SUITE_TIMEOUT_S=7 STATE_DIR="$GT23"; bash "$ARB_LIB" drain ) 2>&1 >/dev/null)
check "23n a standalone drain announces the config-bound budget with no SUITE_TIMEOUT_S in sight" \
  '[[ "$GT23_ERR" == *"can take up to 7s"* ]]'
check "23o and integrates under it" \
  '[[ "$(jq -r -s "map(select((.ticket|tostring) == \"255\")) | .[-1].status" "$GT23/integration.jsonl")" == integrated ]]'
STATE_DIR="$GT23" arbiter_enqueue 256 seat-gt "$SHA_23B" >/dev/null
GT23_ERR=$( ( export SUITE_TIMEOUT_S=30 CONFIG_GATE_SUITE_TIMEOUT_S=7 STATE_DIR="$GT23"; bash "$ARB_LIB" drain ) 2>&1 >/dev/null)
check "23p SUITE_TIMEOUT_S wins over the binding in a standalone drain too" \
  '[[ "$GT23_ERR" == *"can take up to 30s"* ]]'

# The production path, composed: autopilot's drain is a separate process that
# gets the supervisor's resolved SUITE_TIMEOUT_S handed to it explicitly
# (PROVE-7). This is the path a wedged record actually takes.
printf '[swarm]\nname = "x"\n[gate]\nsuite_timeout_s = 7\n' > "$TEST_DIR/gt-spawn.toml"
cp "$TEST_DIR/gt-spawn.toml" "$GT_SUP/swarm.config.toml"
GT_SUP_SHA=$(git -C "$GT_SUP" rev-parse HEAD)
git -C "$GT_SUP" update-ref refs/heads/swarm/x/integration "$GT_SUP_SHA"
printf '{"ts":1,"ticket":"263","seat":"seat-x","sha":"%s","status":"queued"}\n' "$GT_SUP_SHA" > "$GT_SUP/.herdr-swarm/integration.jsonl"
(
  unset SUITE_TIMEOUT_S CONFIG_GATE_SUITE_TIMEOUT_S STAMPEDE_CONFIG_FILE
  export REPO_DIR="$GT_SUP" STATE_DIR="$GT_SUP/.herdr-swarm"
  set -- status
  source "$ARB_ROOT/loop-bot-herd.sh" >/dev/null 2>&1
  arbiter_auto_drain >/dev/null 2>&1
  wait   # the drain is a background child of this subshell
)
check "23q the drain autopilot spawns — a separate process — gates with the config-bound budget" \
  'grep -q "gating #263 .*can take up to 7s\$" "$GT_SUP/.herdr-swarm/gate-logs/arbiter-drain.log"'
check "23r and integrates the record under it" \
  'jq -es "any(.[]; (.ticket|tostring) == \"263\" and .status == \"integrated\")" "$GT_SUP/.herdr-swarm/integration.jsonl" >/dev/null'

# ── 24. GATE-TIMEOUT-1: UNDETERMINED at the ceiling → escalated, queue moves ─
# One record whose gate cannot decide used to head the queue forever: every
# pass gated it, got UNDETERMINED, and stopped there. Each result is now
# counted on the record; at ARBITER_MAX_UNDETERMINED (default 3) in a row the
# record is set aside as `escalated`, the human is told why and what to do,
# and the drain continues with the records behind it — in that same pass and
# in every later one, until someone enqueues the candidate again.
GT="$TEST_DIR/gt-state"
mkdir -p "$GT"
gt_last() { # TICKET [FIELD] → the ticket's last row's status, or one field of it ("none" when absent)
  if [[ -n "${2:-}" ]]; then
    jq -r -s --arg t "$1" --arg f "$2" 'map(select((.ticket|tostring) == $t)) | .[-1] | .[$f] // "none"' "$GT/integration.jsonl"
  else
    jq -r -s --arg t "$1" 'map(select((.ticket|tostring) == $t)) | .[-1].status // "none"' "$GT/integration.jsonl"
  fi
}
gt_gate_logs() { ls "$GT"/gate-logs/arbiter-"$1"-* 2>/dev/null | wc -l | tr -d ' '; }
gt_in_ref() { git -C "$REPO" merge-base --is-ancestor "$1" "$IREF"; }

git -C "$REPO" worktree add -q --detach "$TEST_DIR/wgts" "$IREF"
printf '#!/bin/sh\nsleep 3\n' > "$TEST_DIR/wgts/check.sh"
SHA_GT_SLOW=$(commit_at "$TEST_DIR/wgts" "gt: a suite that outruns a 1s budget")
git -C "$REPO" worktree add -q --detach "$TEST_DIR/wgtf" "$IREF"
printf 'independent\n' > "$TEST_DIR/wgtf/gt-independent.txt"
SHA_GT_FAST=$(commit_at "$TEST_DIR/wgtf" "gt: independent work queued behind the slow record")
STATE_DIR="$GT" arbiter_enqueue 260 seat-gt "$SHA_GT_SLOW" >/dev/null
sleep 1   # a later ts: 260 must sort ahead of 261
STATE_DIR="$GT" arbiter_enqueue 261 seat-gt "$SHA_GT_FAST" >/dev/null

GT_ERR1=$(SUITE_TIMEOUT_S=1 STATE_DIR="$GT" arbiter_drain 2>&1 >/dev/null)
if [[ "$(gt_last 260)" == queued && "$(gt_last 260 undetermined_streak)" == 1 ]]; then
  ok "24a first UNDETERMINED result: still queued, the streak counts 1"
else bad "24a first result: wanted queued / streak 1, got $(gt_last 260) / $(gt_last 260 undetermined_streak)"; fi
check "24b the log says how close the record is to the ceiling" \
  '[[ "$GT_ERR1" == *"UNDETERMINED"* && "$GT_ERR1" == *"undetermined 1 of 3 in a row"* ]]'
check "24c below the ceiling the pass still stops here (unchanged): 261 waits" \
  '[[ "$(gt_last 261)" == queued ]]'
GT_ERR2=$(SUITE_TIMEOUT_S=1 STATE_DIR="$GT" arbiter_drain 2>&1 >/dev/null)
check "24d second result in a row: streak 2, still queued" \
  '[[ "$(gt_last 260)" == queued && "$(gt_last 260 undetermined_streak)" == 2 && "$GT_ERR2" == *"undetermined 2 of 3 in a row"* ]]'
check "24e and the record behind it is still waiting" \
  '[[ "$(gt_last 261)" == queued ]]'

# The third pass runs on the config binding alone — the way a `stampede
# arbiter drain` arrives — so the budget the message quotes is the one the
# project configured, not a number remembered from somewhere else.
GT_ERR3=$( ( unset SUITE_TIMEOUT_S; export CONFIG_GATE_SUITE_TIMEOUT_S=1 STATE_DIR="$GT"; arbiter_drain ) 2>&1 >/dev/null)
check "24f third result in a row: the record is set aside as escalated" \
  '[[ "$(gt_last 260)" == escalated && "$(gt_last 260 undetermined_streak)" == 3 ]]'
check "24g the escalation keeps the result and the budget that produced it" \
  'jq -e ".exit_code == 124 and .reason == \"test suite timed out after 1s\"" <<<"$(gt_last 260 gate)" >/dev/null'
check "24h it says the budget is too small, names both ways to raise it, and prints the way back" \
  '[[ "$GT_ERR3" == *"ESCALATED to the human"* && "$GT_ERR3" == *"budget is too small"* &&
     "$GT_ERR3" == *"[gate] suite_timeout_s"* && "$GT_ERR3" == *"SUITE_TIMEOUT_S"* &&
     "$GT_ERR3" == *"bash lib/arbiter.sh enqueue 260 seat-gt $SHA_GT_SLOW"* ]]'
check "24i the drain moved on in the same pass: the record behind it integrated" \
  '[[ "$(gt_last 261)" == integrated ]] && gt_in_ref "$SHA_GT_FAST"'
check "24j and the set-aside candidate itself is not in the integration ref" \
  '! gt_in_ref "$SHA_GT_SLOW"'
check "24k the escalation is in the Ops trace, with its streak" \
  'jq -es "any(.[]; .event_type == \"arbiter.escalated\" and .ticket_num == \"260\" and .payload.undetermined_streak == 3)" "$GT"/traces/*.jsonl >/dev/null'
check "24l an undetermined gate files no green verdict" \
  '! jq -es "any(.[]; (.ticket|tostring) == \"260\" and .suite == \"green\")" "$GT/session-verdicts.jsonl" >/dev/null 2>&1'
check "24m a set-aside record no longer counts as work to drain" \
  '[[ "$(STATE_DIR="$GT" arbiter_queued_count)" == 0 ]]'
GT_LOGS=$(gt_gate_logs 260)
STATE_DIR="$GT" SUITE_TIMEOUT_S=1 arbiter_drain 2>/dev/null
check "24n later passes leave the set-aside record alone (no new gate run)" \
  '[[ "$(gt_last 260)" == escalated && "$(gt_gate_logs 260)" == "$GT_LOGS" ]]'

# In the supervisor the drain is a separate process whose stderr only reaches
# gate-logs/arbiter-drain.log — the file nobody watched while a record went
# UNDETERMINED on 14 passes running. The queue-watching pass carries the
# escalation to the Ops pane and the notification channel. There is nothing
# here for the worker to repair, so no worker is prompted.
GT_NOTIFY="$TEST_DIR/gt-notify.txt"
GT_WORKER="$TEST_DIR/gt-worker.txt"
GT_PASS_OUT="$TEST_DIR/gt-pass.out"
: > "$GT_NOTIFY"; : > "$GT_WORKER"
gt_sup_pass() { # → one arbiter_handback_feedback pass of the real supervisor, over the escalated queue
  (
    export REPO_DIR="$GT_SUP" STATE_DIR="$GT"
    set -- status
    source "$ARB_ROOT/loop-bot-herd.sh" >/dev/null 2>&1
    _sup_notify() { printf '%s\t%s\n' "$1" "$2" >> "$GT_NOTIFY"; }
    worker_feedback() { printf '%s\n' "$*" >> "$GT_WORKER"; }
    arbiter_handback_feedback
  )
}
gt_sup_pass > "$GT_PASS_OUT" 2>&1
check "24o the supervisor's pass tells the human: the record, the streak, the cause" \
  'grep -q "#260 @ ${SHA_GT_SLOW:0:7} integration gate undetermined 3x: test suite timed out after 1s" "$GT_PASS_OUT" && grep -q "HUMAN ACTION REQUIRED" "$GT_PASS_OUT"'
check "24p and the alert goes out on the notification channel, with the remedy" \
  '[[ $(wc -l < "$GT_NOTIFY" | tr -d " ") == 1 ]] && grep -q "integration gate undetermined" "$GT_NOTIFY" &&
   grep -q "#260 @ ${SHA_GT_SLOW:0:7}" "$GT_NOTIFY" && grep -q "suite_timeout_s" "$GT_NOTIFY" &&
   grep -q "bash lib/arbiter.sh enqueue 260 seat-gt $SHA_GT_SLOW" "$GT_NOTIFY"'
check "24q the worker is not prompted: nothing here is its repair" \
  '[[ ! -s "$GT_WORKER" ]]'
gt_sup_pass >> "$GT_PASS_OUT" 2>&1
check "24r a 30s poll must not re-raise the same escalation forever" \
  '[[ $(wc -l < "$GT_NOTIFY" | tr -d " ") == 1 && $(grep -c "HUMAN ACTION REQUIRED" "$GT_PASS_OUT") == 1 ]]'

# The way back, as the message prints it: a plain enqueue files a fresh
# record, and a drain whose budget the suite fits integrates it.
STATE_DIR="$GT" arbiter_enqueue 260 seat-gt "$SHA_GT_SLOW" >/dev/null
check "24s enqueueing the candidate again files a fresh queued record, streak unset" \
  '[[ "$(gt_last 260)" == queued && "$(gt_last 260 undetermined_streak)" == none ]]'
( unset SUITE_TIMEOUT_S; export CONFIG_GATE_SUITE_TIMEOUT_S=30 STATE_DIR="$GT"; bash "$ARB_LIB" drain ) >/dev/null 2>&1
check "24t with a budget the suite fits, the requeued candidate integrates" \
  '[[ "$(gt_last 260)" == integrated && "$(gt_last 260 undetermined_streak)" == none && "$(gt_last 260 gate)" == none ]] && gt_in_ref "$SHA_GT_SLOW"'

# ── 24B. the ceiling is a knob, and the message stays truthful ──────────────
GT_B="$TEST_DIR/gt-b-state"
mkdir -p "$GT_B"
gt_b_row() { jq -r -s --arg t "$1" --arg f "${2:-status}" 'map(select((.ticket|tostring) == $t)) | .[-1] | .[$f] // "none"' "$GT_B/integration.jsonl"; }
STATE_DIR="$GT_B" arbiter_enqueue 270 seat-gt "$SHA_GT_FAST" >/dev/null
GT_ERRB=$(ARBITER_MAX_UNDETERMINED=1 TEST_CMD='./missing-test-executable' STATE_DIR="$GT_B" arbiter_drain 2>&1 >/dev/null)
check "24u ARBITER_MAX_UNDETERMINED=1: the first result is already the ceiling" \
  '[[ "$(gt_b_row 270)" == escalated && "$(gt_b_row 270 undetermined_streak)" == 1 ]]'
check "24v a cause that is not a timeout is not blamed on the budget" \
  '[[ "$GT_ERRB" == *"ESCALATED to the human"* && "$GT_ERRB" == *"not a timeout"* && "$GT_ERRB" != *"budget is too small"* ]]'
GT_C="$TEST_DIR/gt-c-state"
mkdir -p "$GT_C"
STATE_DIR="$GT_C" arbiter_enqueue 271 seat-gt "$SHA_GT_FAST" >/dev/null
GT_ERRC=$(ARBITER_MAX_UNDETERMINED=0 TEST_CMD='./missing-test-executable' STATE_DIR="$GT_C" arbiter_drain 2>&1 >/dev/null)
check "24w a ceiling that is not a positive integer is reported, and the default 3 applies" \
  '[[ "$(jq -r -s "map(select((.ticket|tostring) == \"271\")) | .[-1] | .status + \"/\" + ((.undetermined_streak // 0) | tostring)" "$GT_C/integration.jsonl")" == queued/1 &&
     "$GT_ERRC" == *"ARBITER_MAX_UNDETERMINED=0 is not a positive integer"* && "$GT_ERRC" == *"using 3"* ]]'

# ── 24C. seeded pair: the teeth are the count and the ceiling ───────────────
# Every half builds its own empty queue: a record one half leaves queued would
# sit at the head of a shared queue, and the next half's drain would gate THAT
# instead of the record it asserts on. Each body also requires that its record
# was really gated, so "never processed" cannot pass for "teeth proven".
sd_escalated='
  sd_state=$(mktemp -d "$TEST_DIR/gt-sd-XXXX")
  STATE_DIR="$sd_state" arbiter_enqueue 282 seat-gt "$SHA_GT_FAST" >/dev/null
  TEST_CMD="./missing-test-executable" ARBITER_MAX_UNDETERMINED=1 STATE_DIR="$sd_state" arbiter_drain >/dev/null 2>&1
  jq -e -s --arg t 282 "([.[] | select((.ticket|tostring) == \$t)] | last)
    | (.undetermined_streak == 1) and (.status == \"escalated\")" "$sd_state/integration.jsonl" >/dev/null
'
if eval "$sd_escalated" >/dev/null 2>&1; then ok "24x healthy half: one result at a ceiling of 1 escalates"; else bad "24x healthy half: the record was not set aside"; fi
if with_seeded_defect _arb_queue_write 's/\.undetermined_streak >= \$max/.undetermined_streak < 0/' "$sd_escalated"; then
  ok "24y seeded half: with the ceiling check removed the record is never set aside (teeth proven)"
else
  bad "24y seeded half: the record was set aside despite the seeded ceiling — no teeth, or the seed rotted"
fi
sd_counted='
  sd_state=$(mktemp -d "$TEST_DIR/gt-sd-XXXX")
  STATE_DIR="$sd_state" arbiter_enqueue 283 seat-gt "$SHA_GT_FAST" >/dev/null
  TEST_CMD="./missing-test-executable" STATE_DIR="$sd_state" arbiter_drain >/dev/null 2>&1
  jq -e -s --arg t 283 "([.[] | select((.ticket|tostring) == \$t)] | last)
    | (.gate.result == \"undetermined\") and (.undetermined_streak == 1)" "$sd_state/integration.jsonl" >/dev/null
'
if eval "$sd_counted" >/dev/null 2>&1; then ok "24z healthy half: one result counts as a streak of 1"; else bad "24z healthy half: the streak did not count the result"; fi
if with_seeded_defect _arb_queue_write 's/((\.undetermined_streak \/\/ 0) + 1)/(.undetermined_streak \/\/ 0)/' "$sd_counted"; then
  ok "24za seeded half: with the increment removed the streak stays at 0 (teeth proven)"
else
  bad "24za seeded half: the streak counted despite the seeded increment — no teeth, or the seed rotted"
fi

# ── summary ────────────────────────────────────────────────────────────────
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
(( FAIL == 0 ))
