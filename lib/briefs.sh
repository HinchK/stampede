#!/usr/bin/env bash
# lib/briefs.sh — Dynamic Brief Templating and Nonce Delivery Protocol
# Prototype for Ticket: [Brief Templating Syntax and Nonce File Protocol]
#
# Renders briefs/*.in.md into ${TARGET_DIR}/.herdr-swarm/briefs/*.md
# Delivers briefs via file-path reference rather than raw inline prompt strings.

set -euo pipefail

# shellcheck disable=SC1091  # dynamically resolved sibling lib
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck disable=SC1091  # tomllib-capable interpreter (DOG-1)
source "$(dirname "${BASH_SOURCE[0]}")/pyenv.sh"
resolve_python

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BRIEFS_SRC_DIR="${SCRIPT_DIR}/briefs"

# Substitute {{KEY}} variables in a template file using Python for safety.
# LOOPER-1 D2 conditional rendering (flags travel via the environment,
# never interpolated into the Python source):
#   BRIEF_REPO_LOCAL_ONLY=1  a local-only repo renders no '-R local-only'
#                            gh flags; prose says "local-only" plainly.
#   BRIEF_PROXY_ENDPOINT     empty/absent drops the proxy endpoint line
#                            instead of rendering empty backticks.
substitute_template() {
  local template_in="$1"
  local output_out="$2"
  local vars_json="$3"

  mkdir -p "$(dirname "$output_out")"

  "$PYTHON_BIN" - "$template_in" "$output_out" "$vars_json" <<'PYCODE'
import json, os, sys

with open(sys.argv[1], 'r', encoding='utf-8') as f:
    content = f.read()

for k, v in json.loads(sys.argv[3]).items():
    content = content.replace('{{' + k + '}}', str(v))

if os.environ.get('BRIEF_REPO_LOCAL_ONLY') == '1':
    content = content.replace(' -R local-only', '').replace('-R local-only ', '')
    content = content.replace('`-R local-only`', 'the default remote')

if not os.environ.get('BRIEF_PROXY_ENDPOINT'):
    content = ''.join(
        line + '\n' for line in content.splitlines()
        if 'Local routing proxy endpoint: ``' not in line
    )

with open(sys.argv[2], 'w', encoding='utf-8') as f:
    f.write(content)
PYCODE
}

