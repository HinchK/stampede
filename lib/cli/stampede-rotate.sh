#!/usr/bin/env bash
# lib/cli/stampede-rotate.sh — human-invoked manual seat rotation (ROT-1).
#
# `stampede rotate [repo] <seat> [--dry-run]`: fail-closed context reset for
# one idle, non-anchor seat. Discovered by bin/stampede's convention
# dispatch (lib/cli/stampede-<cmd>.sh defines stampede_cmd_<cmd>); all
# behaviour lives in lib/rotate.sh — this module only binds the target
# repo's config emission and state, the same env contract the launcher
# assembles.
stampede_cmd_rotate() {
  local root repo="$PWD" seat="" dry=0
  root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
  if [[ "${1:-}" == -h || "${1:-}" == --help ]]; then
    printf 'Usage: stampede rotate [repo] <seat> [--dry-run]\n'
    printf 'Fail-closed context reset for one idle, non-anchor seat (ROT-1).\n'
    printf 'Refuses on any lease, gate, review, integration row, dirty tree,\n'
    printf 'unharvested verdict, non-idle agent, or anchor seat. Proof of reset:\n'
    printf 'a SEAT READY <seat> <sha> anchor plus a new agent session id.\n'
    return 0
  fi
  if [[ -d "${1:-}" ]]; then
    repo="$1"
    shift
  fi
  seat="${1:-}"
  if [[ -z "$seat" ]]; then
    printf 'rotate: a seat name is required\n' >&2
    return 2
  fi
  shift
  if [[ "${1:-}" == "--dry-run" ]]; then
    dry=1
  elif [[ -n "${1:-}" ]]; then
    printf 'rotate: unexpected argument: %s\n' "${1:-}" >&2
    return 2
  fi
  repo=$(cd "$repo" 2>/dev/null && pwd -P) || {
    printf 'rotate: repository directory not found\n' >&2
    return 1
  }
  local config="${repo}/swarm.config.toml"
  if [[ ! -f "$config" || ! -f "${repo}/.herdr-swarm/seats.json" ]]; then
    printf 'rotate: project configuration or seat ledger missing; run stampede setup and up first\n' >&2
    return 1
  fi
  # shellcheck source=/dev/null  # config.sh pulls common/pyenv/providers
  source "$root/lib/config.sh"
  local PROJECT_SLUG cfg_env
  PROJECT_SLUG=$(config_project_slug "$config" "$(basename "$repo")")
  if ! cfg_env=$(config_dump_env "$PROJECT_SLUG" "$config"); then
    printf 'rotate: invalid project configuration\n' >&2
    return 1
  fi
  eval "$cfg_env"
  export REPO_DIR="$repo" STATE_DIR="${repo}/.herdr-swarm" PROJECT_SLUG \
         SCRIPT_DIR="$root" PYTHON_BIN
  # shellcheck source=/dev/null  # rotate.sh sources its own function deps
  source "$root/lib/rotate.sh"
  if (( dry )); then
    rotate_seat "$seat" --dry-run
  else
    rotate_seat "$seat"
  fi
}
