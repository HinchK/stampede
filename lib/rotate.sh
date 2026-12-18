#!/usr/bin/env bash
# lib/rotate.sh — manual, fail-closed seat rotation (ROT-1)
#
# `stampede rotate <seat> [--dry-run]`: reset one idle, non-anchor seat's
# context by exiting its agent, relaunching it on the same pane (or a
# recycled one) with the same model/effort/settings and worktree cwd,
# re-rendering its standing brief from briefs/*.in.md + current config, and
# re-delivering it. Nothing rotates automatically (that is ROT-2).
#
# Design sources: maps/tickets/rot-1-manual-seat-rotation.md, the four
# context studies in .herdr-swarm/research/ctx-*.md, and the reviewer's
# fail-closed contract. Reset proof: `agent_session.value` from
# `herdr agent get <seat>` must differ from the pre-exit snapshot (checked
# after the brief prompt's first turn — agy/opencode report a stale value
# until then), plus an anchored `SEAT READY <seat> <head_sha>` reply whose
# sha matches the live worktree HEAD.
#
# Environment contract (the CLI in lib/cli/stampede-rotate.sh binds these):
#   REPO_DIR STATE_DIR PROJECT_SLUG  — target repo and .herdr-swarm state
#   SEAT_NAME_<key> SEAT_MODEL_<key> SEAT_EFFORT_<key> SEAT_BRIEF_<key>
#   SEAT_KIND_<key>                  — lib/config.sh emission (the caller evals)
#   PYTHON_BIN                       — lib/pyenv.sh resolution
# The fence state is .herdr-swarm/rotations.json
# ({"version":1,"seats":{"<seat>":{"state":"rotating",...}}}); dispatch
# paths (loop-bot-herd.sh cmd_dispatch, lib/headless.sh headless_spawn,
# lib/attention.py) refuse a seat marked there. A missing file means "no
# rotations"; an unreadable one means "every seat rotating" (fail-closed).

set -euo pipefail

_ROTATE_LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091  # dynamically resolved sibling libs
source "${_ROTATE_LIB_DIR}/common.sh"
# shellcheck disable=SC1091  # tomllib-capable interpreter (DOG-1)
source "${_ROTATE_LIB_DIR}/pyenv.sh"
resolve_python
# shellcheck disable=SC1091  # brief re-render + nonce delivery
source "${_ROTATE_LIB_DIR}/briefs.sh"
# shellcheck disable=SC1091  # split_pane for the recycle fallback
source "${_ROTATE_LIB_DIR}/layout_engine.sh"
# shellcheck disable=SC1091  # providers_start_agent (uniform relaunch)
source "${_ROTATE_LIB_DIR}/providers.sh"
# shellcheck disable=SC1091  # recycle_seat_pane (pane fallback)
source "${_ROTATE_LIB_DIR}/seating.sh"

# rotate_seat_is_rotating STATE_DIR SEAT — rc 0 when the seat must be
# treated as mid-rotation (marked rotating, or rotations.json unreadable:
# unknown state never dispatches), rc 1 when the seat is free.
rotate_seat_is_rotating() { # STATE_DIR SEAT
  local f="${1}/rotations.json" seat="$2" state=""
  [[ -f "$f" ]] || return 1
  state=$(jq -r --arg s "$seat" '.seats[$s].state // ""' "$f" 2>/dev/null) || return 0
  [[ "$state" == "rotating" ]] && return 0
  return 1
}

# ── pre-flight helpers ──────────────────────────────────────────────────────
# _rr PREDICATE DETAIL — the refusal line, then exit 2. Valid only inside
# _rotate_seat_impl, which rotate_seat always runs in a subshell: the exit
# ends the rotation (and only the rotation — never the caller's shell),
# independent of any caller's `$(...) || rc` errexit suppression.
_rr() { # PREDICATE DETAIL
  printf 'rotate: REFUSED — %s: %s\n' "$1" "$2" >&2
  exit 2
}

# _rotate_seat_key SEAT — the config key whose SEAT_NAME_<key> emission
# names this seat (config → environment → launcher; seat names are never
# hardcoded here).
_rotate_seat_key() { # SEAT
  local v
  while IFS= read -r v; do
    [[ "$v" == SEAT_NAME_* ]] || continue
    if [[ "${!v}" == "$1" ]]; then
      printf '%s\n' "${v#SEAT_NAME_}"
      return 0
    fi
  done < <(compgen -v 2>/dev/null || true)
  return 1
}

