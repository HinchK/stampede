#!/usr/bin/env bash
# tests/test_models_wizard.sh — `stampede models` via piped stdin and stub CLIs.
set -euo pipefail

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'suite_guard_wrap rm -rf "$TMP"' EXIT
PASS=0
FAIL=0
ok()  { printf '  ✓ [%s] %s\n' "$1" "$2"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ [%s] %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }
check() {
  local label="$1" desc="$2" body="$3"
  if eval "$body" >/dev/null 2>&1; then ok "$label" "$desc"; else bad "$label" "$desc"; fi
}

mkdir -p "$TMP/bin"
cat > "$TMP/bin/agy" <<'EOF'
#!/bin/sh
[ "$1" = --version ] && { echo agy-stub; exit 0; }
[ "$1" = models ] && printf 'Fetching available models...\ngemini-4-neon-low\tNeon (Low)\ngemini-4-neon-high\tNeon (High)\n'
exit 0
EOF
cat > "$TMP/bin/opencode" <<'EOF'
#!/bin/sh
[ "$1" = --version ] && { echo opencode-stub; exit 0; }
[ "$1" = models ] && printf '%s\n' zai-coding-plan/glm-5.3 zai-coding-plan/glm-5.4
exit 0
EOF
printf '#!/bin/sh\n[ "$1" = --version ] && echo claude-stub\nexit 0\n' > "$TMP/bin/claude"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HERDR_CALLS"\n' > "$TMP/bin/herdr"
chmod +x "$TMP/bin/"*
ln -s /bin/bash "$TMP/bin/bash"  # bash 3.2 is the floor, not the PATH bash
export PATH="$TMP/bin:$PATH" HERDR_CALLS="$TMP/herdr.calls"

new_repo() {
  local repo="$TMP/$1"
  mkdir -p "$repo"
  git -C "$repo" init -q
  cat > "$repo/swarm.config.toml" <<'EOF'
# top comment survives
[swarm]
name = "demo"

# the orchestrator seat
[seats.looper]
name = "looper"
role = "Loop"
default_kind = "agy"
model = "gemini-4-neon-low" # inline note
brief = "briefs/looper.md"
cost_tier = "low"

[seats.arch_1]
name = "arch-1"
role = "Impl"
kinds = ["opencode", "claude"]
model = "zai-coding-plan/glm-5.3"
brief = "briefs/arch.md"
worktree = true

[seats.off]
name = "off"
default_kind = "agy"
enabled = false
EOF
  cp "$repo/swarm.config.toml" "$repo/orig.toml"
  printf '%s\n' "$repo"
}

seat_block() { awk -v h="[seats.$2]" '$0 == h {on = 1; next} /^\[/ {on = 0} on' "$1/swarm.config.toml"; }
wiz() {
  local repo="$1"; shift
  printf '%s\n' "$@" | "$ROOT/bin/stampede" models "$repo" > "$TMP/out" 2>&1
}

echo "── models wizard suite (scratch: $TMP)"

# stdin: start; looper model/effort/ok; arch_1 kind/model/[effort]/ok; write; up
R=$(new_repo keep)
check "1a" "Enter everywhere exits 0" 'wiz "$R" "" "" "" "" "" "" "" "" ""'
check "1b" "Enter everywhere leaves the file byte-identical" 'cmp -s "$R/swarm.config.toml" "$R/orig.toml"'
check "1c" "stages count every enabled seat plus review (3)" 'grep -q "Stage 1/3 · Seat looper" "$TMP/out" && grep -q "Stage 3/3 · Review and write" "$TMP/out"'
check "1d" "a disabled seat gets no stage" '! grep -q "Seat off" "$TMP/out"'
check "1e" "agy models are listed live, banner line dropped" 'grep -q "gemini-4-neon-high" "$TMP/out" && ! grep -q "Fetching" <(grep ") " "$TMP/out")'
check "1f" "opencode has no effort flag and says so" 'grep -q "opencode has no effort flag" "$TMP/out"'
check "1g" "a single-kind seat is not asked for a type" 'grep -q "the only installed kind this seat allows" "$TMP/out"'

R=$(new_repo model)
wiz "$R" "" 2 "" y "" "" "" y n || true
check "2a" "picking a listed model writes it" 'seat_block "$R" looper | grep -qx "model = \"gemini-4-neon-high\" # inline note"'
check "2b" "cost_tier follows the chosen model" 'seat_block "$R" looper | grep -qx "cost_tier = \"high\""'
check "2c" "comments outside the edited line are preserved" 'grep -q "^# top comment survives" "$R/swarm.config.toml" && grep -q "^# the orchestrator seat" "$R/swarm.config.toml"'
check "2d" "untouched seat is unchanged" '[[ "$(seat_block "$R" arch_1)" == "$(awk -v h="[seats.arch_1]" "\$0 == h {on = 1; next} /^\\[/ {on = 0} on" "$R/orig.toml")" ]]'
check "2e" "a typed unlisted model id is accepted once confirmed" 'R2=$(new_repo typed); wiz "$R2" "" my-custom-id y "" y "" "" "" y n; seat_block "$R2" looper | grep -qx "model = \"my-custom-id\" # inline note"'
R2=$(new_repo stray)
wiz "$R2" "" y n "" y "" "" "" n n || true
check "2f" "a stray unlisted entry is not taken without confirmation" 'grep -q "y is not in the agy model list" "$TMP/out" && cmp -s "$R2/swarm.config.toml" "$R2/orig.toml"'

