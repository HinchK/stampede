#!/bin/bash
# tests/test_rotate.sh — lib/rotate.sh manual, fail-closed seat rotation (ROT-1)
#
# Hermetic: herdr is a function stub (argv logged, rc scripted, fixtures
# served) — no workspace, no panes, no network. The behavior contracts here
# encode the probe receipts in .herdr-swarm/research/ctx-*.md (agent_session
# semantics: verify the new session only after the brief prompt's turn) and
# the HEAD-anchored test in lib/hooks/stop-anchor.sh:17-24.

set -u
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; }

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=0

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRATCH=$(mktemp -d /tmp/stampede-rotate.XXXXXX)
trap 'suite_guard_wrap rm -rf "$SCRATCH"' EXIT

# shellcheck disable=SC1091
source "$REPO_ROOT/lib/pyenv.sh"
if ! resolve_python >/dev/null 2>&1; then
  printf 'test_rotate: SKIP — no tomllib-capable interpreter on PATH\n'
  exit 0
fi
# shellcheck disable=SC1091  # config.sh pulls common/providers + resolve_python
source "$REPO_ROOT/lib/config.sh"

# RED guard: a missing module fails every case below (command not found),
# which is the honest first failure — the suite exits non-zero either way.
if [[ ! -f "$REPO_ROOT/lib/rotate.sh" ]]; then
  bad "lib/rotate.sh exists (RED: module not built yet)"
else
  # shellcheck disable=SC1091  # rotate.sh sources its own function deps
  source "$REPO_ROOT/lib/rotate.sh"
fi

echo "==> lib/rotate.sh manual seat rotation (ROT-1)"

# ── scratch target ──────────────────────────────────────────────────────────
# build_target — fresh git repo with one clean isolated seat ("seat-x-dev",
# claude, worktree off main) and a full .herdr-swarm state layout. Binds the
# env the CLI assembles (REPO_DIR/STATE_DIR/PROJECT_SLUG + the config_dump_env
# emission the launcher evals).
build_target() {
  T="$SCRATCH/target"; T_STATE="$T/.herdr-swarm"
  rm -rf "$T"
  mkdir -p "$T"
  git -C "$T" init -q -b main
  git -C "$T" -c user.email=t@e -c user.name=t commit -q --allow-empty -m base
  T_BASE=$(git -C "$T" rev-parse HEAD)
  T_WT="$T/.herdr-swarm/worktrees/seat-x-dev"
  git -C "$T" worktree add -q "$T_WT" -b "swarm/dev/seat-x"
  mkdir -p "$T_STATE"
  printf '{"version":2,"workspace_id":"wT","workspace_created":false,"seats":[{"name":"seat-x-dev","kind":"claude","pane":"wT:p2","worktree_dir":"%s","branch":"swarm/dev/seat-x","isolated":true,"agentless":false},{"name":"looper-dev","kind":"claude","pane":"wT:p9","worktree_dir":"%s","branch":"main","isolated":false,"agentless":false}]}\n' \
    "$T_WT" "$T" > "$T_STATE/seats.json"
  printf '{"version":1,"leases":[]}\n' > "$T_STATE/leases.json"
  printf '{"seen":[],"paused":{},"repairs":{},"inflight":{},"approved":{},"finished":[]}\n' > "$T_STATE/attention.json"
  printf '{"reviews":{}}\n' > "$T_STATE/reviews.json"
  : > "$T_STATE/integration.jsonl"
  : > "$T_STATE/session-verdicts.jsonl"
  printf 'REPO=""\nREPO_LOCAL_ONLY=1\nTEST_CMD="make test"\nECOSYSTEM="make"\nDOCS_DIR="docs"\n' > "$T_STATE/profile.env"
  cat > "$T/swarm.config.toml" <<'EOF'
[swarm]
name = "dev"

[seats.looper]
name = "looper"
kinds = ["claude"]
brief = "briefs/looper.md"

[seats.arch_1]
name = "seat-x"
kinds = ["claude"]
model = "m1"
brief = "briefs/arch.md"
worktree = true
EOF
  export REPO_DIR="$T" STATE_DIR="$T_STATE" PROJECT_SLUG="dev" \
         SCRIPT_DIR="$REPO_ROOT" LIB_DIR="$REPO_ROOT/lib" PYTHON_BIN
  local cfg
  cfg=$(config_dump_env "dev" "$T/swarm.config.toml") || { echo "config_dump_env failed" >&2; exit 1; }
  eval "$cfg"
  reset_herd
}

