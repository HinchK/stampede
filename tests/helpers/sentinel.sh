#!/usr/bin/env bash
# tests/helpers/sentinel.sh — sourced by every suite with an EXIT trap.
# bash 3.2 enters the EXIT trap with $? = 0 after a shell error, so only this flag can tell a finished suite from one that died.

SUITE_DONE=0

suite_done() { SUITE_DONE=1; }

suite_trap() { # BODY — use instead of `trap BODY EXIT`; call it again to re-install
  # shellcheck disable=SC2064  # $? must be read at exit; BODY is fixed now
  trap "suite_exit \$? $(printf '%q' "$1")" EXIT
}

suite_exit() { # RC BODY — a failed summary keeps its own non-zero status
  local rc="${1:-0}"
  { eval "${2:-}"; } || true
  if [[ "${SUITE_DONE:-0}" != 1 && "$rc" == 0 ]]; then
    printf '\n✖ %s: suite ABORTED before its summary\n' "${0##*/}" >&2
    exit 1
  fi
  exit "$rc"
}
