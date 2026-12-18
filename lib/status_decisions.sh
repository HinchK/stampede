#!/usr/bin/env bash
# lib/status_decisions.sh — read-only decision cards for swarm_status (P1)
#
# Surfaces receipt-backed items that need a human yes/no before the swarm
# advances. Does not mutate git, .herdr-swarm/, or agent config.

set -euo pipefail

# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
if ! declare -f config_get >/dev/null 2>&1; then
  # shellcheck disable=SC1091
  source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
fi

# Print a "Needs a person" block when any card applies. Returns 0 always.
status_decisions_print() { # ABS_TARGET [INDENT]
  local abs_target="$1" indent="${2:-  }"
  git -C "$abs_target" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0

  local config_path="${abs_target}/swarm.config.toml"
  local -a body=()
  local line cards=0

  if git -C "$abs_target" show-ref --verify --quiet refs/heads/main \
    && command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    local ci_json conclusion head_sha run_id
    ci_json=$(cd "$abs_target" && gh run list --branch main -L 1 \
      --json conclusion,headSha,databaseId 2>/dev/null) || ci_json=""
    conclusion=$(jq -r '.[0].conclusion // empty' <<<"${ci_json:-[]}")
    if [[ "$conclusion" == "failure" ]]; then
      head_sha=$(jq -r '.[0].headSha // empty' <<<"$ci_json")
      run_id=$(jq -r '.[0].databaseId // empty' <<<"$ci_json")
      cards=$((cards + 1))
      body+=("  • Main CI failed on main @ ${head_sha:0:7} (run ${run_id})")
      body+=("    Evidence: gh run list --branch main -L 1")
      body+=("    Act: fix or inspect before promote; do not advance integration while main is red.")
    fi
  fi

  if git -C "$abs_target" show-ref --verify --quiet refs/heads/main; then
    local slug int_ref int_sha main_sha red_flag=""
    slug=$(config_get swarm.name "$(slugify "$(basename "$abs_target")")" "$config_path")
    int_ref="refs/heads/swarm/${slug}/integration"
    if git -C "$abs_target" show-ref --verify --quiet "$int_ref"; then
      int_sha=$(git -C "$abs_target" rev-parse "${int_ref}^{commit}")
      main_sha=$(git -C "$abs_target" rev-parse main)
      if [[ "$int_sha" != "$main_sha" ]]; then
        if grep -qiE '\(RED\)|suite \(RED\)' < <(git -C "$abs_target" log --oneline "main..${int_ref}" 2>/dev/null); then
          red_flag=" · subject mentions RED"
        fi
        cards=$((cards + 1))
        body+=("  • Integration ref ${int_ref#refs/heads/} is not at main (${int_sha:0:7} vs ${main_sha:0:7})${red_flag}")
        while IFS= read -r line; do
          [[ -n "$line" ]] || continue
          body+=("      ${line}")
        done < <(git -C "$abs_target" log --oneline -3 "main..${int_ref}" 2>/dev/null)
        body+=("    Evidence: git log --oneline main..${int_ref#refs/heads/}")
        body+=("    Act: review arbiter queue; reset integration onto main only from a human shell after drain lock is clear.")
      fi
    fi
  fi

  local seats_file="${abs_target}/.herdr-swarm/seats.json"
  if [[ -f "$seats_file" ]] && git -C "$abs_target" show-ref --verify --quiet refs/heads/main; then
    local name wt branch sha
    while IFS=$'\t' read -r name wt branch; do
      [[ -n "$name" && -n "$wt" && -d "$wt" ]] || continue
      sha=$(git -C "$wt" rev-parse HEAD 2>/dev/null) || continue
      git -C "$abs_target" merge-base --is-ancestor "$sha" main 2>/dev/null || continue
      cards=$((cards + 1))
      body+=("  • Seat ${name} is on ${branch:-<branch>} (${sha:0:7}), already in main — worktree still active")
      body+=("    Evidence: git merge-base --is-ancestor ${sha:0:7} main")
      body+=("    Act: when idle, re-seat or run worktree sweep; do not promote from this branch.")
    done < <(jq -r '.seats[]? | select(.isolated == true and (.worktree_dir | type) == "string")
      | "\(.name)\t\(.worktree_dir)\t\(.branch // "")"' "$seats_file" 2>/dev/null)
  fi

  ((${#body[@]} == 0)) && return 0

  local _b="${BOLD:-}" _c="${CYAN:-}" _r="${RESET:-}"
  printf '\n%s%s  Needs a person (%s):%s\n' "$_b" "$_c" "$cards" "$_r"
  local item
  for item in "${body[@]}"; do
    printf '%s%s%s\n' "$indent" "$item" "$_r"
  done
}