# ── herdr stub ───────────────────────────────────────────────────────────────
H_LOG="$SCRATCH/herdr.log"
# herdr() — argv logged to H_LOG; agent get/read/prompt/start and the pane
# verbs scripted through scratch fixtures. Phase flips (the agent exiting at
# /exit, the fresh session id after start) persist in small state files
# because the stub shares the calling shell.
herdr() {
  printf '%s\n' "$*" >> "$H_LOG"
  local sid
  if [[ "${1:-}" == "agent" && "${2:-}" == "prompt" && "${3:-}" == "--help" ]]; then
    printf '%s\n' "${H_HELP_TEXT:---wait Wait for the first matching state observed after submission}"
    return 0
  fi
  if [[ "${1:-}" == "agent" && "${2:-}" == "get" ]]; then
    sid=$(cat "$SCRATCH/hsid" 2>/dev/null || printf 'ses-old-1')
    printf '{"id":"cli:agent:get","result":{"agent":{"agent":"%s","agent_session":{"value":"%s"},"agent_status":"%s","completion_seq":10,"cwd":"%s","name":"%s","pane_id":"wT:p2","interactive_ready":true}}}\n' \
      "${H_KIND:-claude}" "$sid" "${H_STATUS:-idle}" "${H_CWD:-$T_WT}" "${3:-seat-x}"
    return 0
  fi
  if [[ "${1:-}" == "agent" && "${2:-}" == "read" ]]; then
    [[ -n "${H_PANE_FILE:-}" && -f "${H_PANE_FILE:-}" ]] && cat "${H_PANE_FILE:-}"
    return 0
  fi
  if [[ "${1:-}" == "agent" && "${2:-}" == "prompt" ]]; then
    if [[ "${4:-}" == "/exit" && "${H_NO_EXIT:-}" != 1 ]]; then
      printf 'exited\n' > "$SCRATCH/hphase"
    fi
    printf '%s\n' "${H_PROMPT_OUT:-{\"id\":\"cli:agent:prompt\",\"result\":{}}}"
    return "${H_PROMPT_RC:-0}"
  fi
  if [[ "${1:-}" == "agent" && "${2:-}" == "start" ]]; then
    if [[ "${H_NO_NEW_SESSION:-}" != 1 ]]; then
      printf 'ses-new-1\n' > "$SCRATCH/hsid"
    fi
    printf 'running\n' > "$SCRATCH/hphase"
    # The restarted agent's reply lands in the pane's scrollback: append the
    # reply fixture (H_PANE_APPEND) to the pane file on start.
    if [[ -n "${H_PANE_APPEND:-}" && -f "${H_PANE_APPEND:-}" && -n "${H_PANE_FILE:-}" ]]; then
      cat "${H_PANE_APPEND:-}" >> "${H_PANE_FILE:-}" 2>/dev/null || true
    fi
    printf '%s\n' "${H_START_OUT:-{\"id\":\"cli:agent:start\",\"result\":{}}}"
    return "${H_START_RC:-0}"
  fi
  if [[ "${1:-}" == "pane" && "${2:-}" == "process-info" ]]; then
    if [[ "$(cat "$SCRATCH/hphase" 2>/dev/null || printf 'running')" == "exited" ]]; then
      printf '%s\n' '{"result":{"process_info":{"shell_pid":103,"foreground_processes":[{"pid":103,"name":"bash","cmdline":"bash"}]}}}'
    else
      printf '%s\n' '{"result":{"process_info":{"shell_pid":103,"foreground_processes":[{"pid":104,"name":"claude","cmdline":"claude"}]}}}'
    fi
    return 0
  fi
  if [[ "${1:-}" == "pane" && "${2:-}" == "list" ]]; then
    # NB: no ${H_PANES_JSON:-<json>} default — bash closes the expansion at
    # the first interior '}', silently corrupting the JSON.
    if [[ -n "${H_PANES_JSON:-}" ]]; then
      printf '%s\n' "$H_PANES_JSON"
    else
      printf '%s\n' '{"result":{"panes":[{"pane_id":"wT:p1","tab_id":"wT:t1"},{"pane_id":"wT:p2","tab_id":"wT:t1"}]}}'
    fi
    return 0
  fi
  if [[ "${1:-}" == "pane" && "${2:-}" == "split" ]]; then
    printf '%s\n' '{"result":{"pane":{"pane_id":"wT:p3"}}}'
    return 0
  fi
  return 0
}
reset_herd() {
  : > "$H_LOG"
  rm -f "$SCRATCH/hphase" "$SCRATCH/hsid"
  unset H_PANE_FILE H_PANE_APPEND H_STATUS H_PROMPT_RC H_START_RC H_KIND H_PANES_JSON H_CWD \
        H_NO_EXIT H_NO_NEW_SESSION 2>/dev/null || true
}

# [A1] the rotating fence predicate: absent state file → not rotating.
build_target
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 1 ]] && ok "A1 no rotations.json → not rotating (rc 1)" || bad "A1 rc=$rc"

# [A2] an empty seats map → not rotating.
printf '{"version":1,"seats":{}}\n' > "$T_STATE/rotations.json"
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 1 ]] && ok "A2 empty seats map → not rotating (rc 1)" || bad "A2 rc=$rc"

# [A3] a marked seat → rotating.
printf '{"version":1,"seats":{"seat-x-dev":{"state":"rotating"}}}\n' > "$T_STATE/rotations.json"
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 0 ]] && ok "A3 marked rotating → rc 0 (refuse dispatch)" || bad "A3 rc=$rc"

# [A4] an unreadable rotations.json → fail-closed: treated as rotating.
printf 'CORRUPT{\n' > "$T_STATE/rotations.json"
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 0 ]] && ok "A4 unreadable rotations.json → fail-closed as rotating" || bad "A4 rc=$rc"

