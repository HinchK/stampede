#!/bin/bash
# tests/test_status_decisions.sh — P1 decision cards (read-only)

set -u

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=0
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; }

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRATCH=$(mktemp -d /tmp/stampede-status-decisions.XXXXXX)
trap 'suite_guard_wrap rm -rf "$SCRATCH"' EXIT
REPO="$SCRATCH/repo"
mkdir -p "$REPO/.herdr-swarm"

# shellcheck disable=SC1091
source "$REPO_ROOT/lib/status_decisions.sh"

git -C "$REPO" init -q
git -C "$REPO" config user.email t@t && git -C "$REPO" config user.name t
git -C "$REPO" commit -q --allow-empty -m "seed"
git -C "$REPO" branch -M main

printf '[swarm]\nname = "testslug"\n' > "$REPO/swarm.config.toml"

mkdir -p "$SCRATCH/gh-bin"
cat > "$SCRATCH/gh-bin/gh" <<'EOF'
#!/bin/bash
if [[ "$1" == "auth" ]]; then exit 0; fi
if [[ "$*" == *"--json conclusion,headSha,databaseId"* ]]; then
  printf '[{"conclusion":"failure","headSha":"deadbeefdeadbeefdeadbeefdeadbeefdeadbeef","databaseId":99}]\n'
  exit 0
fi
exit 0
EOF
chmod +x "$SCRATCH/gh-bin/gh"

_emit() {
  PATH="$SCRATCH/gh-bin:$PATH" REPO_DIR="$REPO" status_decisions_print "$REPO" "  "
}

echo "==> main CI failure card"
out=$(_emit)
printf '%s' "$out" | grep -q 'Needs a person' && ok "section header" || bad "no header: $out"
printf '%s' "$out" | grep -q 'Main CI failed' && ok "main CI card" || bad "no CI card"

echo "==> integration ahead of main"
git -C "$REPO" checkout -q -b swarm/testslug/integration
git -C "$REPO" commit -q --allow-empty -m "wip suite (RED)"
INT=$(git -C "$REPO" rev-parse HEAD)
git -C "$REPO" checkout -q main
out=$(_emit)
printf '%s' "$out" | grep -q "Integration ref swarm/testslug/integration is not at main (${INT:0:7}" && ok "integration drift card" \
  || bad "integration card: $out"
printf '%s' "$out" | grep -qi 'RED' && ok "RED subject surfaced" || bad "RED flag missing"

echo "==> merged isolated seat"
WT="$REPO/.herdr-swarm/worktrees/helper-testslug"
mkdir -p "$WT"
git -C "$REPO" worktree add -q -b feat/done "$WT" main
DONE=$(git -C "$WT" rev-parse HEAD)
git -C "$REPO" merge -q --ff-only feat/done
cat > "$REPO/.herdr-swarm/seats.json" <<EOF
{"seats":[{"name":"helper-testslug","isolated":true,"worktree_dir":"$WT","branch":"feat/done"}]}
EOF
out=$(_emit)
printf '%s' "$out" | grep -q "Seat helper-testslug is on feat/done (${DONE:0:7})" && ok "merged seat card" || bad "seat card: $out"

echo "==> read-only"
touch "$SCRATCH/marker"
_emit >/dev/null
newer=$(find "$REPO/.herdr-swarm" -type f -newer "$SCRATCH/marker" 2>/dev/null)
[[ -z "$newer" ]] && ok "no swarm state writes" || bad "touched: $newer"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
[[ "$FAIL" -eq 0 ]]