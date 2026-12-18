#!/usr/bin/env bash
# tests/helpers/suite-guard.sh — the abort sentinel (VERDICT-4).
#
# Under the bash 3.2 floor, the two common mid-run death classes exit with a
# PENDING STATUS OF 0 (probed 2026-12-09, /bin/bash 3.2.57):
#   - a `set -u` unbound-variable error: pending rc=0
#   - a failed `source`: pending rc=0
# so an EXIT trap cannot catch them through $? alone, whatever it does with
# it. (The earlier story — "the trap's successful rm replaces the status" —
# was wrong: the status was already 0.) The only reliable witness is the
# suite reaching its own summary line.
#
# A suite that adopts the sentinel:
#   1. sources this helper,
#   2. sets SUITE_DONE=0 right after its trap,
#   3. wraps its whole trap body:  trap 'suite_guard_wrap <body>' EXIT
#      (a compound body becomes a local function the wrap can call),
#   4. sets SUITE_DONE=1 immediately BEFORE its final status line — before
#      `(( FAIL == 0 ))`, not after: a failing summary must not look like an
#      abort when set -e fires on it,
#   5. sets SUITE_DONE=1 before any deliberate early exit.
# The wrap captures the pending status before the cleanup body runs, so a
# completed run keeps its own status — a counted failure stays a failure, a
# deliberate exit keeps its code — and an abort exits 1 and says so.
#
# Sourced by the suites, never executed directly; held to the same lint bar
# via the Makefile's helpers glob. Proven in tests/test_suite_guard.sh.

suite_guard_wrap() { # CLEANUP-CMD… — the suite's whole EXIT-trap body, wrapped
  local rc=$?
  "$@" || true                       # cleanup stays best-effort, as before
  if [[ "${SUITE_DONE:-0}" == 1 ]]; then
    exit "$rc"                       # a completed run keeps its own status
  fi
  printf 'suite ABORTED before its summary (pending rc=%d) — it did not reach its summary line\n' "$rc" >&2
  exit 1
}
