#!/usr/bin/env bash
# tests/test_cli_config_path.sh — arbiter/autopilot resolve the bound config
# (#CFG-PATH-1, completing F-A for the CLI entry points).
#
# herdr-loop-swarm.sh persists the active config path to
# .herdr-swarm/config.path (and exports STAMPEDE_CONFIG_FILE) at launch;
# lib/lifecycle.sh already resolves it for the roster check. The two human
# entry points still hard-coded <repo>/swarm.config.toml, so a swarm whose
# config lives elsewhere refused to drain/promote/autopilot with a bogus
# "run stampede setup and up first". This suite pins the same precedence
# the roster check uses: root config, then the bound config.path, then
# STAMPEDE_CONFIG_FILE.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

if [[ "${_TEST_CFG_PATH_HERM:-}" != 1 ]]; then
  _unsets=()
  for _v in $(compgen -e | grep -E '^(HERDR_|STAMPEDE_)' || true); do
    _unsets+=(-u "$_v")
  done
  exec env "${_unsets[@]}" _TEST_CFG_PATH_HERM=1 "$BASH" "$0" "$@"
fi

# shellcheck disable=SC1091  # shared interpreter resolver
source "$ROOT/lib/pyenv.sh"
resolve_python >/dev/null

# shellcheck source=/dev/null  # convention-dispatched command modules
source "$ROOT/lib/cli/stampede-arbiter.sh"
# shellcheck source=/dev/null
source "$ROOT/lib/cli/stampede-autopilot.sh"

R="$T/repo"
BOUND="$T/bound"
mkdir -p "$R/.herdr-swarm" "$BOUND"
git init -q -b main "$R"
git -C "$R" -c user.name=T -c user.email=t@e commit -q --allow-empty -m base
# A valid bound config: the project name reaches the integration ref the
# commands create, so the assertions prove the BOUND file was the one read.
printf '[swarm]\nname = "bound"\n' > "$BOUND/swarm.config.toml"
printf 'REPO=""\nREPO_LOCAL_ONLY=1\nTEST_CMD="make -n test"\n' > "$R/.herdr-swarm/profile.env"
printf '.herdr-swarm/\nswarm.config.toml\n' > "$R/.git/info/exclude"

PASS=0; FAIL=0
ok()  { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# ── arbiter: config.path binds the config the entry point uses ─────────────
printf '%s\n' "$BOUND/swarm.config.toml" > "$R/.herdr-swarm/config.path"
arb_out=$(stampede_cmd_arbiter "$R" init-ref 2>&1) \
  && check "arbiter init-ref uses the config.path-bound config" \
        '[[ $(git -C "$R" show-ref --verify --quiet refs/heads/swarm/bound/integration; echo $?) == 0 ]]' \
  || bad "arbiter init-ref refused with a bound config: $arb_out"

# ── arbiter: a stale config.path falls back to STAMPEDE_CONFIG_FILE ────────
rm -f "$R/.herdr-swarm/config.path" "$R/.herdr-swarm"/*.tmp 2>/dev/null || true
git -C "$R" update-ref -d refs/heads/swarm/bound/integration 2>/dev/null || true
printf '%s\n' "$T/missing/swarm.config.toml" > "$R/.herdr-swarm/config.path"
env_out=$(STAMPEDE_CONFIG_FILE="$BOUND/swarm.config.toml" stampede_cmd_arbiter "$R" init-ref 2>&1) \
  && check "arbiter init-ref falls back to STAMPEDE_CONFIG_FILE past a stale config.path" \
        '[[ $(git -C "$R" show-ref --verify --quiet refs/heads/swarm/bound/integration; echo $?) == 0 ]]' \
  || bad "arbiter init-ref refused with the env fallback: $env_out"

# ── arbiter: no config anywhere still fails closed ──────────────────────────
rm -f "$R/.herdr-swarm/config.path"
git -C "$R" update-ref -d refs/heads/swarm/bound/integration 2>/dev/null || true
none_out=$(stampede_cmd_arbiter "$R" init-ref 2>&1) && rc=0 || rc=$?
check "arbiter without any config refuses fail-closed" \
  '[[ "$rc" != 0 && "$none_out" == *"project configuration/profile missing"* ]]'
unset rc

# ── autopilot: config.path binds the config the entry point uses ───────────
printf '%s\n' "$BOUND/swarm.config.toml" > "$R/.herdr-swarm/config.path"
"$PYTHON_BIN" "$ROOT/lib/attention.py" mode "$R" loud >/dev/null
auto_out=$(stampede_cmd_autopilot "$R" on 2>&1) \
  && check "autopilot on uses the config.path-bound config (bound integration ref)" \
        '[[ $(git -C "$R" show-ref --verify --quiet refs/heads/swarm/bound/integration; echo $?) == 0 ]]' \
  || bad "autopilot on refused with a bound config: $auto_out"

# ── autopilot: the env fallback also binds ─────────────────────────────────
stampede_cmd_autopilot "$R" off >/dev/null 2>&1 || true
git -C "$R" update-ref -d refs/heads/swarm/bound/integration 2>/dev/null || true
rm -f "$R/.herdr-swarm/config.path"
env_auto=$(STAMPEDE_CONFIG_FILE="$BOUND/swarm.config.toml" stampede_cmd_autopilot "$R" on 2>&1) \
  && check "autopilot on falls back to STAMPEDE_CONFIG_FILE" \
        '[[ $(git -C "$R" show-ref --verify --quiet refs/heads/swarm/bound/integration; echo $?) == 0 ]]' \
  || bad "autopilot on refused with the env fallback: $env_auto"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