# ── [B] refusal predicates: any hit (or unanswerable probe) refuses,
# names the predicate, and changes nothing. ──────────────────────────────────
nothing_changed() { # LABEL
  local label="$1" why=""
  [[ ! -e "$T_STATE/rotations.json" ]] || why="rotations.json exists"
  [[ ! -e "$T_STATE/rotations" ]] || why="rotations dir exists"
  if jq -e '.seats[]? | select(.name == "seat-x-dev") | has("rotations")' \
      "$T_STATE/seats.json" >/dev/null 2>&1; then why="ledger updated"; fi
  if grep -Eq '^(agent (prompt|start)|pane (close|split))' "$H_LOG"; then
    why="mutating herdr call: $(grep -E '^(agent (prompt|start)|pane (close|split))' "$H_LOG" | head -1)"
  fi
  if [[ -n "$why" ]]; then bad "$label — state changed: $why"; else ok "$label — nothing changed"; fi
}
refused_as() { # LABEL EXPECTED_RC PREDICATE OUT RC
  local label="$1" want_rc="$2" pred="$3" out="$4" rc="$5"
  [[ "$rc" == "$want_rc" ]] && ok "$label — rc $want_rc" || bad "$label — rc=$rc want=$want_rc"
  if grep -q "REFUSED — ${pred}" <<<"$out"; then
    ok "$label — predicate named: ${pred}"
  else
    bad "$label — predicate not named (${pred}): $(head -1 <<<"$out")"
  fi
}
run_rotate() { # SEAT... → sets R_OUT R_RC
  R_RC=0; R_OUT=$(rotate_seat "$@" 2>&1) || R_RC=$?
}

# [B1] a seat no config names refuses before touching anything.
build_target
run_rotate "seat-zz"
refused_as "B1 unknown seat" 2 "seat-not-configured" "$R_OUT" "$R_RC"
nothing_changed "B1"
[[ ! -s "$H_LOG" ]] && ok "B1 — no herdr calls at all" || bad "B1 — herdr called: $(head -1 "$H_LOG")"

# [B2] an anchor-pane seat (looper/pm) refuses and names STATE.md.
build_target
run_rotate "looper-dev"
refused_as "B2 anchor seat" 2 "anchor-seat" "$R_OUT" "$R_RC"
grep -q "STATE.md" <<<"$R_OUT" && ok "B2 — message names STATE.md (human-gated)" \
  || bad "B2 — STATE.md not named: $(head -1 <<<"$R_OUT")"
[[ ! -s "$H_LOG" ]] && ok "B2 — no herdr calls" || bad "B2 — herdr called: $(head -1 "$H_LOG")"

# [B3] a lease held by the seat refuses.
build_target
printf '{"version":1,"leases":[{"ticket":"T3","seat":"seat-x-dev","exclusive":true,"owns":["lib/x"]}]}\n' > "$T_STATE/leases.json"
run_rotate "seat-x-dev"
refused_as "B3 lease held" 2 "lease-held" "$R_OUT" "$R_RC"
nothing_changed "B3"

# [B4] a dirty worktree refuses.
build_target
printf 'stray\n' > "$T_WT/stray.txt"
run_rotate "seat-x-dev"
refused_as "B4 dirty worktree" 2 "dirty-worktree" "$R_OUT" "$R_RC"
nothing_changed "B4"

# [B5] a worktree HEAD the supervisor does not know refuses (stop-anchor test).
build_target
git -C "$T_WT" -c user.email=t@e -c user.name=t commit -q --allow-empty -m unannounced
run_rotate "seat-x-dev"
refused_as "B5 unannounced HEAD" 2 "unannounced-head" "$R_OUT" "$R_RC"
nothing_changed "B5"

# [B6] an unfinished gate job refuses (attention.seat_has_outstanding_work).
build_target
mkdir -p "$T_STATE/gates"
printf '{"seat":"seat-x-dev"}\n' > "$T_STATE/gates/seat-x.job"
run_rotate "seat-x-dev"
refused_as "B6 outstanding gate" 2 "outstanding-work" "$R_OUT" "$R_RC"
nothing_changed "B6"

# [B7] a queued integration row for the seat refuses.
build_target
printf '{"ticket":"T7","seat":"seat-x-dev","sha":"0123456","status":"queued"}\n' > "$T_STATE/integration.jsonl"
run_rotate "seat-x-dev"
refused_as "B7 queued integration" 2 "integration-queued" "$R_OUT" "$R_RC"
nothing_changed "B7"

# [B8] an open review naming the seat refuses.
build_target
printf '{"reviews":{"T8":{"seat":"seat-x-dev","sha":"0123456","round":1,"max_rounds":3,"state":"awaiting_review","reviewer":"reviewer-dev"}}}\n' > "$T_STATE/reviews.json"
run_rotate "seat-x-dev"
refused_as "B8 open review" 2 "review-open" "$R_OUT" "$R_RC"
nothing_changed "B8"

# [B9] an attention decision in flight refuses.
build_target
printf '{"seen":[],"paused":{},"repairs":{},"inflight":{"k1":"T9"},"approved":{},"finished":[]}\n' > "$T_STATE/attention.json"
run_rotate "seat-x-dev"
refused_as "B9 attention inflight" 2 "attention-inflight" "$R_OUT" "$R_RC"
nothing_changed "B9"
# The pre-flight must not run attention.py's inflight recovery (a write).
jq -e '.inflight | length == 1' "$T_STATE/attention.json" >/dev/null 2>&1 \
  && ok "B9 — inflight map untouched (no recovery side effect)" \
  || bad "B9 — attention.json mutated: $(cat "$T_STATE/attention.json")"