# _jq_probe FILE EXPR — rc 0 expr true, 1 expr false, 2 FILE unreadable
# (the $s binding carries the seat under rotation). Anything jq cannot
# answer is a refusal, never a silent pass.
_jq_probe() { # FILE EXPR
  local rc=0
  jq -e --arg s "$ROTATE_SEAT" "$2" "$1" >/dev/null 2>&1 || rc=$?
  if (( rc <= 1 )); then return "$rc"; fi
  return 2
}

# _jql_probe FILE EXPR — the JSONL twin (slurped) for .jsonl records.
_jqsl_probe() { # FILE EXPR
  local rc=0
  jq -e -s --arg s "$ROTATE_SEAT" "$2" "$1" >/dev/null 2>&1 || rc=$?
  if (( rc <= 1 )); then return "$rc"; fi
  return 2
}

# _rotate_outstanding_work SEAT — reuse attention.py's own predicate
# (ROT-1: "do not reimplement it"): rc 0 outstanding, 1 clean, 2 the probe
# itself failed. Attention.__new__ skips __init__ on purpose — its inflight
# recovery rewrites attention.json, and a pre-flight must change nothing.
_rotate_outstanding_work() { # SEAT
  "$PYTHON_BIN" - "$_ROTATE_LIB_DIR" "$STATE_DIR" "$1" <<'PYCODE'
import sys
sys.path.insert(0, sys.argv[1])
from pathlib import Path
try:
    from attention import Attention
    probe = Attention.__new__(Attention)
    probe.state_dir = Path(sys.argv[2])
    outstanding = probe.seat_has_outstanding_work(sys.argv[3])
except Exception:
    sys.exit(2)
sys.exit(0 if outstanding else 1)
PYCODE
}

# _rotate_anchor_harvested TICKET SHA — the supervisor's own (ticket, sha)
# dedupe key against session-verdicts.jsonl, drift rows excluded, with the
# same sha canonicalisation the harvest performs.
_rotate_anchor_harvested() { # TICKET SHA
  local t="$1" s="$2" canon=""
  canon=$(git -C "$REPO_DIR" rev-parse --verify --quiet "${s}^{commit}" 2>/dev/null) || true
  [[ -z "$canon" ]] || s="$canon"
  jq -e -s --arg t "$t" --arg s "$s" \
    'any(.[]; (.ticket|tostring) == $t and .sha == $s
        and (.suite != "stale" and .suite != "invalidated" and .suite != "unresolvable"))' \
    "$STATE_DIR/session-verdicts.jsonl" >/dev/null 2>&1
}

# _rotate_review_seen SEAT LINE — the supervisor's exact seen-file key for a
# harvested REVIEW VERDICT line (seat|line cksum in review-verdicts.seen).
_rotate_review_seen() { # SEAT LINE
  local f="${STATE_DIR}/review-verdicts.seen" key=""
  [[ -f "$f" ]] || return 1
  key=$(printf '%s|%s' "$1" "$2" | cksum | tr -d ' ')
  grep -qF "$key" "$f"
}

# _rotate_lock SEAT — the arbiter's own mkdir lock, one per seat: the holder
# writes its parent pid (PROVE-7: $$ would name a caller, not the holder);
# a dead holder's lock is evicted, so a crashed rotation never wedges the
# next one. A lock abandoned by a failed rotation is stale by definition.
_rotate_lock() { # SEAT
  local lk="${STATE_DIR}/rotations/$1.lock" tries=0 pid=""
  while ! mkdir "$lk" 2>/dev/null; do
    pid=""
    if [[ -f "$lk/pid" ]]; then
      pid=$(cat "$lk/pid" 2>/dev/null) || pid=""
    fi
    if [[ -n "$pid" ]] && ! kill -0 "$pid" 2>/dev/null; then
      rm -rf "$lk"
      continue
    fi
    tries=$(( tries + 1 ))
    if (( tries >= 50 )); then return 1; fi
    sleep 0.2
  done
  if ! sh -c 'printf "%s\n" "$PPID" > "$1"' lock-owner "$lk/pid"; then
    rm -rf "$lk"
    return 1
  fi
  ROTATE_LOCK_DIR="$lk"
}

