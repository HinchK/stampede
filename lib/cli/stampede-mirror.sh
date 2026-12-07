#!/usr/bin/env bash
# lib/cli/stampede-mirror.sh — `stampede mirror` (MIRROR-1, spec §4.A).
# Thin wrapper: arguments and help. The policy lives in lib/mirror.sh.
set -euo pipefail

_mirror_usage() {
  cat <<'EOF'
usage: stampede mirror <herdr-workspace-id> [--dry-run]

Copy one herdr workspace's layout into Herdr.app as idle shells: a space
named after the workspace, the same tabs in the same order, the same panes
in the same places, one login shell per pane in that pane's folder.

  --dry-run   print the plan and stop; nothing is created

The herdr workspace is only read. Nothing runs, moves, is typed or is
closed, and no file is written. There is no undo: to remove a mirror,
close its space in Herdr.app.
EOF
}

stampede_cmd_mirror() {
  local dry=0 id=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        _mirror_usage
        return 0
        ;;
      --dry-run)
        dry=1
        ;;
      -*)
        printf 'stampede mirror: unknown flag: %s\n\n' "$1" >&2
        _mirror_usage >&2
        return 2
        ;;
      *)
        if [[ -n "$id" ]]; then
          printf 'stampede mirror: one workspace id, not two (%s, %s)\n\n' \
            "$id" "$1" >&2
          _mirror_usage >&2
          return 2
        fi
        id="$1"
        ;;
    esac
    shift
  done
  if [[ -z "$id" ]]; then
    printf 'stampede mirror: a workspace id is required\n\n' >&2
    _mirror_usage >&2
    return 2
  fi
  local root
  root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
  # shellcheck source=/dev/null
  source "$root/lib/mirror.sh"
  mirror_run "$id" "$dry"
}