# [B10] an agent that is not idle/done refuses.
build_target
H_STATUS=working
run_rotate "seat-x-dev"
refused_as "B10 agent working" 2 "agent-status" "$R_OUT" "$R_RC"
nothing_changed "B10"

# [B11] an unharvested ARCH DONE anchor in the pane refuses.
build_target
printf 'chatter\nARCH DONE #T11 0123456789abcdef0123456789abcdef01234567\nchatter\n' > "$SCRATCH/pane-b11.txt"
H_PANE_FILE="$SCRATCH/pane-b11.txt"
run_rotate "seat-x-dev"
refused_as "B11 unharvested ARCH DONE" 2 "unharvested-completion" "$R_OUT" "$R_RC"
nothing_changed "B11"

# [B12] an unharvested REVIEW VERDICT anchor in the pane refuses.
build_target
printf 'REVIEW VERDICT #T12 0123456789abcdef0123456789abcdef01234567 PASS\n' > "$SCRATCH/pane-b12.txt"
H_PANE_FILE="$SCRATCH/pane-b12.txt"
run_rotate "seat-x-dev"
refused_as "B12 unharvested REVIEW VERDICT" 2 "unharvested-completion" "$R_OUT" "$R_RC"
nothing_changed "B12"

# ── [C] --dry-run: every check runs, the plan prints, nothing changes ───────
build_target
printf 'ARCH DONE #T1 %s\n' "$T_BASE" > "$SCRATCH/pane-c.txt"
printf '{"ts":1,"ticket":"T1","sha":"%s","seat":"seat-x-dev","suite":"green"}\n' "$T_BASE" > "$T_STATE/session-verdicts.jsonl"
H_PANE_FILE="$SCRATCH/pane-c.txt"
export ROTATE_EXIT_WAIT_S=5 ROTATE_READY_TIMEOUT_S=5 ROTATE_POLL_S=0.2
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" --dry-run 2>&1) || R_RC=$?
[[ "$R_RC" == 0 ]] && ok "C1 dry-run rc 0 on a clean seat" \
  || bad "C1 rc=$R_RC out=$(head -2 <<<"$R_OUT")"
for word in fence snapshot exit relaunch brief proof; do
  if grep -q "  ${word}:" <<<"$R_OUT"; then
    ok "C1 plan names '${word}'"
  else
    bad "C1 plan lacks '${word}': $(tail -3 <<<"$R_OUT")"
  fi
done
if grep -q "relaunch:.*claude.* m1 " <<<"$R_OUT"; then
  ok "C1 plan carries the configured kind and model"
else
  bad "C1 plan missing kind/model: $(grep relaunch <<<"$R_OUT")"
fi
nothing_changed "C1 dry-run"

# ── [D] a clean seat rotates end to end ─────────────────────────────────────
build_target
sha=$(git -C "$T_WT" rev-parse HEAD)
printf 'chatter\nARCH DONE #T1 %s\n' "$sha" > "$SCRATCH/pane-d.txt"
printf 'SEAT READY seat-x-dev %s\n' "$sha" > "$SCRATCH/pane-d-reply.txt"
printf '{"ts":1,"ticket":"T1","sha":"%s","seat":"seat-x-dev","suite":"green"}\n' "$sha" > "$T_STATE/session-verdicts.jsonl"
H_PANE_FILE="$SCRATCH/pane-d.txt"
H_PANE_APPEND="$SCRATCH/pane-d-reply.txt"
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
[[ "$R_RC" == 0 ]] && ok "D1 rotation rc 0" || bad "D1 rc=$R_RC: $(tail -3 <<<"$R_OUT")"

# fence released only on proof of reset
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 1 ]] && ok "D2 fence released after success" || bad "D2 fence still set (rc=$rc)"

# snapshot: pane tail + old session id, written before the exit
snap=$(ls "$T_STATE"/rotations/seat-x-dev-*.log 2>/dev/null | head -1 || true)
if [[ -n "$snap" ]] && grep -q "old_session_id: ses-old-1" "$snap" && grep -q "chatter" "$snap"; then
  ok "D3 snapshot carries old session id + pane tail"
else
  bad "D3 snapshot wrong: $(head -5 "${snap:-<missing>}" 2>/dev/null)"
fi

# the exit prompt, the shell wait, and the relaunch with model + Stop hook
grep -q '^agent prompt seat-x-dev /exit$' "$H_LOG" && ok "D4 /exit submitted once" \
  || bad "D4 no /exit prompt: $(grep '^agent prompt' "$H_LOG" | head -2)"
grep -q '^pane process-info --pane wT:p2$' "$H_LOG" && ok "D4 shell prompt waited on" \
  || bad "D4 no process-info poll"
