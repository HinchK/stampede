#!/usr/bin/env bash
# lib/mirror.sh — the policy of `stampede mirror` (MIRROR-1, spec §4).
#
# Sourced by lib/cli/stampede-mirror.sh; never executed directly. The
# wrapper's `set -euo pipefail` is the floor this file assumes. Order of
# work (spec §4.B): tools, read, plan, Herdr.app checks (skipped by
# --dry-run), print the plan, build, verify. A refusal exits 1 from the
# inside, so the mirror is a command and not a library other code
# composes. The shell floor is /bin/bash 3.2: no associative arrays, no
# mapfile, and every external command's exit status is checked.
#
# The herdr workspace is only read (workspace list, tab list, pane list,
# pane layout — nothing else). The only writes anywhere are space.new,
# tab.new, pane.split and hc label in Herdr.app, and no file is written
# in the target repository or in .herdr-swarm/.

MIRROR_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# The read program (spec §4.C): the three herdr answers in, either one
# refusal line or the workspace's tabs and every pane's folder out. Two
# rules live here because jq sees what the shell cannot: a pane's folder
# is foreground_cwd only when it is non-empty — jq's // keeps "" — and
# the panes counted per tab must equal each tab's pane_count, or the
# layout changed while it was read.
# shellcheck disable=SC2016  # jq's $W and $-variables, not this shell's
MIRROR_READ_JQ='
def refuse($m): {refusal: $m};
def folder: if (.foreground_cwd // "") != "" then .foreground_cwd
            else (.cwd // "") end;
.[0].result.workspaces as $wses
| .[1].result.tabs as $tabs
| .[2].result.panes as $panes
| (if ($wses | type) != "array" or ($tabs | type) != "array"
     or ($panes | type) != "array"
   then "herdr answered something I cannot read. Run again." else null end) as $c1
| (if any($panes[]; (.pane_id // "") == "" or (.tab_id // "") == "")
   then "herdr pane list did not name every pane. Run again." else null end) as $c2
| (if any($tabs[]; (.tab_id // "") == "" or (.number // null) == null)
   then "herdr tab list did not name every tab. Run again." else null end) as $c3
| [$wses[] | select(.workspace_id == $W)] as $mine
| (if ($c1 // $c2 // $c3) != null then null
    elif ($mine | length) == 0 then
      (if ($wses | length) == 0
       then "There are no herdr workspaces to mirror."
       else "I do not know workspace \($W). Workspaces that exist: " +
            ([$wses[] | "\(.workspace_id) (\(.label // "unnamed"))"] | join(", ")) +
            ". Mirror one of those."
       end)
    elif ($tabs | length) == 0
    then "Workspace \($W) has no tabs. There is nothing to mirror."
    else null end) as $c4
| (if ($c1 // $c2 // $c3 // $c4) != null then null
    elif any($panes[]; .tab_id as $t
              | any($tabs[]; .tab_id == $t) | not)
    then "A pane sits in a tab that tab list does not name. The layout changed while it was read. Run again."
    else null end) as $c5
| (if ($c1 // $c2 // $c3 // $c4 // $c5) != null then null
    else [$tabs | sort_by(.number)[] as $tab
          | [$panes[] | select(.tab_id == $tab.tab_id)] as $here
          | (if ($here | length) != ($tab.pane_count // -1)
             then "Tab \($tab.label // $tab.tab_id) says \($tab.pane_count // "?") panes but pane list holds \($here | length). The layout changed while it was read. Run again."
             else null end)]
    end) as $c6
| (if ($c1 // $c2 // $c3 // $c4 // $c5) != null then null
    else [$panes[] | folder as $f
          | (if $f == ""
             then "pane \($W):\(.pane_id) has no folder. Go to a folder in that pane and run again."
             elif ($f | startswith("/")) | not
             then "pane \($W):\(.pane_id) has a folder that is not an absolute path: \($f). Go to an absolute folder and run again."
             else null end)]
    end) as $c7
| [$c1, $c2, $c3, $c4, $c5] + ($c6 // []) + ($c7 // [])
| map(select(. != null)) as $bad
| if ($bad | length) > 0 then refuse($bad[0])
  else {ok: {label: ($mine[0].label // ""),
             tabs: [$tabs | sort_by(.number)[] as $tab
                    | [$panes[] | select(.tab_id == $tab.tab_id)] as $here
                    | {label: ($tab.label // ""),
                       count: ($tab.pane_count // 0),
                       panes: [$here[]
                               | {pane: "\($W):\(.pane_id)", folder: folder}]}]}}
  end'

mirror_refuse() { # REASON — one line, nothing created, exit 1
  bad "mirror: $1" >&2
  exit 1
}

mirror_check_tools() {
  local t
  for t in jq herdr herdr-app hc; do
    command -v "$t" > /dev/null 2>&1 \
      || mirror_refuse "$t is not on PATH. Install it and run again."
  done
  [[ -f "$MIRROR_ROOT/mirror_plan.py" ]] \
    || mirror_refuse "lib/mirror_plan.py is missing from $MIRROR_ROOT."
  resolve_python \
    || mirror_refuse "no Python 3.11+ interpreter found. Export PYTHON_BIN and run again."
}

mirror_herdr() { # ARGS... — one read-only herdr call, or a refusal
  local out rc=0
  out=$(herdr "$@") || rc=$?
  if [[ $rc -ne 0 ]]; then
    mirror_refuse "herdr $1 $2 did not answer (exit $rc). Is the herdr server running?"
  fi
  printf '%s' "$out"
}

mirror_read() { # WS — the three lists, checked against each other, then folders
  local ws="$1" wl tl pl verdict ok_json n m i j pane folder
  wl=$(mirror_herdr workspace list)
  tl=$(mirror_herdr tab list --workspace "$ws")
  pl=$(mirror_herdr pane list --workspace "$ws")
  verdict=$(printf '%s\n%s\n%s\n' "$wl" "$tl" "$pl" \
            | jq -c -s --arg W "$ws" "$MIRROR_READ_JQ") \
    || mirror_refuse "the read program itself failed. That is a bug — please report it."
  if [[ "$(printf '%s' "$verdict" | jq -r 'if .refusal then "refused" else "ok" end')" == refused ]]; then
    mirror_refuse "$(printf '%s' "$verdict" | jq -r '.refusal')"
  fi
  ok_json=$(printf '%s' "$verdict" | jq -c '.ok')
  MIRROR_LABEL=$(printf '%s' "$ok_json" | jq -r '.label')
  MIRROR_TABS=$(printf '%s' "$ok_json" | jq -c '.tabs')
  n=$(printf '%s' "$ok_json" | jq '.tabs | length')
  i=0
  while (( i < n )); do
    m=$(printf '%s' "$ok_json" | jq --argjson i "$i" '.tabs[$i].panes | length')
    j=0
    while (( j < m )); do
      pane=$(printf '%s' "$ok_json" | jq -r --argjson i "$i" --argjson j "$j" \
             '.tabs[$i].panes[$j].pane')
      folder=$(printf '%s' "$ok_json" | jq -r --argjson i "$i" --argjson j "$j" \
               '.tabs[$i].panes[$j].folder')
      if [[ ! -d $folder ]]; then
        mirror_refuse "pane $pane's folder does not exist: $folder. Go to a folder that exists and run again."
      fi
      j=$((j + 1))
    done
    i=$((i + 1))
  done
}

mirror_plan_tabs() { # MIRROR_TABS in, the whole plan out (MIRROR_PLAN)
  local tabs_n i tab_label tab_count first layout answer same folders req plan
  MIRROR_PLAN=$(jq -cn --arg space "$MIRROR_LABEL" --arg ws "$MIRROR_WS" \
                '{space: $space, ws: $ws, total: 0, tabs: []}')
  tabs_n=$(printf '%s' "$MIRROR_TABS" | jq 'length')
  i=0
  while (( i < tabs_n )); do
    tab_label=$(printf '%s' "$MIRROR_TABS" | jq -r --argjson i "$i" '.[$i].label')
    tab_count=$(printf '%s' "$MIRROR_TABS" | jq --argjson i "$i" '.[$i].count')
    if (( tab_count == 1 )); then
      plan=$(printf '%s' "$MIRROR_TABS" | jq -c --argjson i "$i" \
             '{label: .[$i].label, count: .[$i].count, root: .[$i].panes[0], splits: []}')
    else
      first=$(printf '%s' "$MIRROR_TABS" | jq -r --argjson i "$i" --arg W "$MIRROR_WS" \
              '.[$i].panes[0].pane | sub("^" + $W + ":"; "")')
      layout=$(mirror_herdr pane layout --pane "$first")
      answer=$(printf '%s' "$layout" | jq -c '.result.layout // empty')
      [[ -n "$answer" ]] \
        || mirror_refuse "herdr pane layout did not answer for tab $tab_label. Run again."
      same=$(printf '%s\n%s\n' "$answer" \
             "$(printf '%s' "$MIRROR_TABS" | jq -c --argjson i "$i" --arg W "$MIRROR_WS" \
               '[.[$i].panes[].pane | sub("^" + $W + ":"; "")]')" \
             | jq -s '(.[0].panes | map(.pane_id) | sort) == (.[1] | sort)')
      [[ "$same" == true ]] \
        || mirror_refuse "The layout of tab $tab_label disagrees with pane list. The layout changed while it was read. Run again."
      folders=$(printf '%s' "$MIRROR_TABS" | jq -c --argjson i "$i" --arg W "$MIRROR_WS" \
                '.[$i].panes | map({(.pane | sub("^" + $W + ":"; "")): .folder}) | add // {}')
      req=$(jq -cn --argjson L "$answer" --argjson F "$folders" '{layout: $L, folders: $F}')
      plan=$(printf '%s' "$req" | "$PYTHON_BIN" "$MIRROR_ROOT/mirror_plan.py" 2>&1) \
        || mirror_refuse "tab $tab_label: $plan"
      plan=$(printf '%s' "$plan" | jq -c --arg W "$MIRROR_WS" '
        def pfx: $W + ":" + .;
        walk(if type == "object"
             then (if has("pane") then .pane |= pfx else . end)
                  | (if has("base") then .base |= pfx else . end)
             else . end)')
      plan=$(jq -cn --argjson t "$plan" --arg l "$tab_label" --argjson c "$tab_count" \
             '$t + {label: $l, count: $c}')
    fi
    MIRROR_PLAN=$(printf '%s' "$MIRROR_PLAN" | jq -c --argjson t "$plan" \
                  '.tabs += [$t] | .total += $t.count')
    i=$((i + 1))
  done
}

mirror_check_app() { # WS — E.1: Herdr.app is there, and no mirror of WS is
  herdr-app status > /dev/null 2>&1 \
    || mirror_refuse "Herdr.app has no open window — open it and run again."
  hc ls --json > /dev/null 2>&1 \
    || mirror_refuse "herdr-app's core did not answer (hc ls). Open Herdr.app and run again."
  local n rc=0
  n=$(hc ls --label "stampede.mirror.ws=$MIRROR_WS" --json \
      | jq 'if (.terminals | type) == "array" then .terminals | length
            else error("unreadable") end') || rc=$?
  if [[ $rc -ne 0 ]]; then
    mirror_refuse "hc ls did not answer readably. Run again."
  fi
  if [[ "$n" != 0 ]]; then
    mirror_refuse "workspace $MIRROR_WS is already mirrored: $n live terminal(s) carry stampede.mirror.ws=$MIRROR_WS. Close that space in Herdr.app first (herdr-app do space.close --id <space id> --confirmed true)."
  fi
}

mirror_print_plan() { # the plan, always before anything is created (spec F.1)
  printf '%s' "$MIRROR_PLAN" | jq -r '
    def pad($s; $n): (($s // "") | if . == "" then "(unnamed)" else . end) as $x
      | ($x + (" " * $n))[0:$n];
    "▸ Mirror herdr \(.ws) → Herdr.app",
    "  space  \(pad(.space; 18))(from \(.ws))",
    (.tabs[]
     | "  tab    \(pad(.label; 18))\(.count) pane\(if .count == 1 then "" else "s" end)",
       "    root   \(pad(.root.pane; 10))\(.root.folder)",
       (.splits[]
        | "    split  \(pad(.base; 10))\(.direction) → \(pad(.pane; 10))\(.folder)"))'
}

# ── the build ──────────────────────────────────────────────────────────────

_mirror_close_hint() { # the one command that undoes a mirror — printed, never run
  printf '    herdr-app do space.close --id %s --confirmed true\n' "$MIRROR_SPACE_ID"
}

_mirror_on_exit() { # a failure the code did not name still exits 1, with the hint
  local rc=$?
  if [[ -n "${MIRROR_SPACE_ID:-}" && $rc -ne 0 && $rc -ne 1 ]]; then
    bad "mirror: the run ended unexpectedly (exit $rc) after the space was created." >&2
    _mirror_close_hint >&2
    exit 1
  fi
}

mirror_do() { # ARGS... — one creating herdr-app command; an error object fails the run
  local out rc=0 err
  out=$(herdr-app "$@") || rc=$?
  if [[ $rc -ne 0 ]]; then
    mirror_build_fail "herdr-app $2 exited $rc."
  fi
  if ! err=$(printf '%s' "$out" | jq -r '.error.message // empty' 2>/dev/null); then
    mirror_build_fail "herdr-app $2 did not answer readably."
  fi
  if [[ -n "$err" ]]; then
    mirror_build_fail "herdr-app $2 answered an error: $err"
  fi
  printf '%s' "$out"
}

mirror_copy() { # COPIES PANE TERMINAL TAB [APP_PANE] — the map, plus one entry
  local copies="${1:-}"
  [[ -n "$copies" ]] || copies='[]'
  printf '%s' "$copies" | jq -c --arg p "$2" --arg t "$4" --arg T "$3" \
    --arg a "${5:-}" '. + [{pane: $p, terminal: $T, tab: $t, app_pane: $a}]'
}

mirror_label() { # TERMINAL PANE — both labels, at once (review finding 1)
  local term="$1" pane="$2" rc=0
  hc label "$term" "stampede.mirror.ws=$MIRROR_WS" "stampede.mirror.pane=$pane" \
    > /dev/null || rc=$?
  if [[ $rc -ne 0 ]]; then
    mirror_build_fail "hc label $term exited $rc. The labels are the record."
  fi
}

mirror_build_fail() { # REASON — after the first write: count, close command, exit 1
  local created=0
  created=$(printf '%s' "${MIRROR_COPY:-[]}" | jq 'length')
  bad "mirror: $1" >&2
  bad "mirror: the run stopped after $created of $MIRROR_TOTAL panes, in space $MIRROR_SPACE_NAME ($MIRROR_SPACE_ID)." >&2
  bad 'mirror: the next run is refused until it is closed. Close it with:' >&2
  _mirror_close_hint >&2
  exit 1
}

mirror_build() { # spec §4.E.2: space, tabs, splits, labels — in that order
  local tabs_n i tab_label root_folder root_pane out term first_term listing shell
  local dir base pane folder app_pane json new_term new_pane split_n j
  MIRROR_SPACE_ID=""
  MIRROR_SPACE_NAME="$MIRROR_LABEL"
  MIRROR_COPY=""
  MIRROR_TOTAL=$(printf '%s' "$MIRROR_PLAN" | jq '.total')
  trap '_mirror_on_exit' EXIT

  # 1-2: the space with the first tab (the lowest number), labelled at once.
  # An empty name is omitted: Herdr names the space after its first
  # terminal's folder and the tab by its position, which number order keeps.
  tabs_n=$(printf '%s' "$MIRROR_PLAN" | jq '.tabs | length')
  tab_label=$(printf '%s' "$MIRROR_PLAN" | jq -r '.tabs[0].label')
  root_folder=$(printf '%s' "$MIRROR_PLAN" | jq -r '.tabs[0].root.folder')
  root_pane=$(printf '%s' "$MIRROR_PLAN" | jq -r '.tabs[0].root.pane')
  if [[ -n "$MIRROR_SPACE_NAME" ]]; then
    out=$(mirror_do 'do' space.new --name "$MIRROR_SPACE_NAME" \
                    --folder "$root_folder" --tab "$tab_label" --focus false)
  else
    out=$(mirror_do 'do' space.new --folder "$root_folder" \
                    --tab "$tab_label" --focus false)
  fi
  MIRROR_SPACE_ID=$(printf '%s' "$out" | jq -r '.space')
  term=$(printf '%s' "$out" | jq -r '.terminal')
  first_term="$term"
  mirror_label "$term" "$root_pane"
  MIRROR_COPY=$(mirror_copy "$MIRROR_COPY" "$root_pane" "$term" "$tab_label")

  # 3: every further tab, in number order, labelled at once
  i=1
  while (( i < tabs_n )); do
    tab_label=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" '.tabs[$i].label')
    root_folder=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" '.tabs[$i].root.folder')
    root_pane=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" '.tabs[$i].root.pane')
    if [[ -n "$tab_label" ]]; then
      out=$(mirror_do 'do' tab.new --space "$MIRROR_SPACE_ID" \
                      --name "$tab_label" --folder "$root_folder" --focus false)
    else
      out=$(mirror_do 'do' tab.new --space "$MIRROR_SPACE_ID" \
                      --folder "$root_folder" --focus false)
    fi
    term=$(printf '%s' "$out" | jq -r '.terminal')
    mirror_label "$term" "$root_pane"
    MIRROR_COPY=$(mirror_copy "$MIRROR_COPY" "$root_pane" "$term" "$tab_label")
    i=$((i + 1))
  done

  # 4: one ls gives each root's pane; one get gives the app's own shell argv
  listing=$(herdr-app ls) || mirror_build_fail "herdr-app ls exited with no answer."
  shell=$(hc get "$first_term" --json | jq -c '.argv')
  if [[ -z "$shell" || "$shell" == "[]" ]]; then
    mirror_build_fail "the app's shell argv came back empty. The wrapper needs a shell to exec."
  fi
  MIRROR_COPY=$(printf '%s\n%s\n' "$MIRROR_COPY" "$listing" | jq -s -c '
    .[0] as $c | .[1] as $ls
    | [($ls.spaces[].tabs[].panes[]) | {terminal: .terminal, app_pane: .id}] as $m
    | [$c[] | . as $e
       | ($m | map(select(.terminal == $e.terminal)) | .[0].app_pane // "") as $a
       | $e + {app_pane: $a}]')
  if printf '%s' "$MIRROR_COPY" | jq -e '.[] | select(.app_pane == "")' > /dev/null; then
    mirror_build_fail "a created terminal is missing from herdr-app ls. Close the space and run again."
  fi

  # 5: the splits, replanned order, each labelled at once
  i=0
  while (( i < tabs_n )); do
    tab_label=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" '.tabs[$i].label')
    split_n=$(printf '%s' "$MIRROR_PLAN" | jq --argjson i "$i" '.tabs[$i].splits | length')
    j=0
    while (( j < split_n )); do
      dir=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" --argjson j "$j" \
            '.tabs[$i].splits[$j].direction')
      base=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" --argjson j "$j" \
             '.tabs[$i].splits[$j].base')
      pane=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" --argjson j "$j" \
             '.tabs[$i].splits[$j].pane')
      folder=$(printf '%s' "$MIRROR_PLAN" | jq -r --argjson i "$i" --argjson j "$j" \
               '.tabs[$i].splits[$j].folder')
      app_pane=$(printf '%s' "$MIRROR_COPY" | jq -r --arg p "$base" \
                 '.[] | select(.pane == $p) | .app_pane')
      json=$(jq -cn --arg d "$dir" --arg P "$app_pane" --arg f "$folder" \
             --argjson s "$shell" \
             '{direction: $d, pane: $P,
               argv: (["/bin/sh", "-c", "cd -- \"$1\" && shift && exec \"$@\"",
                       "sh", $f] + $s)}')
      out=$(mirror_do 'do' pane.split "$json")
      new_term=$(printf '%s' "$out" | jq -r '.terminal')
      new_pane=$(printf '%s' "$out" | jq -r '.pane')
      mirror_label "$new_term" "$pane"
      MIRROR_COPY=$(mirror_copy "$MIRROR_COPY" "$pane" "$new_term" "$tab_label" "$new_pane")
      j=$((j + 1))
    done
    i=$((i + 1))
  done
}

mirror_verify() { # spec §4.F.2: one live labelled terminal per source pane
  local total rc=0 n pane term tab k
  total=$(hc ls --label "stampede.mirror.ws=$MIRROR_WS" --json \
          | jq 'if (.terminals | type) == "array" then .terminals | length
                else error("unreadable") end') || rc=$?
  if [[ $rc -ne 0 ]]; then
    mirror_build_fail "hc ls did not answer readably during verification."
  fi
  if [[ "$total" != "$MIRROR_TOTAL" ]]; then
    mirror_build_fail "verification found $total live terminals for workspace $MIRROR_WS: $MIRROR_TOTAL expected."
  fi
  n=0
  while (( n < MIRROR_TOTAL )); do
    pane=$(printf '%s' "$MIRROR_COPY" | jq -r --argjson n "$n" '.[$n].pane')
    term=$(printf '%s' "$MIRROR_COPY" | jq -r --argjson n "$n" '.[$n].terminal')
    tab=$(printf '%s' "$MIRROR_COPY" | jq -r --argjson n "$n" '.[$n].tab')
    k=$(hc ls --label "stampede.mirror.ws=$MIRROR_WS" \
                  --label "stampede.mirror.pane=$pane" --json \
        | jq 'if (.terminals | type) == "array" then .terminals | length
              else error("unreadable") end') || rc=$?
    if [[ $rc -ne 0 ]]; then
      mirror_build_fail "hc ls did not answer readably during verification."
    fi
    if [[ "$k" != 1 ]]; then
      mirror_build_fail "verification found $k live terminals for pane $pane (1 expected)."
    fi
    good "✓ $pane → $term   $MIRROR_SPACE_NAME / $tab"
    n=$((n + 1))
  done
  good "mirrored $MIRROR_TOTAL panes into space $MIRROR_SPACE_NAME ($MIRROR_SPACE_ID)"
}

# ── the command ────────────────────────────────────────────────────────────

mirror_run() { # WS DRY(0|1) — the whole command, in the spec's order of work
  MIRROR_WS="$1"
  local dry="$2"
  # shellcheck disable=SC1091  # console helpers, dynamically resolved sibling
  source "$MIRROR_ROOT/common.sh"
  # shellcheck disable=SC1091  # tomllib-capable interpreter resolver (DOG-1)
  source "$MIRROR_ROOT/pyenv.sh"
  mirror_check_tools
  mirror_read "$MIRROR_WS"
  mirror_plan_tabs
  if [[ "$dry" == 1 ]]; then
    mirror_print_plan
    note 'dry run: nothing was created, and Herdr.app was not checked.'
    return 0
  fi
  mirror_check_app
  mirror_print_plan
  mirror_build
  mirror_verify
  return 0
}