_rotate_unlock() {
  if [[ -n "${ROTATE_LOCK_DIR:-}" ]]; then
    rm -rf "$ROTATE_LOCK_DIR"
    ROTATE_LOCK_DIR=""
  fi
}

# _rotate_mark/_rotate_release SEAT — the dispatch fence, written atomically
# (tmp + mv). A mark that cannot be written refuses the rotation outright:
# unknown fence state never dispatches, and never rotates either.
_rotate_mark() { # SEAT
  local f="${STATE_DIR}/rotations.json" now tmp=""
  now=$(date +%s)
  tmp=$(mktemp "${f}.tmp.XXXXXX") || return 1
  { [[ -f "$f" ]] && cat "$f" 2>/dev/null || true; } \
    | jq -s --arg s "$1" --argjson ts "$now" \
        '(.[0] // {}) | .version = 1
         | .seats = ((.seats // {}) + {($s): {state: "rotating", since: $ts}})' \
        > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$f"
}

_rotate_release() { # SEAT
  local f="${STATE_DIR}/rotations.json" tmp=""
  [[ -f "$f" ]] || return 0
  tmp=$(mktemp "${f}.tmp.XXXXXX") || return 1
  jq --arg s "$1" 'del(.seats[$s])' "$f" > "$tmp" 2>/dev/null \
    || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$f"
}

# _rotate_wait_shell PANE TIMEOUT_S — the readiness jq herdr_pane_wait_ready
# uses (lib/common.sh:417-419), but with a definite outcome: rc 0 only when
# the pane was observed idling at a bare interactive shell.
_rotate_wait_shell() { # PANE TIMEOUT_S
  local pane="$1" out=""
  local deadline=$(( SECONDS + ${2:-30} ))
  while (( SECONDS < deadline )); do
    out=$(herdr pane process-info --pane "$pane" 2>/dev/null) || return 1
    if jq -e '.result.process_info as $p | $p.shell_pid > 0
        and all($p.foreground_processes[]? | select(.pid != 0);
          .pid == $p.shell_pid
          and ((.name | ltrimstr("-")) | IN("sh","bash","zsh","fish","dash","ksh","tcsh","csh")))' \
        >/dev/null 2>&1 <<<"$out"; then
      return 0
    fi
    sleep "${ROTATE_POLL_S:-2}"
  done
  return 1
}

# _rotate_tab_anchor PANE — the seat's tab floor pane (lowest pane id in the
# seat's tab), the recycle fallback's split anchor. Unresolvable → rc 1:
# never recycle against a guessed anchor.
_rotate_tab_anchor() { # PANE
  local out tab=""
  out=$(herdr pane list 2>/dev/null) || return 1
  tab=$(jq -r --arg p "$1" '.result.panes[]? | select(.pane_id == $p) | .tab_id // empty' <<<"$out" 2>/dev/null) || true
  [[ -n "$tab" ]] || return 1
  jq -r --arg t "$tab" \
    '[.result.panes[]? | select(.tab_id == $t)]
     | sort_by(.pane_id | sub(".*:"; "") | ltrimstr("p") | tonumber) | .[0].pane_id' <<<"$out" 2>/dev/null
}

# _rotate_recycle SEAT PANE CWD — the ticket's fallback when /exit does not
# return the shell: recycle the pane (close + re-split at the seat cwd),
# printing the pane the relaunch must use.
_rotate_recycle() { # SEAT PANE CWD
  local anchor=""
  anchor=$(_rotate_tab_anchor "$2") || anchor=""
  if [[ -z "$anchor" ]]; then
    return 1
  fi
  recycle_seat_pane "$1" "$2" "$3" "$anchor" 2
}

# _rotate_count_ready SEAT TEXT — matching proof lines in a pane snapshot.
# The pre-exit baseline (CONCERNS-2, review round 1): a stale SEAT READY
# line a previous rotation at the same HEAD left in the scrollback must not
# satisfy this rotation's proof, so the post-restart match count has to
# exceed it. A recycled pane starts from zero (fresh scrollback).
_rotate_count_ready() { # SEAT TEXT
  local seat="$1" line="" got="" canon="" re="" n=0
  re="^SEAT READY ${seat} ([0-9a-fA-F]{7,40})[[:space:]]*\$"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    if [[ "$line" =~ $re ]]; then
      got="${BASH_REMATCH[1]}"
      canon=$(git -C "$ROTATE_WT_DIR" rev-parse --verify --quiet "${got}^{commit}" 2>/dev/null) || canon=""
      if [[ -n "$canon" && "$canon" == "$ROTATE_WANT_SHA" ]]; then
        n=$(( n + 1 ))
      fi
    fi
  done <<<"$2"
  printf '%s\n' "$n"
}

# _rotate_wait_ready SEAT TIMEOUT_S BASELINE — poll the pane for the seat's
# anchored proof line; rc 0 + ROTATE_READY_SHA (canonicalised against the
# object store, so a short sha still matches) only when the number of
# matching lines EXCEEDS the pre-exit baseline (a stale line cannot prove a
# new rotation) and the sha equals the live HEAD. The sha is captured from
# the regex itself (BASH_REMATCH[1]) — trailing whitespace and CRLF ride in
# the [[:space:]]* tail and never contaminate the extraction (BLOCK 1,
# review round 1).
_rotate_wait_ready() { # SEAT TIMEOUT_S BASELINE
  local seat="$1" out="" line="" got="" canon="" re="" hits=0 proof_sha=""
  local deadline=$(( SECONDS + ${2:-180} ))
  local baseline="${3:-0}"
  re="^SEAT READY ${seat} ([0-9a-fA-F]{7,40})[[:space:]]*\$"
  ROTATE_READY_SHA=""
  while (( SECONDS < deadline )); do
    out=$(herdr agent read "$seat" --source recent-unwrapped 2>/dev/null) || out=""
    hits=0
    while IFS= read -r line; do
      if [[ "$line" =~ $re ]]; then
        got="${BASH_REMATCH[1]}"
        canon=$(git -C "$ROTATE_WT_DIR" rev-parse --verify --quiet "${got}^{commit}" 2>/dev/null) || canon=""
        if [[ -n "$canon" && "$canon" == "$ROTATE_WANT_SHA" ]]; then
          hits=$(( hits + 1 ))
          proof_sha="$canon"
        fi
      fi
    done <<<"$out"
    if (( hits > baseline )); then
      ROTATE_READY_SHA="$proof_sha"
      return 0
    fi
    sleep "${ROTATE_POLL_S:-2}"
  done
  return 1
}

# _rotate_ledger_bump SEAT PANE — rotations counter + last_rotated on the
# seat's ledger entry AND the pane the seat now runs on (BLOCK 2, review
# round 1: after a recycle the old pane is closed — the ledger must follow
# the relaunch pane or later rotations, status and teardown chase a dead
# pane). Written atomically; writing the unchanged pane is a no-op.
_rotate_ledger_bump() { # SEAT PANE
  local f="${STATE_DIR}/seats.json" now tmp=""
  now=$(date +%s)
  tmp=$(mktemp "${f}.tmp.XXXXXX") || return 1
  jq --arg s "$1" --arg p "$2" --argjson ts "$now" \
    '(.seats[]? | select(.name == $s))
     |= (.rotations = ((.rotations // 0) + 1) | .last_rotated = $ts | .pane = $p)' \
    "$f" > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$f"
}


# rotate_seat SEAT [--dry-run] — the manual rotation. The impl runs in a
# subshell so a refusal's exit 2 can never leak into the caller's shell;
# the subshell's rc is the function's rc. Pre-flight refusals exit 2
# naming the predicate; in-flight failures (restart, delivery, proof) exit
# 1 leaving the fence set; success exits 0.
rotate_seat() { # SEAT [--dry-run]
  ( _rotate_seat_impl "$@" )
}

_rotate_seat_impl() { # SEAT [--dry-run]
  local seat="${1:-}" dry_run=0
  local key entry pane kind wt_dir branch agent_json status old_sid pane_out
  local prc=0 ow_rc=0 dirty="" head="" root_head="" known=0 line t="" sha="" infl=""
  local ready_baseline=0
  if [[ -z "$seat" || "${2:-}" == "-h" || "${2:-}" == "--help" ]]; then
    printf 'Usage: rotate_seat <seat> [--dry-run]\n' >&2
    exit 2
  fi
  if [[ "${2:-}" == "--dry-run" ]]; then
    dry_run=1
  elif [[ -n "${2:-}" ]]; then
    printf 'rotate: unexpected argument: %s\n' "${2:-}" >&2
    exit 2
  fi
  ROTATE_SEAT="$seat"

  # 1. the config names the seat
  key=$(_rotate_seat_key "$seat") || true
  [[ -n "$key" ]] || _rr seat-not-configured "no [seats.*] entry names '$seat' in the evaluated config emission"

  # 2. anchor seats are human-gated (they sit in tab anchor panes)
  case "$key" in
    looper|pm)
      _rr anchor-seat "$key sits in a tab anchor pane; checkpoint STATE.md and restart it by hand (human-gated)" ;;
  esac

  # 3. the ledger knows where the seat lives
  entry=$(jq -r -c --arg s "$seat" '[.seats[]? | select(.name == $s)] | .[0] // empty' \
    "$STATE_DIR/seats.json" 2>/dev/null) || true
  [[ -n "$entry" ]] || _rr seat-not-in-ledger "no seats.json entry for '$seat'"
  pane=$(jq -r '.pane // ""' <<<"$entry")
  kind=$(jq -r '.kind // ""' <<<"$entry")
  wt_dir=$(jq -r '.worktree_dir // ""' <<<"$entry")
  branch=$(jq -r '.branch // ""' <<<"$entry")
  if [[ "$(jq -r '.agentless // false' <<<"$entry")" == true ]]; then
    _rr agentless-seat "'$seat' is a durable agentless view, not a rotatable agent"
  fi
  [[ -n "$pane" ]] || _rr seat-not-in-ledger "the ledger entry for '$seat' carries no pane"

  # 3b. launch parameters from the config emission (model and effort travel
  # only with the primary kind — a fallback seat never inherits another
  # provider's model id, the boot's own rule)
  local kind_var="SEAT_KIND_${key}" model_var="SEAT_MODEL_${key}" \
        effort_var="SEAT_EFFORT_${key}" brief_var="SEAT_BRIEF_${key}"
  local primary_kind="" model="" effort="" brief_src="" brief_out=""
  primary_kind=${!kind_var:-}
  model=${!model_var:-}
  effort=${!effort_var:-}
  brief_src=${!brief_var:-}
  [[ -n "$brief_src" ]] || _rr seat-not-configured "seat $key has no brief configured"
  brief_out="${STATE_DIR}/briefs/$(basename "$brief_src")"
  if [[ "$kind" != "$primary_kind" ]]; then
    model=""
    effort=""
  fi

  # 4. no lease (freed only on integrated|promoted)
  if [[ -f "$STATE_DIR/leases.json" ]]; then
    prc=0
    # shellcheck disable=SC2016  # jq program; $s is jq's --arg binding, not this shell's
    _jq_probe "$STATE_DIR/leases.json" '(.leases // []) | any(.[]; (.seat // "") == $s)' || prc=$?
    case "$prc" in 0) _rr lease-held "the seat holds a lease (released only on integrated|promoted)" ;;
                 2) _rr lease-held "leases.json unreadable" ;; esac
  fi

  # 5. no outstanding work — attention.py's own predicate
  _rotate_outstanding_work "$seat" || ow_rc=$?
  case "$ow_rc" in
    0) _rr outstanding-work "attention.seat_has_outstanding_work is true (unfinished gate job or lease)" ;;
    1) : ;;
    *) _rr outstanding-work "attention.py probe failed (rc $ow_rc) — unanswerable" ;;
  esac

  # 6. no open review naming the seat (implementer or reviewer)
  if [[ -f "$STATE_DIR/reviews.json" ]]; then
    prc=0
    # shellcheck disable=SC2016  # jq program; $s is jq's --arg binding, not this shell's
    _jq_probe "$STATE_DIR/reviews.json" \
      '(.reviews // {}) | to_entries | any(.[];
        ((.value.seat // "") == $s or (.value.reviewer // "") == $s)
        and ((.value.state // "") | IN("review_passed", "docs_fast_path") | not))' || prc=$?
    case "$prc" in 0) _rr review-open "the seat is implementer or reviewer of an unresolved review" ;;
                 2) _rr review-open "reviews.json unreadable" ;; esac
  fi

  # 7. no queued or handed-back integration row for the seat
  if [[ -f "$STATE_DIR/integration.jsonl" ]]; then
    prc=0
    # shellcheck disable=SC2016  # jq program; $s is jq's --arg binding, not this shell's
    _jqsl_probe "$STATE_DIR/integration.jsonl" \
      'any(.[]; (.seat // "") == $s and ((.status // "") | IN("queued", "conflict")))' || prc=$?
    case "$prc" in 0) _rr integration-queued "a queued or conflict integration row names the seat" ;;
                 2) _rr integration-queued "integration.jsonl unreadable" ;; esac
  fi

  # 8. no attention decision mid-flight (interrupting one false-pauses it)
  if [[ -f "$STATE_DIR/attention.json" ]]; then
    prc=0; _jq_probe "$STATE_DIR/attention.json" '(.inflight // {}) | length > 0' || prc=$?
    infl=$(jq -r '(.inflight // {}) | values | join(", ")' "$STATE_DIR/attention.json" 2>/dev/null) || infl=""
    case "$prc" in 0) _rr attention-inflight "an attention decision is in flight (ticket(s): ${infl:-unknown})" ;;
                 2) _rr attention-inflight "attention.json unreadable" ;; esac
  fi

  # 9. the worktree is clean — and the probe itself must answer (BLOCK 3,
  # review round 1: a failed `git status` is unanswerable, never clean)
  if ! git -C "$wt_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    _rr dirty-worktree "git cannot resolve the seat worktree at ${wt_dir:-<empty>}"
  fi
  if ! dirty=$(git -C "$wt_dir" status --porcelain 2>/dev/null); then
    _rr dirty-worktree "git status failed in ${wt_dir} — unanswerable"
  fi
  [[ -z "$dirty" ]] || _rr dirty-worktree "${wt_dir} has uncommitted or untracked changes"

  # 10. HEAD is known to the supervisor (stop-anchor's own test)
  head=$(git -C "$wt_dir" rev-parse HEAD 2>/dev/null) || true
  [[ -n "$head" ]] || _rr unannounced-head "HEAD is unresolvable in $wt_dir"
  root_head=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null) || true
  [[ -n "$root_head" ]] || _rr unannounced-head "the repo root HEAD is unresolvable"
  if git -C "$REPO_DIR" merge-base --is-ancestor "$head" "$root_head" 2>/dev/null; then
    known=1
  else
    while IFS= read -r ref; do
      [[ -n "$ref" ]] || continue
      if git -C "$REPO_DIR" merge-base --is-ancestor "$head" "$ref" 2>/dev/null; then
        known=1
        break
      fi
    done < <(git -C "$REPO_DIR" for-each-ref --format='%(refname)' 'refs/heads/swarm/*/integration' 2>/dev/null)
  fi
  if (( ! known )); then
    if ! jq -e -s --arg h "$head" \
        'any(.[]; (.sha // "") as $s | ($s | length) >= 7 and ($h | startswith($s)))' \
        "$STATE_DIR/session-verdicts.jsonl" >/dev/null 2>&1; then
      _rr unannounced-head "worktree HEAD ${head:0:12} is neither in the base checkout, an integration ref, nor session-verdicts.jsonl"
    fi
  fi

  # 11. the agent is quiescent
  agent_json=$(herdr agent get "$seat" 2>/dev/null) || true
  [[ -n "$agent_json" ]] || _rr agent-status "herdr agent get failed for '$seat'"
  status=$(jq -r '.result.agent.agent_status // ""' <<<"$agent_json" 2>/dev/null) || true
  [[ -n "$status" ]] || _rr agent-status "agent_status is unanswerable for '$seat'"
  case "$status" in
    idle|done) ;;
    *) _rr agent-status "agent_status is '$status' (want idle or done)" ;;
  esac
  old_sid=$(jq -r '.result.agent.agent_session.value // ""' <<<"$agent_json" 2>/dev/null) || true

  # 12. no completion anchor sits unharvested in the pane
  if ! pane_out=$(herdr agent read "$seat" --source recent-unwrapped 2>/dev/null); then
    _rr pane-read "herdr agent read failed for '$seat'"
  fi
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    t=$(sed -nE 's/.*ARCH DONE #([A-Za-z0-9_.-]+).*/\1/p' <<<"$line" | tail -n1)
    if [[ -n "$t" ]]; then
      sha=$(sed -nE 's/.*ARCH DONE #[A-Za-z0-9_.-]+[[:space:]]+([0-9a-fA-F]{7,40}).*/\1/p' <<<"$line" | tail -n1)
      if ! _rotate_anchor_harvested "$t" "${sha:-unknown}"; then
        _rr unharvested-completion "ARCH DONE #$t @ ${sha:-<no sha>} in the pane is not in session-verdicts.jsonl"
      fi
      continue
    fi
    t=$(sed -nE 's/^[[:space:]]*REVIEW VERDICT #([A-Za-z0-9_.-]+)[[:space:]]+[0-9a-fA-F]{7,40}[[:space:]]+(PASS|BLOCK)[[:space:]]*$/\1/p' <<<"$line")
    if [[ -n "$t" ]] && ! _rotate_review_seen "$seat" "$line"; then
      _rr unharvested-completion "a REVIEW VERDICT anchor for #$t in the pane has not been harvested"
    fi
  done <<<"$pane_out"

  # --dry-run: every check above ran; print the plan and change nothing.
  if (( dry_run )); then
    printf 'rotate: dry-run — %s would rotate:\n' "$seat"
    printf '  fence: mark rotating in %s/rotations.json under a per-seat lock\n' "$STATE_DIR"
    printf '  snapshot: pane tail + old session id → %s/rotations/%s-<ts>.log\n' "$STATE_DIR" "$seat"
    printf '  exit: agent prompt %s /exit, then wait for the shell prompt (fallback: recycle pane %s)\n' "$seat" "$pane"
    printf '  relaunch: providers_start_agent %s %s %s %s %s\n' "$seat" "$kind" "$pane" "${model:-<no model>}" "$wt_dir"
    printf '  brief: re-render %s → %s, then deliver_brief_nonce\n' "$brief_src" "$brief_out"
    printf '  proof: SEAT READY %s <head sha> and agent_session %s → <new>\n' "$seat" "${old_sid:-<unset>}"
    exit 0
  fi

  # ── the rotation proper ──────────────────────────────────────────────────
  # Fence first (step 3): from here until the proof, every dispatch path
  # refuses this seat. The per-seat lock serialises concurrent rotations.
  mkdir -p "${STATE_DIR}/rotations"
  if ! _rotate_lock "$seat"; then
    printf 'rotate: another rotation holds the lock for %s — refusing\n' "$seat" >&2
    exit 1
  fi
  if ! _rotate_mark "$seat"; then
    _rotate_unlock
    printf 'rotate: could not mark %s rotating (rotations.json unreadable) — refusing\n' "$seat" >&2
    exit 1
  fi

  # Snapshot (step 4, SNAP-1 spirit): evidence before anything exits.
  local ts="" snap=""
  ts=$(date -u +%Y%m%dT%H%M%SZ)
  snap="${STATE_DIR}/rotations/${seat}-${ts}.log"
  if ! {
    printf 'rotation snapshot %s %s\n' "$seat" "$ts"
    printf 'old_session_id: %s\n' "${old_sid:-<none>}"
    printf 'pane: %s  kind: %s  worktree: %s (%s)\n' "$pane" "$kind" "$wt_dir" "$branch"
    printf '---- pane tail (recent-unwrapped) ----\n'
    printf '%s\n' "$pane_out"
  } > "$snap" 2>/dev/null; then
    printf 'rotate: snapshot write failed (%s) — the seat stays fenced rotating\n' "$snap" >&2
    exit 1
  fi

  # The proof target and the pre-exit baseline: a stale SEAT READY line a
  # previous rotation at the same HEAD left in the scrollback must not
  # satisfy this rotation's proof (CONCERNS-2, review round 1).
  ROTATE_WT_DIR="$wt_dir"
  ROTATE_WANT_SHA="$head"
  ready_baseline=$(_rotate_count_ready "$seat" "$pane_out")

  # Re-render (step 5): the brief comes from today's briefs/*.in.md + config,
  # never a stale render. A render failure aborts BEFORE the agent is killed.
  export STAMPEDE_CONFIG_FILE="${REPO_DIR}/swarm.config.toml"
  if ! render_all_briefs "$REPO_DIR" "$PROJECT_SLUG"; then
    printf 'rotate: brief re-render failed for %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
    exit 1
  fi

  # Uniform exit (step 5): one prompt, then the shell prompt must return.
  if ! herdr agent prompt "$seat" "/exit" >/dev/null 2>&1; then
    printf 'rotate: could not submit /exit to %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
    exit 1
  fi
  local relaunch_pane="$pane" recycled=0
  if ! _rotate_wait_shell "$pane" "${ROTATE_EXIT_WAIT_S:-30}"; then
    printf 'rotate: the shell prompt did not return after /exit — recycling the pane\n' >&2
    relaunch_pane=$(_rotate_recycle "$seat" "$pane" "$wt_dir") || {
      printf 'rotate: pane recycle failed for %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
      exit 1
    }
    recycled=1
  fi

  # Relaunch through the boot's own provider path: model, effort, the
  # claude Stop-hook settings and the pane cwd all ride this one call.
  if ! providers_start_agent "$seat" "$kind" "$relaunch_pane" "$model" "$wt_dir" "$effort"; then
    printf 'rotate: relaunch failed for %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
    exit 1
  fi

  # Deliver the fresh brief (step 5), then ask for the anchored proof.
  if ! deliver_brief_nonce "$seat" "$brief_out"; then
    printf 'rotate: brief delivery failed for %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
    exit 1
  fi
  local proof_msg=""
  proof_msg="ROTATION PROOF: reply with exactly one line: SEAT READY ${seat} <sha>, where <sha> is the full git rev-parse HEAD of your worktree."
  if ! herdr agent prompt "$seat" "$proof_msg" >/dev/null 2>&1; then
    printf 'rotate: proof prompt failed for %s — the seat stays fenced rotating (log: %s)\n' "$seat" "$snap" >&2
    exit 1
  fi

  # Release only on proof (step 6): BOTH the anchored line whose sha equals
  # the live worktree HEAD, and a new agent_session.value. A recycled pane
  # has fresh scrollback, so its baseline is zero.
  if (( recycled )); then
    ready_baseline=0
  fi
  if ! _rotate_wait_ready "$seat" "${ROTATE_READY_TIMEOUT_S:-180}" "$ready_baseline"; then
    printf 'rotate: no SEAT READY anchor from %s within %ss — the seat stays fenced rotating (log: %s)\n' \
      "$seat" "${ROTATE_READY_TIMEOUT_S:-180}" "$snap" >&2
    exit 1
  fi
  local new_sid=""
  new_sid=$(herdr agent get "$seat" 2>/dev/null | jq -r '.result.agent.agent_session.value // ""' 2>/dev/null) || new_sid=""
  if [[ -z "$new_sid" || "$new_sid" == "$old_sid" ]]; then
    printf 'rotate: session id did not change for %s (old %s, new %s) — the seat stays fenced rotating (log: %s)\n' \
      "$seat" "${old_sid:-<none>}" "${new_sid:-<none>}" "$snap" >&2
    exit 1
  fi

  # Proven: release the fence, make it visible, count it.
  if ! _rotate_release "$seat"; then
    printf 'rotate: WARNING — proof held but the fence could not be released for %s; fix rotations.json by hand\n' "$seat" >&2
    exit 1
  fi
  _rotate_unlock
  local sid="" payload=""
  sid=$(telemetry_session_id "$STATE_DIR") || sid=""
  if [[ -n "$sid" ]]; then
    payload=$(jq -cn --arg o "ok" --arg seat "$seat" --arg old "${old_sid:-}" --arg new "$new_sid" \
      '{outcome: $o, seat: $seat, old_session_id: $old, new_session_id: $new}')
    "$PYTHON_BIN" "${_ROTATE_LIB_DIR}/telemetry.py" log "$sid" seat.rotate "$seat" - "$payload" \
      --trace-dir "${STATE_DIR}/traces" >/dev/null 2>&1 || true
  fi
  _rotate_ledger_bump "$seat" "$relaunch_pane" \
    || printf 'rotate: WARNING — ledger update failed for %s (rotation stands)\n' "$seat" >&2
  printf 'rotate: %s rotated — session %s → %s (proof sha %s, log: %s)\n' \
    "$seat" "${old_sid:-<none>}" "$new_sid" "${ROTATE_READY_SHA:0:12}" "$snap"
  exit 0
}