# Render all brief templates for a target repository and slug
render_all_briefs() {
  local target_dir="${1:-$PWD}"
  local slug="${2:-}"
  local dest_dir="${target_dir}/.herdr-swarm/briefs"

  # Load profile variables
  # shellcheck disable=SC1091  # dynamically resolved sibling lib
  source "${SCRIPT_DIR}/lib/profile.sh"
  # LOOPER-1 D2: a broken profile must abort the render, not fall back to
  # placeholder defaults ('-R none', `run none`). errexit is suppressed for
  # this whole function when a caller invokes it in a `||` list, so the
  # failure is checked explicitly here.
  if ! ensure_profile "$target_dir" 0 >/dev/null 2>&1; then
    printf '  \033[31m✖ Brief render aborted: profile unresolvable for %s (set REPO/TEST_CMD, or mark local-only).\033[0m\n' \
      "$target_dir" >&2
    return 1
  fi

  # Load config variables
  # shellcheck disable=SC1091  # dynamically resolved sibling lib
  source "${SCRIPT_DIR}/lib/config.sh"
  local cfg_env
  cfg_env=$(config_dump_env "$slug") || return 1
  eval "$cfg_env"

  # Build replacement JSON dictionary.
  # SCRIPT_DIR / ARBITER_BIN: the absolute orchestrator paths, so brief
  # templates can point agents at the governing arbiter instead of a
  # cwd-relative `lib/arbiter.sh` that resolves inside the target (DOG-13).
  # Travel via the environment — never interpolated into the Python source.
  export SCRIPT_DIR
  export ARBITER_BIN="${SCRIPT_DIR}/lib/arbiter.sh"
  # LOOPER-1 D2 conditional values: an empty/none REPO renders as a plain
  # 'local-only' statement (never '-R none'); 'none' means unset for the
  # proxy endpoint too.
  export BRIEF_REPO_LOCAL_ONLY=0
  if [[ -z "${REPO:-}" ]]; then
    export BRIEF_REPO_LOCAL_ONLY=1
  fi
  local proxy_endpoint="${PROXY_ENDPOINT:-}"
  [[ "$proxy_endpoint" == "none" ]] && proxy_endpoint=""
  export BRIEF_PROXY_ENDPOINT="$proxy_endpoint"
  local vars_json
  vars_json=$("$PYTHON_BIN" -c "
import json, os, sys

slug = sys.argv[1]
vars_map = {
    'REPO': os.environ.get('REPO') or 'local-only',
    'TEST_CMD': os.environ.get('TEST_CMD', 'echo no-test-suite'),
    'ECOSYSTEM': os.environ.get('ECOSYSTEM', 'generic'),
    'DOCS_DIR': os.environ.get('DOCS_DIR', 'docs'),
    'SLUG': slug,
    'SCRIPT_DIR': os.environ.get('SCRIPT_DIR', ''),
    'ARBITER_BIN': os.environ.get('ARBITER_BIN', ''),
    'ARCH_NAME': os.environ.get('SEAT_NAME_arch_1') or os.environ.get('SEAT_NAME_arch', 'arch-' + slug),
    'LOOPER_NAME': os.environ.get('SEAT_NAME_looper', 'looper-' + slug),
    'PM_NAME': os.environ.get('SEAT_NAME_pm', 'pm-' + slug),
    'DOCS_NAME': os.environ.get('SEAT_NAME_docs', 'agy-docs-' + slug),
    'GH_NAME': os.environ.get('SEAT_NAME_gh', 'agy-gh-' + slug),
    'REVIEWER_NAME': os.environ.get('SEAT_NAME_reviewer', 'reviewer-' + slug),
    'TRACE_DIR': os.environ.get('SWARM_TRACE_DIR', '.herdr-swarm/traces'),
    'PROXY_ENDPOINT': os.environ.get('BRIEF_PROXY_ENDPOINT', ''),
}
print(json.dumps(vars_map))
" "$slug")

  mkdir -p "$dest_dir"

  # Render each template file in briefs/
  for tmpl in "$BRIEFS_SRC_DIR"/*.in.md; do
    [[ -f "$tmpl" ]] || continue
    local base
    base=$(basename "$tmpl" .in.md)
    local out_path="${dest_dir}/${base}.md"
    substitute_template "$tmpl" "$out_path" "$vars_json"
    printf '  \033[32m✓\033[0m Rendered brief: %s -> %s\n' "$(basename "$tmpl")" "$out_path"
  done
}

# HERDR-4: one submission path. The live probe (2026-10-07, Herdr 0.9.3 —
# docs/findings/brief-delivery-probe.md) proved `agent prompt` alone submits
# for every kind the swarm seats (opencode, claude, agy), so the legacy
# `sleep 1 && send-keys enter` follow-up is GONE everywhere: a stray Enter can
# resubmit the previous prompt on an opencode pane (duplicate dispatch).
_BRIEFS_PROMPT_WAIT_CACHE=""
_briefs_prompt_has_wait() {
  if [[ -z "$_BRIEFS_PROMPT_WAIT_CACHE" ]]; then
    if grep -q -- '--wait' < <(herdr agent prompt --help 2>&1); then
      _BRIEFS_PROMPT_WAIT_CACHE=yes
    else
      _BRIEFS_PROMPT_WAIT_CACHE=no
    fi
  fi
  [[ "$_BRIEFS_PROMPT_WAIT_CACHE" == yes ]]
}

# Deliver brief to seated agent using file-path nonce protocol.
# Contract (HERDR-4): exactly one `agent prompt` per delivery — no Enter
# follow-up — with `--wait` where the capability probe says yes; failures are
# surfaced (delivered / FAILED:reason), never swallowed.
deliver_brief_nonce() {
  local seat_name="$1"
  local brief_path="$2"

  if [[ ! -f "$brief_path" ]]; then
    printf '  \033[31m✖ Brief file not found: %s\033[0m\n' "$brief_path" >&2
    return 1
  fi

  # Compact reference prompt (<200 bytes, immune to buffer truncation).
  # NOTE: herdr parses options only AFTER the <TEXT> positional —
  # `prompt <target> --wait <text>` is an arg-parser error (probe receipt).
  local prompt_msg="STANDING BRIEF: You are seated as '${seat_name}'. Your standing brief is rendered at '${brief_path}'. Read it immediately using your file viewing tools and adopt this posture. Acknowledge when ready."
  local out rc
  if _briefs_prompt_has_wait; then
    out=$(herdr agent prompt "$seat_name" "$prompt_msg" --wait --timeout 90000 2>&1) && rc=0 || rc=$?
  else
    out=$(herdr agent prompt "$seat_name" "$prompt_msg" 2>&1) && rc=0 || rc=$?
  fi

  if [[ $rc -eq 0 ]]; then
    printf '  \033[32m✓\033[0m Brief delivered to %s (%s)\n' "$seat_name" "$(basename "$brief_path")"
    return 0
  fi

  # agent_blocked: herdr rejected the submission pre-send — report, never
  # retry (ADR 0017 D4; a blocked agent must not be nudged by a resubmit).
  if [[ "$out" == *agent_blocked* ]]; then
    printf '  \033[31m✖ Brief delivery FAILED for %s: agent_blocked (agent is blocked — prompt was not sent; not retrying)\033[0m\n' "$seat_name" >&2
    return 1
  fi

  # agent_prompt_stalled / timeout are INDETERMINATE, not failures: the probe
  # caught claude returning agent_prompt_stalled while the prompt was in fact
  # submitted and answered. Degrade to a bounded pane read verifying the
  # STANDING BRIEF marker (typing == submission on a --wait-capable Herdr)
  # before deciding; unverified ⇒ FAILED.
  local code
  code=$(printf '%s' "$out" | sed -nE 's/.*"code":"([a-z_]+)".*/\1/p' | head -n1)
  case "${code:-rc$rc}" in
    agent_prompt_stalled|timeout)
      local _
      for _ in 1 2 3; do
        if grep -q "$BRIEF_ACK_REGEX" \
             < <(herdr agent read "$seat_name" --source recent-unwrapped --lines 200 2>/dev/null); then
          printf '  \033[32m✓\033[0m Brief delivered to %s (%s, verified by pane read after %s)\n' \
            "$seat_name" "$(basename "$brief_path")" "${code:-timeout}"
          return 0
        fi
        sleep 2
      done
      printf '  \033[31m✖ Brief delivery FAILED for %s: %s (marker not in pane output)\033[0m\n' \
        "$seat_name" "${code:-timeout}" >&2
      return 1
      ;;
    *)
      printf '  \033[31m✖ Brief delivery FAILED for %s: %s\033[0m\n' \
        "$seat_name" "${code:-${out:0:160}}" >&2
      return 1
      ;;
  esac
}

# CLI dispatcher
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cmd="${1:-render}"
  case "$cmd" in
    render)
      render_all_briefs "${2:-$PWD}" "${3:-dev}"
      ;;
    deliver)
      deliver_brief_nonce "${2:-}" "${3:-}"
      ;;
    *)
      echo "Usage: $0 [render [target_dir] [slug]|deliver <seat_name> <brief_path>]"
      exit 1
      ;;
  esac
fi
