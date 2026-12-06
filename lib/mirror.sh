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
}
