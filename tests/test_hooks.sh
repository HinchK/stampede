#!/usr/bin/env bash
# tests/test_hooks.sh — prior-art §8 items 4 + 5: the ARCH DONE Stop hook
# (lib/hooks/stop-anchor.sh), its claude-only/worktree-only wiring, and the
# pane readiness poll (herdr_pane_wait_ready). Scratch repo, stubbed herdr.
# shellcheck disable=SC2329  # herdr stubs are invoked indirectly by the libs
set -u

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d /tmp/test-hooks-XXXX); T=$(cd "$T" && pwd -P)
trap 'suite_guard_wrap rm -rf "$T"' EXIT
PASS=0 FAIL=0
ok()  { printf '  ✓ [%s] %s\n' "$1" "$2"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ [%s] %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }
HOOK="$REPO_ROOT/lib/hooks/stop-anchor.sh"

echo "── Stop hook (item 5)"
R="$T/root"; git init -q -b main "$R"
git -C "$R" config user.email t@t; git -C "$R" config user.name t
printf 'x\n' > "$R/f"; git -C "$R" add -A; git -C "$R" commit -qm base
WT="$R/.herdr-swarm/worktrees/arch_1"
git -C "$R" worktree add -q -b swarm/s/arch_1 "$WT" main
hook() { # JSON → rc (stderr to $T/err)
  printf '%s' "$1" | bash "$HOOK" 2>"$T/err"
}
in_json() { jq -cn --arg c "$WT" --arg tp "${1:-}" --arg m "${2:-}" '{cwd:$c, transcript_path:$tp, last_assistant_message:$m, stop_hook_active:false}'; }

hook "$(in_json)"; rc=$?
[[ $rc == 0 ]] && ok H1 "no new commits on the seat → turn may end" || bad H1 "rc=$rc"
printf 'y\n' > "$WT/f"; git -C "$WT" commit -qam work; SHA=$(git -C "$WT" rev-parse HEAD)
hook "$(in_json)"; rc=$?
[[ $rc == 2 ]] && ok H2 "unannounced commit → exit 2 blocks the turn end" || bad H2 "rc=$rc"
grep -q 'ARCH DONE' "$T/err" && ok H3 "block reason names the anchor" || bad H3 "stderr: $(cat "$T/err")"
cp "$T/err" "$T/transcript.jsonl"
hook "$(in_json "$T/transcript.jsonl")"; rc=$?
[[ $rc == 2 ]] && ok H4 "the hook's own reminder in the transcript does not satisfy it" || bad H4 "rc=$rc"
printf '{"type":"assistant","text":"ARCH DONE #T-1 %s"}\n' "$SHA" >> "$T/transcript.jsonl"
hook "$(in_json "$T/transcript.jsonl")"; rc=$?
[[ $rc == 0 ]] && ok H5 "anchor for HEAD in the transcript → pass" || bad H5 "rc=$rc"
hook "$(in_json "" "done. ARCH DONE #T-1 ${SHA:0:9}")"; rc=$?
[[ $rc == 0 ]] && ok H6 "anchor in last_assistant_message → pass" || bad H6 "rc=$rc"
hook "$(in_json "" "ARCH DONE #T-1 0000000")"; rc=$?
[[ $rc == 2 ]] && ok H7 "an anchor for another sha does not count" || bad H7 "rc=$rc"
hook "$(jq -c '.stop_hook_active = true' <<<"$(in_json)")"; rc=$?
[[ $rc == 0 ]] && ok H8 "stop_hook_active → never loops" || bad H8 "rc=$rc"
mkdir -p "$R/.herdr-swarm"; printf '{"ticket":"T-1","sha":"%s","suite":"green"}\n' "${SHA:0:7}" > "$R/.herdr-swarm/session-verdicts.jsonl"
hook "$(in_json)"; rc=$?
[[ $rc == 0 ]] && ok H9 "supervisor already holds a verdict for HEAD → pass" || bad H9 "rc=$rc"
# H11: dispatch_sync_worker fast-forwards a seat onto an arbiter merge on
# swarm/<slug>/integration — no verdict names that merge sha.
WT2="$R/.herdr-swarm/worktrees/arch_2"
git -C "$R" branch -q swarm/s/side main; git -C "$R" branch -q swarm/s/integration main
git -C "$R" worktree add -q "$T/integ" swarm/s/integration
printf 'z\n' > "$T/integ/g"; git -C "$T/integ" add -A; git -C "$T/integ" commit -qm side
git -C "$T/integ" merge -q --no-ff -m "arbiter merge" "$SHA" >/dev/null 2>&1
git -C "$R" worktree add -q -b swarm/s/arch_2 "$WT2" swarm/s/integration
hook "$(jq -cn --arg c "$WT2" '{cwd:$c, stop_hook_active:false}')"; rc=$?
[[ $rc == 0 ]] && ok H11 "seat synced to the integration tip (unverdicted merge) → pass" || bad H11 "rc=$rc $(cat "$T/err")"
hook '{"cwd":"/nonexistent"}'; rc=$?
[[ $rc == 0 ]] && ok H10 "probe failure never fails the turn" || bad H10 "rc=$rc"

