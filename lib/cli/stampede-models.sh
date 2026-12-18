#!/usr/bin/env bash
# stampede models — per-seat kind/model/effort wizard over swarm.config.toml.

_models_usage() {
  cat <<'EOF'
Usage: stampede models [dir] [--seat SEAT=KIND:MODEL:EFFORT]... [--yes] [--dry-run] [--up]

Walks every enabled seat: type (kind), model (live from the CLI), effort.
Enter keeps the current value everywhere; the file is edited in place.

  --seat S=K:M:E  Set seat S (key or name) without prompting. Empty K or M
                  keeps the current one; empty E omits the effort flag.
                  For agy, an id ending in -low, -medium, -high or -xhigh
                  fixes the effort: E must match it or be empty.
  --yes           No prompts: apply --seat values and write.
  --dry-run       Print the diff; write nothing.
  --up            After writing, run stampede up on the same directory.
EOF
}

_models_menu() { # DEFAULT FREE PROMPT — over MENU_VALUES/MENU_LABELS; FREE=1 takes typed ids
  local def="$1" free="$2" prompt="$3" i in mark
  for (( i = 0; i < ${#MENU_VALUES[@]}; i++ )); do
    mark=""
    [[ "${MENU_VALUES[i]}" == "$def" ]] && mark=" ${GREEN}← Enter${RESET}"
    printf '    %s%2d)%s %s%s\n' "$BLUE" $((i + 1)) "$RESET" "${MENU_LABELS[i]}" "$mark"
  done
  printf '  %s%s%s %s[Enter keeps %s]%s ' "$BOLD" "$prompt" "$RESET" "$DIM" "${def:-default}" "$RESET"
  read -r in || true
  printf '\n'
  if [[ -z "$in" ]]; then
    MENU_PICK="$def"
  elif [[ "$in" =~ ^[0-9]+$ ]] && (( in >= 1 && in <= ${#MENU_VALUES[@]} )); then
    MENU_PICK="${MENU_VALUES[in - 1]}"
  elif (( free )) && [[ "$in" != *[[:space:]]* ]]; then
    MENU_PICK="$in"
  else
    warn "not an option: $in — keeping ${def:-default}"
    MENU_PICK="$def"
  fi
}

_models_in() {
  local w
  for w in $2; do [[ "$w" == "$1" ]] && return 0; done
  return 1
}

# agy takes the effort from a model id's suffix and rejects a different --effort at
# launch (MODELS-2). Prints the effort suffix an id ends in, if any.
_models_effort_suffix() { # MODEL
  case "$1" in
    *-low) printf 'low\n' ;;
    *-medium) printf 'medium\n' ;;
    *-high) printf 'high\n' ;;
    *-xhigh) printf 'xhigh\n' ;;
  esac
  return 0
}

_models_seat_stage() {
  local i="$1" k probe def tier listed effort_levels suffix
  local cur_kind="${S_KINDS[i]%% *}" cur_model="${S_MODEL[i]}" cur_effort="${S_EFFORT[i]}"
  local new_kind new_model new_effort
  local -a models=() tiers=()
  stage "Seat ${S_KEY[i]} (${S_NAME[i]})"
  say "Role: ${S_ROLE[i]:-—}"
  note "Now: ${cur_kind} · ${cur_model} · effort ${cur_effort:-default}"

  printf '\n  %s1. Type%s\n' "$BOLD" "$RESET"
  MENU_VALUES=(); MENU_LABELS=()
  for k in ${S_KINDS[i]}; do
    probe=$(providers_kind_probe "$k")
    if [[ "${probe%% *}" == ok ]]; then
      MENU_VALUES+=("$k"); MENU_LABELS+=("$k  ${DIM}${probe#ok * }${RESET}")
    else
      note "$k is not installed — not offered"
    fi
  done
  if (( ${#MENU_VALUES[@]} == 0 )); then
    warn "no kind this seat allows is installed; keeping ${cur_kind}"
    new_kind="$cur_kind"
  elif (( ${#MENU_VALUES[@]} == 1 )); then
    new_kind="${MENU_VALUES[0]}"
    note "${new_kind} — the only installed kind this seat allows (kinds: ${S_KINDS[i]})"
  else
    def="$cur_kind"
    _models_in "$def" "${MENU_VALUES[*]}" || def="${MENU_VALUES[0]}"
    _models_menu "$def" 0 "Type:"
    new_kind="$MENU_PICK"
  fi

  printf '\n  %s2. Model%s %s(%s)%s\n' "$BOLD" "$RESET" "$DIM" "$new_kind" "$RESET"
  listed=$(providers_list_models "$new_kind")
  while IFS= read -r k; do [[ -n "$k" ]] && models+=("$k"); done <<<"$listed"
  def=""
  [[ "$new_kind" == "$cur_kind" ]] && def="$cur_model"
  if [[ -n "$def" ]] && ! _models_in "$def" "$listed"; then
    models=("$def" ${models[@]+"${models[@]}"})
  fi
  [[ -n "$def" ]] || def="${models[0]:-auto}"
  MENU_VALUES=(); MENU_LABELS=()
  if (( ${#models[@]} )); then
    while IFS= read -r tier; do tiers+=("$tier"); done < <("$PYTHON_BIN" "$MODELS_ROOT/lib/seat_models.py" tiers "${models[@]}")
    for (( k = 0; k < ${#models[@]}; k++ )); do
      MENU_VALUES+=("${models[k]}")
      MENU_LABELS+=("${models[k]}  ${DIM}${tiers[k]:-unknown} cost$(_models_in "${models[k]}" "$listed" || printf ', not listed')${RESET}")
    done
  else
    note "${new_kind} listed no models — type an id"
  fi
  note "A number picks; any other text is taken as a model id."
  _models_menu "$def" 1 "Model:"
  new_model="$MENU_PICK"
  # A typo or stray answer would otherwise be written as the model id.
  if [[ "$new_model" != "$def" && -n "$listed" ]] && ! _models_in "$new_model" "$listed"; then
    if ! confirm "${new_model} is not in the ${new_kind} model list — use it anyway?"; then
      note "keeping ${def}"
      new_model="$def"
    fi
  fi

  printf '\n  %s3. Effort%s\n' "$BOLD" "$RESET"
  # MODELS-2: an agy id with an effort suffix fixes the effort, so only default and
  # that level are offered; any other answer falls back to default (no flag).
  suffix=$(_models_effort_suffix "$new_model")
  if [[ "$new_kind" == agy && -n "$suffix" ]]; then
    note "${new_model} ends in -${suffix} — agy takes the effort from the id, so only default and ${suffix} are offered"
    effort_levels="$suffix"
  else
    effort_levels=$(providers_effort_levels "$new_kind") || effort_levels=""
  fi
  if [[ -n "$effort_levels" ]]; then
    MENU_VALUES=(""); MENU_LABELS=("default  ${DIM}(no flag)${RESET}")
    for k in $effort_levels; do MENU_VALUES+=("$k"); MENU_LABELS+=("$k"); done
    def="$cur_effort"
    _models_in "$def" "$effort_levels" || def=""
    _models_menu "$def" 0 "Effort:"
    new_effort="$MENU_PICK"
  else
    note "${new_kind} has no effort flag — effort is omitted for this seat"
    new_effort=""
  fi

  printf '\n'
  say "${BOLD}→ ${new_kind} · ${new_model} · effort ${new_effort:-default}${RESET}"
  if confirm "Use this for ${S_KEY[i]}?"; then
    N_KIND[i]="$new_kind"; N_MODEL[i]="$new_model"; N_EFFORT[i]="$new_effort"
  else
    note "kept the current values for ${S_KEY[i]}"
  fi
}

_models_apply_spec() {
  local spec="$1" seat val kind rest model effort i found="" suffix
  [[ "$spec" == *=*:*:* ]] || { printf 'stampede models: --seat wants SEAT=KIND:MODEL:EFFORT, got %s\n' "$spec" >&2; return 1; }
  seat="${spec%%=*}"; val="${spec#*=}"
  kind="${val%%:*}"; rest="${val#*:}"
  effort="${rest##*:}"; model="${rest%:*}"
  for (( i = 0; i < ${#S_KEY[@]}; i++ )); do
    [[ "${S_KEY[i]}" == "$seat" || "${S_NAME[i]}" == "$seat" ]] && found="$i"
  done
  [[ -n "$found" ]] || { printf 'stampede models: no enabled seat %s\n' "$seat" >&2; return 1; }
  [[ -n "$kind" ]] || kind="${N_KIND[found]}"
  if [[ -z "$model" ]]; then
    [[ "$kind" == "${N_KIND[found]}" ]] || { printf 'stampede models: %s changes kind to %s — name a model\n' "$seat" "$kind" >&2; return 1; }
    model="${N_MODEL[found]}"
  fi
  if [[ -n "$effort" ]] && ! _models_in "$effort" "$(providers_effort_levels "$kind" || true)"; then
    printf 'stampede models: effort %s is not offered for %s (%s)\n' "$effort" "$kind" \
      "$(providers_effort_levels "$kind" || printf 'no effort flag')" >&2
    return 1
  fi
  suffix=$(_models_effort_suffix "$model")
  if [[ "$kind" == agy && -n "$effort" && -n "$suffix" && "$suffix" != "$effort" ]]; then
    printf 'stampede models: agy takes the effort from the -%s suffix of %s, which contradicts effort %s — use %s, leave the effort empty, or choose an id without a suffix\n' \
      "$suffix" "$model" "$effort" "$suffix" >&2
    return 1
  fi
  N_KIND[found]="$kind"; N_MODEL[found]="$model"; N_EFFORT[found]="$effort"
}

stampede_cmd_models() {
  local dir="" yes=0 dry=0 up=0 interactive config rows staged i rc
  local key name kinds model effort role
  local -a specs=() edits=()
  while (( $# )); do
    case "$1" in
      --seat) [[ $# -ge 2 ]] || { _models_usage >&2; return 2; }; specs+=("$2"); shift ;;
      --seat=*) specs+=("${1#--seat=}") ;;
      -y|--yes) yes=1 ;;
      --dry-run) dry=1 ;;
      --up) up=1 ;;
      -h|--help) _models_usage; return 0 ;;
      -*) printf 'stampede models: unknown option %s\n' "$1" >&2; _models_usage >&2; return 2 ;;
      *) [[ -z "$dir" ]] || { printf 'stampede models: one directory only\n' >&2; return 2; }; dir="$1" ;;
    esac
    shift
  done
  MODELS_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
  # shellcheck source=/dev/null
  source "$MODELS_ROOT/lib/config.sh"
  # shellcheck source=/dev/null
  source "$MODELS_ROOT/lib/wizard.sh"
  resolve_timeout >/dev/null 2>&1 || true
  dir=$(cd "${dir:-$PWD}" 2>/dev/null && pwd) || { printf 'stampede models: no such directory\n' >&2; return 1; }
  config="$dir/swarm.config.toml"
  [[ -f "$config" ]] || { printf 'stampede models: no swarm.config.toml in %s — run stampede setup first\n' "$dir" >&2; return 1; }
  rows=$("$PYTHON_BIN" "$MODELS_ROOT/lib/seat_models.py" show "$config") || return 1
  [[ -n "$rows" ]] || { printf 'stampede models: %s has no enabled seats\n' "$config" >&2; return 1; }

  S_KEY=(); S_NAME=(); S_KINDS=(); S_MODEL=(); S_EFFORT=(); S_ROLE=(); N_KIND=(); N_MODEL=(); N_EFFORT=()
  while IFS='|' read -r key name kinds model effort role; do
    S_KEY+=("$key"); S_NAME+=("$name"); S_KINDS+=("$kinds"); S_MODEL+=("$model")
    S_EFFORT+=("$effort"); S_ROLE+=("$role")
    N_KIND+=("${kinds%% *}"); N_MODEL+=("$model"); N_EFFORT+=("$effort")
  done <<<"$rows"

  interactive=1
  (( yes || ${#specs[@]} )) && interactive=0
  for (( i = 0; i < ${#specs[@]}; i++ )); do _models_apply_spec "${specs[i]}" || return 1; done

  if (( interactive )); then
    # shellcheck disable=SC2034  # read by stage() in lib/wizard.sh
    TOTAL_STAGES=$(( ${#S_KEY[@]} + 1 ))
    _clear
    printf '\n%s%s  stampede models%s  %s%s%s\n\n' "$BOLD" "$BLUE" "$RESET" "$DIM" "$config" "$RESET"
    say "One stage per enabled seat (${#S_KEY[@]}), then a review: type, model, effort."
    note "Enter keeps the current value everywhere. Ctrl-C leaves without writing."
    pause "Press Enter to start"
    for (( i = 0; i < ${#S_KEY[@]}; i++ )); do _models_seat_stage "$i"; done
    stage "Review and write"
  fi

  for (( i = 0; i < ${#S_KEY[@]}; i++ )); do
    edits+=("${S_KEY[i]}"$'\t'"${N_KIND[i]}"$'\t'"${N_MODEL[i]}"$'\t'"${N_EFFORT[i]}")
  done
  staged=$(mktemp "$dir/.swarm.config.toml.XXXXXX") || return 1
  rc=0
  _models_review_write "$config" "$staged" "$dir" "$dry" "$yes" "${edits[@]}" || rc=$?
  rm -f "$staged"
  (( rc == 0 && ! dry )) || return "$rc"
  if (( up )) || { (( interactive )) && confirm "Start the herd now (stampede up ${dir})?"; }; then
    "$MODELS_ROOT/bin/stampede" up "$dir"
    return $?
  fi
  note "Start later: stampede up ${dir}"
}

_models_review_write() { # CONFIG STAGED DIR DRY YES EDIT...
  local config="$1" staged="$2" dir="$3" dry="$4" yes="$5" out rc=0
  shift 5
  "$PYTHON_BIN" "$MODELS_ROOT/lib/seat_models.py" edit "$config" "$staged" "$@" || return 1
  config_plan_preview "$(config_project_slug "$staged" "$(basename "$dir")")" "$staged" | grep '^|'
  printf '\n'
  if cmp -s "$config" "$staged"; then
    say "no changes — ${config} already matches"
  else
    diff -u "$config" "$staged" | sed "1s|.*|--- ${config}|; 2s|.*|+++ ${config} (proposed)|" || true
    if ! out=$(config_dump_env "" "$staged" 2>&1 >/dev/null); then
      printf 'stampede models: proposed config is invalid, nothing written:\n%s\n' "$out" >&2
      return 1
    fi
    out=$(providers_check_opencode_models "$staged" 2>&1) || rc=$?
    if (( rc )); then
      printf 'stampede models: opencode does not list a chosen model, nothing written:\n%s\n' "$out" >&2
      return 1
    fi
    if (( dry )); then
      note "--dry-run: nothing written"
      return 0
    fi
    if (( ! yes )) && ! confirm "Write these changes to ${config}?"; then
      note "nothing written"
      return 0
    fi
    mv "$staged" "$config"
    finish
    printf '  %s✓ wrote%s %s\n' "$GREEN" "$RESET" "$config"
  fi
}