R=$(new_repo kind)
wiz "$R" "" "" "" "" 2 3 4 y y n || true
check "3a" "changing kind reorders kinds with the choice first" 'seat_block "$R" arch_1 | grep -qx "kinds = \[\"claude\", \"opencode\"\]"'
check "3b" "the new kind's model list is offered (claude family)" 'seat_block "$R" arch_1 | grep -qx "model = \"claude-sonnet-5-5\""'
check "3c" "effort is offered for claude and written" 'seat_block "$R" arch_1 | grep -qx "effort = \"high\""'
check "3d" "the rewritten config still binds" 'bash -c "source \"\$1\"; config_dump_env x \"\$2\"" _ "$ROOT/lib/config.sh" "$R/swarm.config.toml" | grep -q "SEAT_KIND_arch_1=claude"'

R=$(new_repo decline)
wiz "$R" "" 2 "" n "" "" "" "" n || true
check "4a" "declining a seat's recap keeps its current values" 'cmp -s "$R/swarm.config.toml" "$R/orig.toml"'

R=$(new_repo dry)
check "5a" "--dry-run exits 0" '"$ROOT/bin/stampede" models "$R" --dry-run --seat looper=:gemini-4-neon-high:high </dev/null > "$TMP/out" 2>&1'
check "5b" "--dry-run writes nothing" 'cmp -s "$R/swarm.config.toml" "$R/orig.toml"'
check "5c" "--dry-run prints the diff" 'grep -q "^+effort = \"high\"" "$TMP/out"'
check "5d" "--dry-run leaves no staged file" '[[ -z "$(find "$R" -maxdepth 1 -name ".swarm.config.toml.*")" ]]'

R=$(new_repo yes)
check "6a" "--yes writes without reading stdin" '"$ROOT/bin/stampede" models "$R" --yes --seat arch-1=opencode:zai-coding-plan/glm-5.4: </dev/null > "$TMP/out" 2>&1'
check "6b" "--seat accepts the seat name and writes the model" 'seat_block "$R" arch_1 | grep -qx "model = \"zai-coding-plan/glm-5.4\""'
check "6c" "a --yes write keeps comments" 'grep -q "^# the orchestrator seat" "$R/swarm.config.toml"'

R=$(new_repo refuse)
check "7a" "--seat effort on opencode is refused" '! "$ROOT/bin/stampede" models "$R" --yes --seat arch_1=opencode:zai-coding-plan/glm-5.3:high </dev/null'
check "7b" "--seat kind outside the seat's kinds is refused" '! "$ROOT/bin/stampede" models "$R" --yes --seat looper=claude:claude-opus-5-5: </dev/null'
check "7c" "an opencode model the CLI does not list is refused" '! "$ROOT/bin/stampede" models "$R" --yes --seat arch_1=:zai/not-listed: </dev/null'
check "7d" "an unknown effort level is refused" '! "$ROOT/bin/stampede" models "$R" --yes --seat looper=::extreme </dev/null'
check "7e" "refusals write nothing" 'cmp -s "$R/swarm.config.toml" "$R/orig.toml"'
"$ROOT/bin/stampede" models "$R" --dry-run --seat looper=agy:ollama/qwen3:14b:low </dev/null > "$TMP/out" 2>&1 || true
check "7f" "a model id with colons parses (first colon kind, last colon effort)" 'grep -q "^+model = \"ollama/qwen3:14b\" # inline note" "$TMP/out" && grep -q "^+effort = \"low\"" "$TMP/out"'
check "7g" "a directory without swarm.config.toml is refused" 'mkdir -p "$TMP/empty" && ! "$ROOT/bin/stampede" models "$TMP/empty" --yes </dev/null'

R=$(new_repo argv)
"$ROOT/bin/stampede" models "$R" --yes --seat looper=:gemini-4-neon-high:high </dev/null >/dev/null 2>&1 || true
: > "$HERDR_CALLS"
mkdir -p "$TMP/seat-cwd"
bash -c 'source "$1"; eval "$(config_dump_env "" "$2")"; cd "$3"
  providers_start_agent looper agy p1 "$SEAT_MODEL_looper" "$PWD" "$SEAT_EFFORT_looper"' \
  _ "$ROOT/lib/config.sh" "$R/swarm.config.toml" "$TMP/seat-cwd" >/dev/null 2>&1 || true
check "8a" "effort chosen by the wizard reaches herdr agent start argv" \
  'grep -qx "agent start looper --kind agy --pane p1 -- --model gemini-4-neon-high --effort high" "$HERDR_CALLS"'