# D5 pins the relaunch argv. SEATPROF-1's lean profile may insert
# "--setting-sources <list>" between --model and --settings (lib/providers.sh);
# the assertion accepts it as optional (MAIN-RED-1) — what must NOT drift is
# the model and the settings JSON, whose Stop-hook guard sits below.
if grep -Eq '^agent start seat-x-dev --kind claude --pane wT:p2 -- --model m1 (--setting-sources [^ ]+ )?--settings' "$H_LOG"; then
  ok "D5 relaunch keeps model and Stop-hook settings"
else
  bad "D5 relaunch argv wrong: $(grep '^agent start' "$H_LOG")"
fi
grep -Eq '^agent start .*--settings.*Stop' "$H_LOG" && ok "D5 settings carry the Stop hook" \
  || bad "D5 settings lack Stop: $(grep '^agent start' "$H_LOG" | head -1)"

# brief re-rendered from source, delivered, then the proof prompt
if [[ -f "$T/.herdr-swarm/briefs/arch.md" ]]; then
  ok "D6 brief re-rendered to .herdr-swarm/briefs/arch.md"
else
  bad "D6 brief not rendered"
fi
grep -q '^agent prompt seat-x-dev STANDING BRIEF' "$H_LOG" && ok "D7 brief delivered by nonce" \
  || bad "D7 no STANDING BRIEF prompt: $(grep -c '^agent prompt' "$H_LOG") prompts total"
grep -q '^agent prompt seat-x-dev ROTATION PROOF' "$H_LOG" && ok "D8 proof prompt sent" \
  || bad "D8 no ROTATION PROOF prompt"

