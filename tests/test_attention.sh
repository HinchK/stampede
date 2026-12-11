#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
trap 'suite_guard_wrap true' EXIT
SUITE_DONE=0
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/lib/pyenv.sh"
resolve_python >/dev/null
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
"$PYTHON_BIN" "$ROOT/tests/test_attention.py"