# MODELS-2: agy reads a model id's effort suffix (-low, -medium, -high, -xhigh) as its
# effort and rejects a different --effort at launch, so the wizard refuses the pair first.
R=$(new_repo suffix)
check "9a" "--seat with a suffix that contradicts EFFORT is refused, even with --yes" \
  '! "$ROOT/bin/stampede" models "$R" --yes --seat looper=agy:gemini-4-neon-low:high </dev/null'
check "9b" "the refusal writes nothing and stages no file" \
  'cmp -s "$R/swarm.config.toml" "$R/orig.toml" && [[ -z "$(find "$R" -maxdepth 1 -name ".swarm.config.toml.*")" ]]'
"$ROOT/bin/stampede" models "$R" --dry-run --seat looper=agy:gemini-4-neon-low:high </dev/null >"$TMP/out" 2>"$TMP/err" || true
check "9c" "the refusal is one line naming the model and the effort" \
  '[[ "$(wc -l < "$TMP/err" | tr -d " ")" == 1 ]] && grep -q "gemini-4-neon-low" "$TMP/err" && grep -qw high "$TMP/err"'
check "9d" "a matching suffix is accepted and written" \
  '"$ROOT/bin/stampede" models "$R" --yes --seat looper=agy:gemini-4-neon-low:low </dev/null > "$TMP/out" 2>&1 && seat_block "$R" looper | grep -qx "effort = \"low\""'
check "9e" "a model with no suffix takes any offered effort" \
  '"$ROOT/bin/stampede" models "$R" --dry-run --seat looper=agy:my-custom-id:high </dev/null > "$TMP/out" 2>&1 && grep -q "^+effort = \"high\"" "$TMP/out"'
check "9f" "an empty EFFORT is accepted with a suffixed model" \
  '"$ROOT/bin/stampede" models "$R" --dry-run --seat looper=agy:gemini-4-neon-high: </dev/null > "$TMP/out" 2>&1 && grep -q "^+model = \"gemini-4-neon-high\"" "$TMP/out"'
check "9g" "an empty MODEL keeps the current id, whose suffix still counts" \
  '! "$ROOT/bin/stampede" models "$R" --dry-run --seat looper=agy::high </dev/null'
ok_all=1
for s in low medium high xhigh; do
  "$ROOT/bin/stampede" models "$R" --dry-run --seat "looper=agy:some-id-$s:$s" </dev/null >/dev/null 2>&1 || ok_all=0
done
desc="every suffix (-low, -medium, -high, -xhigh) is accepted when it matches"
if (( ok_all )); then ok "9h" "$desc"; else bad "9h" "$desc"; fi
ok_all=1
for pair in low:high medium:low high:xhigh xhigh:medium; do
  "$ROOT/bin/stampede" models "$R" --dry-run --seat "looper=agy:some-id-${pair%%:*}:${pair##*:}" </dev/null >/dev/null 2>&1 && ok_all=0
done
desc="every suffix (-low, -medium, -high, -xhigh) is refused when it differs"
if (( ok_all )); then ok "9i" "$desc"; else bad "9i" "$desc"; fi

# MODELS-2: in the wizard the Effort step offers only what the chosen id allows, so a
# listed or typed id can never be written with a conflicting effort.
R=$(new_repo imenu)
wiz "$R" "" 2 4 y "" "" "" y n || true
check "10a" "a listed id with a suffix is not written with a conflicting effort" \
  'seat_block "$R" looper | grep -qx "model = \"gemini-4-neon-high\" # inline note" && ! seat_block "$R" looper | grep -q "^effort = "'
check "10b" "the Effort step says the suffix decides and refuses the other level" \
  'grep -q "gemini-4-neon-high ends in -high" "$TMP/out" && grep -q "not an option: 4" "$TMP/out"'
R=$(new_repo ipick)
wiz "$R" "" 2 2 y "" "" "" y n || true
check "10c" "the suffix itself can be chosen and is written" \
  'seat_block "$R" looper | grep -qx "model = \"gemini-4-neon-high\" # inline note" && seat_block "$R" looper | grep -qx "effort = \"high\""'
R=$(new_repo ienter)
"$ROOT/bin/stampede" models "$R" --yes --seat looper=agy:gemini-4-neon-high:high </dev/null >/dev/null 2>&1
wiz "$R" "" 1 "" y "" "" "" y n || true
check "10d" "Enter drops a current effort that the newly chosen id contradicts" \
  'seat_block "$R" looper | grep -qx "model = \"gemini-4-neon-low\" # inline note" && ! seat_block "$R" looper | grep -q "^effort = "'
R=$(new_repo ityped)
wiz "$R" "" my-typed-id-low y 4 y "" "" "" y n || true
check "10e" "a typed id with a suffix gets the same Effort restriction" \
  'seat_block "$R" looper | grep -q "^model = \"my-typed-id-low\"" && ! seat_block "$R" looper | grep -q "^effort = "'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
(( FAIL == 0 ))