echo "── wiring + pane readiness (items 4, 5)"
# shellcheck disable=SC1091
source "$REPO_ROOT/lib/common.sh"; set +e +o pipefail
# shellcheck disable=SC1091
source "$REPO_ROOT/lib/providers.sh"; set +e +o pipefail
jq -e '.hooks.Stop[0].hooks[0].command | test("stop-anchor.sh")' <<<"$(stop_hook_settings)" >/dev/null \
  && ok W1 "stop_hook_settings is valid --settings JSON" || bad W1 "$(stop_hook_settings)"
PI_OUT='{"result":{"process_info":{"shell_pid":10,"foreground_processes":[{"pid":10,"name":"-zsh"}]}}}'
herdr() {
  case "$1 $2" in
    "pane process-info") printf '%s\n' "$PI_OUT" ;;
    "agent start") printf '%s\n' "$*" >> "$T/argv" ;;
  esac
}
: > "$T/argv"
providers_start_agent arch-1-s claude w:p1 "" "$WT"
grep -q -- '-- --setting-sources project,local --settings {"hooks"' "$T/argv" \
  && ok W2 "isolated claude seat starts with lean profile + Stop hook" || bad W2 "$(cat "$T/argv")"
lean_json=$(claude_lean_profile_args | tail -n 1)
jq -e '.hooks.Stop[0].hooks[0].command | test("stop-anchor.sh")' <<<"$lean_json" >/dev/null \
  && ok W2b "lean profile settings still wire stop-anchor.sh as Stop hook" || bad W2b "$lean_json"
jq -e '.env.CLAUDE_CODE_SUBAGENT_MODEL == "haiku"' <<<"$lean_json" >/dev/null \
  && ok W2c "lean profile sets CLAUDE_CODE_SUBAGENT_MODEL=haiku" || bad W2c "$lean_json"
: > "$T/argv"
STAMPEDE_SEAT_PROFILE=full providers_start_agent arch-1-s claude w:p1 "" "$WT"
grep -q -- '-- --settings {"hooks"' "$T/argv" && ! grep -q -- '--setting-sources' "$T/argv" \
  && ok W2d "STAMPEDE_SEAT_PROFILE=full keeps Stop hook without --setting-sources" || bad W2d "$(cat "$T/argv")"
: > "$T/argv"
providers_start_agent pm-s claude w:p2 opus "$R"
grep -q -- '--settings' "$T/argv" && bad W3 "root pm seat got the worker hook" || ok W3 "root claude seat (pm) gets no Stop hook"
grep -q -- '-- --model opus$' "$T/argv" && ok W4 "model passthrough unchanged" || bad W4 "$(cat "$T/argv")"
: > "$T/argv"
providers_start_agent arch-1-s agy w:p1 "" "$WT"
grep -q -- '--settings' "$T/argv" && bad W5 "non-claude kind got a claude flag" || ok W5 "non-claude kinds untouched"

t0=$SECONDS; herdr_pane_wait_ready w:p1 5
(( SECONDS - t0 <= 1 )) && ok P1 "bare login shell → ready at once" || bad P1 "took $((SECONDS - t0))s"
PI_OUT='{"result":{"process_info":{"shell_pid":10,"foreground_processes":[{"pid":10,"name":"zsh"},{"pid":11,"name":"direnv"}]}}}'
t0=$SECONDS; herdr_pane_wait_ready w:p1 2; rc=$?
(( SECONDS - t0 >= 2 && rc == 0 )) && ok P2 "busy shell (rc-file child) → polls to the bound, then proceeds" || bad P2 "rc=$rc $((SECONDS - t0))s"
PI_OUT='{"id":"x","error":{"code":"server_not_running"}}'
t0=$SECONDS; herdr_pane_wait_ready w:p1 5
(( SECONDS - t0 <= 1 )) && ok P3 "unparseable answer → returns at once (agent start decides)" || bad P3 "took $((SECONDS - t0))s"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
(( FAIL == 0 ))