# ledger: rotations counter + last_rotated + the pane the seat actually runs on
if jq -e --arg s seat-x-dev '.seats[]? | select(.name == $s)
    | (.rotations // 0) == 1 and (.last_rotated // 0) > 0' "$T_STATE/seats.json" >/dev/null 2>&1; then
  ok "D9 ledger records rotations=1 + last_rotated"
else
  bad "D9 ledger not updated: $(jq -c --arg s seat-x-dev '.seats[]? | select(.name==$s)' "$T_STATE/seats.json")"
fi
if jq -e --arg s seat-x-dev --arg p wT:p2 '.seats[]? | select(.name == $s) | .pane == $p' \
    "$T_STATE/seats.json" >/dev/null 2>&1; then
  ok "D9 ledger keeps the unchanged pane (wT:p2)"
else
  bad "D9 ledger pane drifted: $(jq -r --arg s seat-x-dev '.seats[]? | select(.name==$s) | .pane' "$T_STATE/seats.json")"
fi

# telemetry: one seat.rotate event with old and new session ids
trace=$(ls "$T_STATE"/traces/*.jsonl 2>/dev/null | head -1 || true)
if [[ -n "$trace" ]] && jq -e -s 'any(.[]; .event_type == "seat.rotate"
    and .payload.outcome == "ok"
    and .payload.old_session_id == "ses-old-1"
    and .payload.new_session_id == "ses-new-1")' "$trace" >/dev/null 2>&1; then
  ok "D10 seat.rotate telemetry (old→new session)"
else
  bad "D10 telemetry missing: $(tail -2 "${trace:-<none>}" 2>/dev/null)"
fi
grep -q "ses-new-1" <<<"$R_OUT" && ok "D11 summary names the new session" \
  || bad "D11 summary lacks new session: $(tail -2 <<<"$R_OUT")"

# ── [E] failure paths leave the fence set and exit non-zero ─────────────────
# [E1] /exit never lands: wait times out, the pane is recycled, rotation still completes
build_target
printf 'SEAT READY seat-x-dev %s\n' "$T_BASE" > "$SCRATCH/pane-e1.txt"
H_PANE_FILE="$SCRATCH/pane-e1.txt"
H_NO_EXIT=1
export ROTATE_EXIT_WAIT_S=1
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
if [[ "$R_RC" == 0 ]] && grep -q '^pane close wT:p2$' "$H_LOG" \
   && grep -q '^agent start seat-x-dev --kind claude --pane wT:p3 --' "$H_LOG"; then
  ok "E1 stuck /exit recycles the pane and relaunches on it"
else
  bad "E1 recycle path wrong (rc=$R_RC) out=[$(tail -4 <<<"$R_OUT" | tr '\n' '|')] herdr=[$(grep -E '^(pane |agent start)' "$H_LOG" | tail -8 | tr '\n' '|')]"
fi
# [BLOCK 2] the ledger must follow the seat onto the recycled pane
if jq -e --arg s seat-x-dev --arg p wT:p3 '.seats[]? | select(.name == $s) | .pane == $p' \
    "$T_STATE/seats.json" >/dev/null 2>&1; then
  ok "E1 ledger follows the recycled pane (wT:p3)"
else
  bad "E1 ledger pane stale: $(jq -r --arg s seat-x-dev '.seats[]? | select(.name==$s) | .pane' "$T_STATE/seats.json")"
fi
unset ROTATE_EXIT_WAIT_S

# [E2] the seat never anchors SEAT READY: fenced rotating, non-zero, log path
build_target
printf 'nothing useful here\n' > "$SCRATCH/pane-e2.txt"
H_PANE_FILE="$SCRATCH/pane-e2.txt"
export ROTATE_READY_TIMEOUT_S=1
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
if [[ "$R_RC" != 0 ]] && grep -q "stays fenced" <<<"$R_OUT"; then
  ok "E2 missing SEAT READY exits non-zero, names the fence"
else
  bad "E2 rc=$R_RC out=$(tail -2 <<<"$R_OUT")"
fi
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 0 ]] && ok "E2 rotating mark left set for the human" || bad "E2 fence dropped (rc=$rc)"
[[ -n "$(ls "$T_STATE"/rotations/seat-x-dev-*.log 2>/dev/null)" ]] \
  && ok "E2 rotation log kept for diagnosis" || bad "E2 no rotation log"
unset ROTATE_READY_TIMEOUT_S

# [E3] the session id does not change: no success without both proofs
build_target
sha=$(git -C "$T_WT" rev-parse HEAD)
printf 'SEAT READY seat-x-dev %s\n' "$sha" > "$SCRATCH/pane-e3.txt"
printf 'SEAT READY seat-x-dev %s\n' "$sha" > "$SCRATCH/pane-e3-reply.txt"
H_PANE_FILE="$SCRATCH/pane-e3.txt"
H_PANE_APPEND="$SCRATCH/pane-e3-reply.txt"
H_NO_NEW_SESSION=1
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
if [[ "$R_RC" != 0 ]] && grep -q "session id did not change" <<<"$R_OUT"; then
  ok "E3 unchanged session id refuses success"
else
  bad "E3 rc=$R_RC out=$(tail -2 <<<"$R_OUT")"
fi
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 0 ]] && ok "E3 rotating mark left set" || bad "E3 fence dropped (rc=$rc)"

# ── [F] the real CLI entrypoint — the suite fails if bin/stampede is never
# wired to lib/rotate.sh (convention dispatch: lib/cli/stampede-rotate.sh) ──
mkdir -p "$SCRATCH/bin"
cat > "$SCRATCH/bin/herdr" <<'EOF'
#!/bin/bash
# stub herdr executable for the CLI end-to-end case (ROT-1 [F])
printf '%s\n' "$*" >> "$ROT_STUB_LOG"
case "$1 $2" in
  "agent get")
    printf '%s\n' '{"result":{"agent":{"agent":"claude","agent_session":{"value":"ses-old-1"},"agent_status":"idle","name":"seat-x-dev","pane_id":"wT:p2"}}}'
    ;;
  "agent read")
    [[ -n "${ROT_STUB_PANE:-}" && -f "${ROT_STUB_PANE:-}" ]] && cat "${ROT_STUB_PANE:-}"
    ;;
  "agent prompt")
    [[ "${3:-}" == "--help" ]] && printf '%s\n' '--wait Wait'
    ;;
esac
exit 0
EOF
chmod +x "$SCRATCH/bin/herdr"

# [F1] clean seat: the CLI prints the plan and changes nothing
build_target
export ROT_STUB_LOG="$H_LOG"
printf 'SEAT READY seat-x-dev %s\n' "$T_BASE" > "$SCRATCH/pane-f.txt"
export ROT_STUB_PANE="$SCRATCH/pane-f.txt"
R_RC=0; R_OUT=$(cd "$T" && PATH="$SCRATCH/bin:$PATH" "$REPO_ROOT/bin/stampede" rotate "seat-x-dev" --dry-run 2>&1) || R_RC=$?
if [[ "$R_RC" == 0 ]] && grep -q "  proof:" <<<"$R_OUT" && grep -q "  relaunch:" <<<"$R_OUT"; then
  ok "F1 bin/stampede rotate --dry-run prints the plan (rc 0)"
else
  bad "F1 CLI rc=$R_RC: $(tail -3 <<<"$R_OUT")"
fi
nothing_changed "F1 CLI dry-run"
if grep -q '^agent prompt\|^agent start' "$H_LOG"; then
  bad "F1 CLI dry-run mutated: $(grep -E '^(agent (prompt|start))' "$H_LOG" | head -1)"
else
  ok "F1 CLI dry-run — read-only herdr traffic"
fi

# [F2] a refusal through the CLI: rc 2, predicate named, nothing changed
build_target
printf '{"version":1,"leases":[{"ticket":"TF2","seat":"seat-x-dev","exclusive":true,"owns":["lib/y"]}]}\n' > "$T_STATE/leases.json"
export ROT_STUB_LOG="$H_LOG" ROT_STUB_PANE="$SCRATCH/pane-f.txt"
R_RC=0; R_OUT=$(cd "$T" && PATH="$SCRATCH/bin:$PATH" "$REPO_ROOT/bin/stampede" rotate "seat-x-dev" --dry-run 2>&1) || R_RC=$?
if [[ "$R_RC" == 2 ]] && grep -q "REFUSED — lease-held" <<<"$R_OUT"; then
  ok "F2 CLI refusal: rc 2, predicate named"
else
  bad "F2 CLI rc=$R_RC: $(tail -2 <<<"$R_OUT")"
fi
nothing_changed "F2 CLI refusal"

# ── [G] the fence: a seat marked rotating is never dispatched into ──────────
# A ticket file keeps the partition guard from refusing for the wrong reason:
# the RED must come from the missing fence, nothing else.
mk_ticket() { # ID
  mkdir -p "$T/maps/tickets"
  printf -- '---\nid: %s\nstatus: ready\nowns: lib/rotate.sh\n---\n\n# %s\n' "$1" "$1" > "$T/maps/tickets/$1.md"
}

# [G1] attention.py: candidates exclude a rotating seat; dispatch refuses.
build_target
printf '{"version":1,"seats":{"seat-x-dev":{"state":"rotating"}}}\n' > "$T_STATE/rotations.json"
printf '# g1 brief\n' > "$SCRATCH/brief-g.md"
mk_ticket TG2
export ROT_STUB_LOG="$H_LOG" ROT_STUB_PANE="$SCRATCH/pane-f.txt"
export PATH="$SCRATCH/bin:$PATH"
cat > "$SCRATCH/g1_probe.py" <<'PYCODE'
import sys
sys.path.insert(0, sys.argv[1])
from pathlib import Path
from attention import Attention

att = Attention(Path(sys.argv[2]))
cand_names = [item.get("name") for item in att._candidates(False)]
if "seat-x-dev" in cand_names:
    print("FAIL candidates include rotating seat: %s" % cand_names)
    sys.exit(1)
if not att.seat_is_rotating("seat-x-dev"):
    print("FAIL seat_is_rotating is false for a marked seat")
    sys.exit(1)
if att.dispatch("seat-x-dev", sys.argv[3], "TG2"):
    print("FAIL dispatch returned True for a rotating seat")
    sys.exit(1)
print("OK")
PYCODE
G_PY_OUT=$("$PYTHON_BIN" "$SCRATCH/g1_probe.py" "$REPO_ROOT/lib" "$T" "$SCRATCH/brief-g.md" 2>&1) || true
if [[ "$G_PY_OUT" == "OK" ]]; then
  ok "G1 attention.py excludes + refuses a rotating seat"
else
  bad "G1 attention fence: $G_PY_OUT"
fi
if grep -q '^agent prompt seat-x-dev' "$H_LOG"; then
  bad "G1 attention dispatched into the rotating seat: $(grep '^agent prompt' "$H_LOG" | head -1)"
else
  ok "G1 no prompt reached the rotating seat"
fi

# [G2] the supervisor's own dispatch command refuses a rotating seat.
build_target
printf '{"version":1,"seats":{"seat-x-dev":{"state":"rotating"}}}\n' > "$T_STATE/rotations.json"
printf '# g2 brief\n' > "$SCRATCH/brief-g.md"
mk_ticket TG3
export ROT_STUB_LOG="$H_LOG"
R_RC=0; R_OUT=$(cd "$T" && REPO_DIR="$T" STATE_DIR="$T_STATE" PATH="$SCRATCH/bin:$PATH" \
  bash "$REPO_ROOT/loop-bot-herd.sh" dispatch seat-x-dev "$SCRATCH/brief-g.md" TG3 2>&1) || R_RC=$?
if [[ "$R_RC" != 0 ]] && grep -q "mid-rotation" <<<"$R_OUT"; then
  ok "G2 loop-bot-herd dispatch refuses a rotating seat"
else
  bad "G2 supervisor dispatch rc=$R_RC: $(tail -2 <<<"$R_OUT")"
fi
if grep -q '^agent prompt' "$H_LOG"; then
  bad "G2 supervisor dispatched into the rotating seat: $(grep '^agent prompt' "$H_LOG" | head -1)"
else
  ok "G2 no prompt reached the rotating seat"
fi

# [G3] headless spawn refuses a rotating worker before creating anything.
# A stubbed claude keeps the RED state from launching a real worker.
cat > "$SCRATCH/bin/claude" <<'EOF'
#!/bin/bash
printf 'claude %s\n' "$*" >> "$ROT_STUB_LOG"
exit 0
EOF
chmod +x "$SCRATCH/bin/claude"
build_target
printf '{"version":1,"seats":{"seat-x-dev":{"state":"rotating"}}}\n' > "$T_STATE/rotations.json"
printf '# g3 brief\n' > "$SCRATCH/brief-g.md"
R_RC=0; R_OUT=$(REPO_DIR="$T" STATE_DIR="$T_STATE" PATH="$SCRATCH/bin:$PATH" \
  bash "$REPO_ROOT/lib/headless.sh" spawn seat-x-dev "$SCRATCH/brief-g.md" "$T_WT" claude 2>&1) || R_RC=$?
if [[ "$R_RC" != 0 ]] && grep -q "mid-rotation" <<<"$R_OUT"; then
  ok "G3 headless_spawn refuses a rotating worker"
else
  bad "G3 headless rc=$R_RC: $(tail -2 <<<"$R_OUT")"
fi
if grep -q '^claude ' "$H_LOG"; then
  bad "G3 headless launched a worker for the rotating seat: $(grep '^claude ' "$H_LOG" | head -1)"
else
  ok "G3 no worker launched for the rotating seat"
fi
if [[ ! -d "$T_STATE/pids" && ! -d "$T_STATE/logs" ]]; then
  ok "G3 headless refused before creating pid/log dirs"
else
  bad "G3 headless created state before refusing"
fi

# ── [H] reviewer round 1 regressions (reviews/rot-1-9bfa264.md) ─────────────

# [H1] trailing whitespace on the SEAT READY line still yields the sha
build_target
sha=$(git -C "$T_WT" rev-parse HEAD)
printf 'chatter\n' > "$SCRATCH/pane-h1.txt"
printf 'SEAT READY seat-x-dev %s \n' "$sha" > "$SCRATCH/pane-h1-reply.txt"
H_PANE_FILE="$SCRATCH/pane-h1.txt"
H_PANE_APPEND="$SCRATCH/pane-h1-reply.txt"
export ROTATE_READY_TIMEOUT_S=2
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
unset ROTATE_READY_TIMEOUT_S
if [[ "$R_RC" == 0 ]]; then
  ok "H1 trailing space after the sha still proves ready"
else
  bad "H1 trailing space: rc=$R_RC $(tail -2 <<<"$R_OUT")"
fi

# [H2] CRLF pane output still yields the sha
build_target
sha=$(git -C "$T_WT" rev-parse HEAD)
printf 'chatter\n' > "$SCRATCH/pane-h2.txt"
printf 'SEAT READY seat-x-dev %s\r\n' "$sha" > "$SCRATCH/pane-h2-reply.txt"
H_PANE_FILE="$SCRATCH/pane-h2.txt"
H_PANE_APPEND="$SCRATCH/pane-h2-reply.txt"
export ROTATE_READY_TIMEOUT_S=2
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
unset ROTATE_READY_TIMEOUT_S
if [[ "$R_RC" == 0 ]]; then
  ok "H2 CRLF line ending still proves ready"
else
  bad "H2 CRLF: rc=$R_RC $(tail -2 <<<"$R_OUT")"
fi

# [H3] a failing git status is unanswerable, never clean
build_target
wt_git_dir=$(git -C "$T_WT" rev-parse --absolute-git-dir)
printf 'corrupt index garbage\n' > "$wt_git_dir/index"
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
if [[ "$R_RC" == 2 ]] && grep -q "REFUSED — dirty-worktree" <<<"$R_OUT" \
   && grep -q "unanswerable" <<<"$R_OUT"; then
  ok "H3 git status failure refuses (dirty-worktree, unanswerable)"
else
  bad "H3 corrupt index: rc=$R_RC $(tail -2 <<<"$R_OUT")"
fi
nothing_changed "H3"

# [H4] seat_is_rotating fails closed on non-object and unreadable state
build_target
cat > "$SCRATCH/h4_probe.py" <<'PYCODE'
import sys
sys.path.insert(0, sys.argv[1])
from pathlib import Path
from attention import Attention

att = Attention(Path(sys.argv[2]))
rot = att.state_dir / "rotations.json"

rot.write_text("[]")
if not att.seat_is_rotating("any-seat"):
    print("FAIL [] at the top level did not fail closed"); sys.exit(1)
rot.write_text('{"seats": null}')
if not att.seat_is_rotating("any-seat"):
    print("FAIL seats:null did not fail closed"); sys.exit(1)
rot.write_text('{"version":1,"seats":{"a":{"state":"rotating"}}}')
if att.seat_is_rotating("other-seat"):
    print("FAIL unmarked seat treated as rotating"); sys.exit(1)
rot.write_text("garbage{")
if not att.seat_is_rotating("any-seat"):
    print("FAIL unparseable JSON did not fail closed"); sys.exit(1)
rot.write_text("{}")
rot.chmod(0o000)
try:
    if not att.seat_is_rotating("any-seat"):
        print("FAIL unreadable file did not fail closed"); sys.exit(1)
finally:
    rot.chmod(0o644)
print("OK")
PYCODE
G_PY_OUT=$("$PYTHON_BIN" "$SCRATCH/h4_probe.py" "$REPO_ROOT/lib" "$T" 2>&1) || true
if [[ "$G_PY_OUT" == "OK" ]]; then
  ok "H4 seat_is_rotating fails closed (non-object, seats:null, unparseable, unreadable)"
else
  bad "H4 hardening: $G_PY_OUT"
fi

# [H5] a stale pre-rotation SEAT READY line never proves this rotation
build_target
sha=$(git -C "$T_WT" rev-parse HEAD)
printf 'old chatter\nSEAT READY seat-x-dev %s\n' "$sha" > "$SCRATCH/pane-h5.txt"
H_PANE_FILE="$SCRATCH/pane-h5.txt"
export ROTATE_READY_TIMEOUT_S=1
R_RC=0; R_OUT=$(rotate_seat "seat-x-dev" 2>&1) || R_RC=$?
if [[ "$R_RC" != 0 ]] && grep -q "no SEAT READY anchor" <<<"$R_OUT"; then
  ok "H5 stale scrollback line does not satisfy the proof"
else
  bad "H5 stale line: rc=$R_RC $(tail -2 <<<"$R_OUT")"
fi
rc=0; rotate_seat_is_rotating "$T_STATE" "seat-x-dev" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 0 ]] && ok "H5 fence left set (proof never established)" || bad "H5 fence dropped"
unset ROTATE_READY_TIMEOUT_S

unset ROT_STUB_LOG ROT_STUB_PANE
export PATH="${PATH#"$SCRATCH/bin":}"

unset -f herdr

# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
