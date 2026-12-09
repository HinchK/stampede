#!/usr/bin/env bash
# tests/test_mirror.sh — MIRROR-1 acceptance suite (spec §5): planner cases
# 1-8 and end-to-end cases 1-10, on the shared fake herdr (tests/lib/
# fake_herdr.py) and a fake Herdr.app and core (tests/lib/fake_herdr_app.py).
# The suite never reaches a real herdr, Herdr.app or core.
set -u

# shellcheck disable=SC1091  # shared abort sentinel (VERDICT-4)
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers/suite-guard.sh"
SUITE_DONE=0

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PASS=0
FAIL=0

ok()  { printf '  ✓ %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  ✗ %s\n' "$1"; FAIL=$((FAIL + 1)); }
assert_rc() { # WANT LABEL GOT
  if [[ "$3" == "$1" ]]; then ok "$2"; else bad "$2 (want rc=$1, got rc=$3)"; fi
}
has()   { printf '%s' "$1" | grep -qF -- "$2"; }
lacks() { ! printf '%s' "$1" | grep -qF -- "$2"; }
count_is() { # WANT LABEL GOT
  if [[ "$3" == "$1" ]]; then ok "$2"; else bad "$2 (want $1, got ${3:-none})"; fi
}

# Interpreters resolve with the full PATH first; the cells then run narrowed,
# the way tests/test_cli_doctor.sh narrows itself.
PY=$(cd "$ROOT" && bash lib/pyenv.sh) || PY=""
REAL_JQ=${MIRROR_TEST_JQ:-$(command -v jq)}
SCRATCH=$(mktemp -d /tmp/test-mirror.XXXXXX)
trap 'suite_guard_wrap rm -rf "$SCRATCH"' EXIT
mkdir -p "$SCRATCH/bin"
printf '#!/bin/bash\nexec "%s" "$@"\n' "$REAL_JQ" > "$SCRATCH/bin/jq"
chmod +x "$SCRATCH/bin/jq"
# One program behind the herdr-app and hc shims (tests/lib/fake_herdr_app.py),
# and the shared fake herdr behind its shim, the way the seat suites run it.
for tool in herdr-app hc; do
  printf '#!/bin/bash\nexec "%s" "%s/tests/lib/fake_herdr_app.py" %s "$@"\n' \
    "$PY" "$ROOT" "$tool" > "$SCRATCH/bin/$tool"
  chmod +x "$SCRATCH/bin/$tool"
done
printf '#!/bin/bash\nexec "%s" "%s/tests/lib/fake_herdr.py" "$@"\n' \
  "$PY" "$ROOT" > "$SCRATCH/bin/herdr"
chmod +x "$SCRATCH/bin/herdr"
export PATH="$SCRATCH/bin:/usr/bin:/bin"
export PYTHON_BIN="$PY"
export SCRATCH REPO

export FAKE_HERDR_STATE="$SCRATCH/herdr-state.json"
export FAKE_HERDR_LOG="$SCRATCH/herdr-log.jsonl"
export FAKE_APP_STATE="$SCRATCH/app-state.json"
export FAKE_APP_LOG="$SCRATCH/app-log.jsonl"
unset FAKE_APP_WINDOW_CLOSED FAKE_APP_FAIL FAKE_APP_DIE_ON_LABEL \
      FAKE_APP_LABEL_DUP FAKE_APP_LS_HIDE_NEWEST FAKE_APP_SHELL_ARGV 2>/dev/null || true

REPO="$SCRATCH/repo"

# seed.py — write the fake herdr's state for one world variant. Folders are
# real directories under $REPO, because the mirror checks they exist.
cat > "$SCRATCH/seed.py" <<'PY'
#!/usr/bin/env python3
"""seed.py VARIANT REPO — seed $FAKE_HERDR_STATE (MIRROR-1, spec §4.C).

The base world: workspace w2C "stampede", three tabs — herd (4 panes,
2×2), ops (2 panes, one split right), logs (1 pane) — the shape spec F.1
prints. Variants change one thing each."""
import json
import os
import sys
from pathlib import Path

variant, repo = sys.argv[1], sys.argv[2]
R = {'x': 0, 'y': 0, 'width': 120, 'height': 25}


def rect(x, y, w, h):
    return {'x': x, 'y': y, 'width': w, 'height': h}


folders = {
    'w2C:p1': repo, 'w2C:p2': repo + '/.herdr-swarm/worktrees/arch-1',
    'w2C:p3': repo + '/.herdr-swarm/worktrees/arch-2', 'w2C:p4': repo,
    'w2C:p5': repo, 'w2C:p6': repo + '/.herdr-swarm/worktrees/helper', 'w2C:p7': repo,
}
tabs = [{'tab_id': 't1', 'number': 1, 'label': 'herd', 'pane_count': 4},
        {'tab_id': 't2', 'number': 2, 'label': 'ops', 'pane_count': 2},
        {'tab_id': 't3', 'number': 3, 'label': 'logs', 'pane_count': 1}]
panes = [{'pane_id': p, 'tab_id': 't1' if p in ('w2C:p1', 'w2C:p2', 'w2C:p3', 'w2C:p4')
          else 't2' if p in ('w2C:p5', 'w2C:p6') else 't3',
          'foreground_cwd': folders[p], 'cwd': folders[p]}
         for p in ('w2C:p1', 'w2C:p2', 'w2C:p3', 'w2C:p4', 'w2C:p5', 'w2C:p6', 'w2C:p7')]
layout_t1 = {'workspace_id': 'w2C', 'tab_id': 't1', 'zoomed': False, 'area': R,
             'focused_pane_id': 'w2C:p1',
             'panes': [{'pane_id': 'w2C:p1', 'focused': True, 'rect': rect(0, 0, 59, 12)},
                       {'pane_id': 'w2C:p4', 'focused': False, 'rect': rect(0, 13, 59, 12)},
                       {'pane_id': 'w2C:p2', 'focused': False, 'rect': rect(60, 0, 59, 12)},
                       {'pane_id': 'w2C:p3', 'focused': False, 'rect': rect(60, 13, 59, 12)}],
             'splits': [{'id': 's1', 'direction': 'right', 'ratio': 0.5, 'rect': R},
                        {'id': 's2', 'direction': 'down', 'ratio': 0.5, 'rect': rect(0, 0, 60, 25)},
                        {'id': 's3', 'direction': 'down', 'ratio': 0.5, 'rect': rect(60, 0, 60, 25)}]}
layout_t2 = {'workspace_id': 'w2C', 'tab_id': 't2', 'zoomed': False, 'area': dict(R),
             'focused_pane_id': 'w2C:p5',
             'panes': [{'pane_id': 'w2C:p5', 'focused': True, 'rect': rect(0, 0, 65, 24)},
                       {'pane_id': 'w2C:p6', 'focused': False, 'rect': rect(66, 0, 53, 24)}],
             'splits': [{'id': 's1', 'direction': 'right', 'ratio': 0.55, 'rect': dict(R)}]}
layouts = {'t1': layout_t1, 't2': layout_t2}
workspaces = [{'workspace_id': 'w2C', 'label': 'stampede'}]

if variant == 'no-tabs':
    tabs, panes, layouts = [], [], {}
elif variant == 'no-folder':
    panes[2]['foreground_cwd'] = ''
    panes[2]['cwd'] = ''
    folders['w2C:p3'] = ''
elif variant == 'missing-folder':
    folders['w2C:p2'] = repo + '/not-there'
    panes[1]['foreground_cwd'] = folders['w2C:p2']
    panes[1]['cwd'] = folders['w2C:p2']
elif variant == 'count-off':
    tabs[0]['pane_count'] = 5
elif variant == 'layout-off':
    layout_t1['panes'] = [p for p in layout_t1['panes'] if p['pane_id'] != 'w2C:p4']
    layout_t1['panes'].append({'pane_id': 'p9', 'focused': False,
                               'rect': rect(0, 13, 59, 12)})
elif variant == 'malformed':
    layout_t1['panes'][1]['rect'] = rect(0, 14, 59, 11)
elif variant == 'odd':
    folders['w2C:p2'] = repo + "/odd -kasey's corner"
    panes[1]['foreground_cwd'] = folders['w2C:p2']
    panes[1]['cwd'] = folders['w2C:p2']
elif variant == 'folder-fields':
    panes[0]['cwd'] = '/an/old/cwd'
    panes[4]['foreground_cwd'] = ''
    panes[4]['cwd'] = repo + '/from-cwd'
    os.makedirs(repo + '/from-cwd', exist_ok=True)
elif variant == 'unnamed':
    workspaces = [{'workspace_id': 'w2C', 'label': ''}]
    tabs[1]['label'] = ''
elif variant == 'zoomed':
    layout_t1['zoomed'] = True
elif variant == 'relative':
    panes[5]['foreground_cwd'] = 'some/relative/path'
    folders['w2C:p6'] = 'some/relative/path'
elif variant == 'no-workspaces':
    workspaces = []
else:
    assert variant == 'base', variant

if variant != 'missing-folder':
    for f in sorted(set(folders.values())):
        if f.startswith('/'):
            os.makedirs(f, exist_ok=True)

Path(os.environ['FAKE_HERDR_STATE']).write_text(json.dumps(
    {'workspaces': workspaces, 'tabs': tabs, 'panes': panes, 'agents': [],
     'layouts': layouts}))
PY

world() { # [VARIANT] — seed the fake herdr and a fresh fake app
  rm -f "$FAKE_HERDR_STATE" "$FAKE_HERDR_LOG" "$FAKE_APP_STATE" "$FAKE_APP_LOG"
  "$PY" "$SCRATCH/seed.py" "${1:-base}" "$REPO" || { bad "world ${1:-base} seeded"; return 1; }
  : > "$FAKE_HERDR_LOG"
  : > "$FAKE_APP_LOG"
  return 0
}

run_mirror() { # ARGS... — run the real bin/stampede mirror; sets RC, out, err
  RC=0
  : > "$SCRATCH/out"
  : > "$SCRATCH/err"
  ( cd "$SCRATCH" && "$ROOT/bin/stampede" mirror "$@" ) \
    > "$SCRATCH/out" 2> "$SCRATCH/err" || RC=$?
}

out_text() { cat "$SCRATCH/out"; }
err_text() { cat "$SCRATCH/err"; }

# run_block NAME BLOCK [ARG...] — run one checks.py block, echo its output
# indented, count its ✓ and ✗ into the suite totals, and never let a block
# that crashed or printed nothing read as green.
run_block() {
  local name="$1"; shift
  local out rc=0 good badn
  out=$(MIRROR_PLANNER="$ROOT/lib/mirror_plan.py" \
        "$PY" "$SCRATCH/checks.py" "$@" 2>&1) || rc=$?
  printf '%s\n' "$out" | sed 's/^/    /'
  good=$(printf '%s\n' "$out" | grep -c '✓') || true
  badn=$(printf '%s\n' "$out" | grep -c '✗') || true
  PASS=$((PASS + good))
  FAIL=$((FAIL + badn))
  if [[ "$rc" -ne 0 || "$good" -eq 0 ]]; then
    bad "$name ran to its end (helper rc=$rc, checks=$good)"
  else
    ok "$name ran to its end"
  fi
}

cat > "$SCRATCH/checks.py" <<'PY'
#!/usr/bin/env python3
"""checks.py — the mirror suite's assertion helper (MIRROR-1).

One process per run; each block prints one line per check ("✓ name" or
"✗ name (detail)") and the process exits 1 when any check failed. A block
that crashes or prints nothing is never green: the shell side fails the
run when no ✓ line appeared."""
import json
import os
import subprocess
import sys
from pathlib import Path

BLOCKS = {}
FAILED = []


def block(name):
    def wrap(fn):
        BLOCKS[name] = fn
        return fn
    return wrap


def ok(name):
    print('✓ %s' % name)


def bad(name, detail=''):
    print('✗ %s%s' % (name, ' (%s)' % detail if detail else ''))
    FAILED.append(name)


def tab(area, splits, panes, zoomed=False):
    """a layout the way herdr pane layout reports it (spec A.10)"""
    return {
        'workspace_id': 'w2C', 'tab_id': 't1', 'zoomed': zoomed,
        'area': {'x': 0, 'y': 0, 'width': area[0], 'height': area[1]},
        'focused_pane_id': panes[0][0] if panes else None,
        'panes': [{'pane_id': p[0], 'focused': False, 'rect': p[1]} for p in panes],
        'splits': [{'id': s[0], 'direction': s[1], 'ratio': s[2], 'rect': s[3]}
                   for s in splits],
    }


def rect(x, y, w, h):
    return {'x': x, 'y': y, 'width': w, 'height': h}


# ── the planner ────────────────────────────────────────────────────────────

@block('planner')
def planner_case(PLANNER):
    """spec §5 planner cases 1-8: direct calls on hand-built JSON"""

    def run(layout, folders):
        try:
            done = subprocess.run([sys.executable, PLANNER], input=json.dumps(
                {'layout': layout, 'folders': folders}),
                capture_output=True, text=True)
        except OSError as exc:
            return 127, None, 'the planner did not run: %s' % exc
        try:
            out = json.loads(done.stdout) if done.stdout.strip() else None
        except ValueError:
            out = None
        return done.returncode, out, done.stderr.strip()

    folders = {'p1': '/r', 'p2': '/r/w1', 'p3': '/r/w2', 'p4': '/r'}

    # 1: a 2×2 tab — root split, then each side split down (spec F.1's shape)
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 120, 25)),
                  ('s2', 'down', 0.5, rect(0, 0, 60, 25)),
                  ('s3', 'down', 0.5, rect(60, 0, 60, 25))],
                 [('p1', rect(0, 0, 59, 12)), ('p4', rect(0, 13, 59, 12)),
                  ('p2', rect(60, 0, 59, 12)), ('p3', rect(60, 13, 59, 12))])
    rc, out, err = run(layout, folders)
    want = {'root': {'pane': 'p1', 'folder': '/r'},
            'splits': [{'base': 'p1', 'direction': 'right', 'pane': 'p2', 'folder': '/r/w1'},
                       {'base': 'p1', 'direction': 'down', 'pane': 'p4', 'folder': '/r'},
                       {'base': 'p2', 'direction': 'down', 'pane': 'p3', 'folder': '/r/w2'}]}
    if rc == 0 and out == want:
        ok('planner 1: a 2×2 tab')
    else:
        bad('planner 1: a 2×2 tab', 'rc=%d err=%s' % (rc, err))

    # 2: one tall pane on the left, two stacked on the right
    layout = tab((120, 25),
                 [('s1', 'right', 0.55, rect(0, 0, 120, 25)),
                  ('s2', 'down', 0.5, rect(66, 0, 54, 25))],
                 [('p1', rect(0, 0, 65, 24)),
                  ('p2', rect(66, 0, 53, 12)), ('p3', rect(66, 13, 53, 12))])
    rc, out, err = run(layout, folders)
    want = {'root': {'pane': 'p1', 'folder': '/r'},
            'splits': [{'base': 'p1', 'direction': 'right', 'pane': 'p2', 'folder': '/r/w1'},
                       {'base': 'p2', 'direction': 'down', 'pane': 'p3', 'folder': '/r/w2'}]}
    if rc == 0 and out == want:
        ok('planner 2: a tall pane and two stacked')
    else:
        bad('planner 2: a tall pane and two stacked', 'rc=%d err=%s' % (rc, err))

    # 3: a nested right split on the first side
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 120, 25)),
                  ('s2', 'right', 0.5, rect(0, 0, 60, 25))],
                 [('p1', rect(0, 0, 29, 24)), ('p2', rect(30, 0, 29, 24)),
                  ('p3', rect(60, 0, 59, 24))])
    rc, out, err = run(layout, folders)
    want = {'root': {'pane': 'p1', 'folder': '/r'},
            'splits': [{'base': 'p1', 'direction': 'right', 'pane': 'p3', 'folder': '/r/w2'},
                       {'base': 'p1', 'direction': 'right', 'pane': 'p2', 'folder': '/r/w1'}]}
    if rc == 0 and out == want:
        ok('planner 3: a nested right split on the first side')
    else:
        bad('planner 3: a nested right split on the first side', 'rc=%d err=%s' % (rc, err))

    # 4: every pane rect gapped by one cell
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 120, 25)),
                  ('s2', 'down', 0.5, rect(0, 0, 60, 25)),
                  ('s3', 'down', 0.5, rect(60, 0, 60, 25))],
                 [('p1', rect(0, 0, 59, 11)), ('p4', rect(0, 13, 59, 11)),
                  ('p2', rect(60, 0, 59, 11)), ('p3', rect(60, 13, 59, 11))])
    rc, out, err = run(layout, folders)
    if rc == 0 and out is not None and out['root']['pane'] == 'p1' and \
            len(out['splits']) == 3:
        ok('planner 4: pane rects gapped by one cell')
    else:
        bad('planner 4: pane rects gapped by one cell', 'rc=%d err=%s' % (rc, err))

    # 5: malformed — a leaf with no pane
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 120, 25))],
                 [('p1', rect(0, 0, 59, 24))])
    rc, out, err = run(layout, folders)
    if rc == 1 and out is None and 'no pane' in err:
        ok('planner 5: a leaf with no pane is refused')
    else:
        bad('planner 5: a leaf with no pane is refused', 'rc=%d err=%s' % (rc, err))

    # 6: malformed — two panes at one leaf
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 120, 25))],
                 [('p1', rect(0, 0, 59, 24)), ('p2', rect(0, 0, 59, 24))])
    rc, out, err = run(layout, folders)
    if rc == 1 and out is None and 'two panes' in err:
        ok('planner 6: two panes at one leaf are refused')
    else:
        bad('planner 6: two panes at one leaf are refused', 'rc=%d err=%s' % (rc, err))

    # 7: malformed — the root split is not the tab area
    layout = tab((120, 25),
                 [('s1', 'right', 0.5, rect(0, 0, 119, 25))],
                 [('p1', rect(0, 0, 118, 24))])
    rc, out, err = run(layout, folders)
    if rc == 1 and out is None and 'tab area' in err:
        ok('planner 7: a root that is not the tab area is refused')
    else:
        bad('planner 7: a root that is not the tab area is refused', 'rc=%d err=%s' % (rc, err))

    # 8: rounding — a 25-cell height split down at ratio 0.5: the second
    # pane starts at row 13 (herdr rounds half away from zero), not 12
    layout = tab((100, 25),
                 [('s1', 'down', 0.5, rect(0, 0, 100, 25))],
                 [('p1', rect(0, 0, 99, 12)), ('p2', rect(0, 13, 99, 12))])
    rc, out, err = run(layout, folders)
    want = {'root': {'pane': 'p1', 'folder': '/r'},
            'splits': [{'base': 'p1', 'direction': 'down', 'pane': 'p2', 'folder': '/r/w1'}]}
    if rc == 0 and out == want:
        ok('planner 8: rounding — a 25-cell height splits at row 13')
    else:
        bad('planner 8: rounding — a 25-cell height splits at row 13', 'rc=%d err=%s' % (rc, err))

    # 9: a pane that sits at no leaf origin is outside the split tree
    layout = tab((100, 25),
                 [('s1', 'down', 0.5, rect(0, 0, 100, 25))],
                 [('p1', rect(0, 0, 99, 12)), ('p2', rect(0, 13, 99, 12)),
                  ('p9', rect(1, 1, 98, 10))])
    rc, out, err = run(layout, folders)
    if rc == 1 and out is None and 'outside the split tree' in err:
        ok('planner 9: a pane outside the split tree is refused')
    else:
        bad('planner 9: a pane outside the split tree is refused', 'rc=%d err=%s' % (rc, err))


# ── the fakes ──────────────────────────────────────────────────────────────

@block('kinds')
def kinds(_PLANNER):
    """the fake Herdr.app and core answer what the mirror calls (spec §4.E)"""
    env = dict(os.environ)

    def run(cmd, extra=None):
        e = dict(env)
        e.update(extra or {})
        return subprocess.run(cmd, capture_output=True, text=True, env=e)

    def load():
        return json.loads(Path(os.environ['FAKE_APP_STATE']).read_text())

    Path(os.environ['FAKE_APP_STATE']).unlink(missing_ok=True)
    Path(os.environ['FAKE_APP_LOG']).unlink(missing_ok=True)

    # 1: status answers, and the closed window refuses like the real app
    d = run(['herdr-app', 'status'])
    ok('kinds 1: herdr-app status exits 0') if d.returncode == 0 \
        else bad('kinds 1: herdr-app status exits 0', 'rc=%d' % d.returncode)
    d = run(['herdr-app', 'status'], {'FAKE_APP_WINDOW_CLOSED': '1'})
    if d.returncode == 2 and 'Connection refused' in d.stderr:
        ok('kinds 2: a closed window exits 2 with the refused line')
    else:
        bad('kinds 2: a closed window exits 2 with the refused line',
            'rc=%d stderr=%r' % (d.returncode, d.stderr.strip()))

    # 3: space.new creates a space, its first tab, a pane and a terminal
    d = run(['herdr-app', 'do', 'space.new', '--name', 'stampede',
             '--folder', '/r', '--tab', 'herd', '--focus', 'false'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if got == {'space': 'sp1', 'tab': 'tb1', 'terminal': 't1'}:
        ok('kinds 3: space.new returns space, tab and terminal')
    else:
        bad('kinds 3: space.new returns space, tab and terminal',
            'rc=%d out=%r' % (d.returncode, d.stdout.strip()))

    # 4: tab.new adds a tab to the space, ids monotonic
    d = run(['herdr-app', 'do', 'tab.new', '--space', 'sp1', '--name', 'ops',
             '--folder', '/r', '--focus', 'false'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if got.get('tab') == 'tb2' and got.get('terminal') == 't2':
        ok('kinds 4: tab.new returns the next tab and terminal')
    else:
        bad('kinds 4: tab.new returns the next tab and terminal',
            'rc=%d out=%r' % (d.returncode, d.stdout.strip()))

    # 5: pane.split takes one JSON object and answers pane and terminal
    d = run(['herdr-app', 'do', 'pane.split',
             json.dumps({'direction': 'right', 'pane': 'p1',
                         'argv': ['/bin/sh', '-c',
                                  'cd -- "$1" && shift && exec "$@"',
                                  'sh', '/odd dir'] + ['/bin/zsh', '-l']})])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if got.get('pane') == 'p3' and got.get('terminal') == 't3':
        ok('kinds 5: pane.split answers pane and terminal')
    else:
        bad('kinds 5: pane.split answers pane and terminal',
            'rc=%d out=%r' % (d.returncode, d.stdout.strip()))

    # 6: a split of an unknown pane fails, so a wrong base is caught
    d = run(['herdr-app', 'do', 'pane.split',
             json.dumps({'direction': 'right', 'pane': 'p99', 'argv': []})])
    ok('kinds 6: a split of an unknown pane fails') if d.returncode != 0 \
        else bad('kinds 6: a split of an unknown pane fails', 'rc=0')

    # 7: pane.split in flag form is refused — the mirror uses the object form
    d = run(['herdr-app', 'do', 'pane.split', '--direction', 'right',
             '--pane', 'p1'])
    ok('kinds 7: pane.split refuses the flag form') if d.returncode != 0 \
        else bad('kinds 7: pane.split refuses the flag form', 'rc=0')

    # 8: hc ls --json prints the object, not a bare array
    d = run(['hc', 'ls', '--json'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if isinstance(got, dict) and 'terminals' in got \
            and 'hidden_finished' in got and len(got['terminals']) == 3:
        ok('kinds 8: hc ls --json prints terminals and hidden_finished')
    else:
        bad('kinds 8: hc ls --json prints terminals and hidden_finished',
            'rc=%d out=%r' % (d.returncode, d.stdout.strip()))

    # 9: labels are exact-match filters on live terminals
    run(['hc', 'label', 't1', 'x=1'])
    d = run(['hc', 'ls', '--label', 'x=1', '--json'])
    got = json.loads(d.stdout)
    rows = [r['address'] for r in got['terminals']]
    if rows == ['t1']:
        ok('kinds 9: hc ls --label is an exact match')
    else:
        bad('kinds 9: hc ls --label is an exact match', 'rows=%r' % rows)
    d = run(['hc', 'ls', '--label', 'x=1', '--label', 'y=2', '--json'])
    if json.loads(d.stdout)['terminals'] == []:
        ok('kinds 10: every label given must match')
    else:
        bad('kinds 10: every label given must match')

    # 11: a finished terminal is not live
    st = load()
    st['terminals'][0]['state'] = 'finished'
    Path(os.environ['FAKE_APP_STATE']).write_text(json.dumps(st))
    d = run(['hc', 'ls', '--label', 'x=1', '--json'])
    if json.loads(d.stdout)['terminals'] == []:
        ok('kinds 11: only live terminals answer a label filter')
    else:
        bad('kinds 11: only live terminals answer a label filter')
    st['terminals'][0]['state'] = 'live'
    Path(os.environ['FAKE_APP_STATE']).write_text(json.dumps(st))

    # 12: hc get returns the record with argv and labels
    d = run(['hc', 'get', 't1', '--json'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if got.get('argv') == ['/bin/zsh', '-l'] and got.get('labels') == {'x': '1'}:
        ok('kinds 12: hc get returns argv and labels')
    else:
        bad('kinds 12: hc get returns argv and labels', 'out=%r' % d.stdout.strip())

    # 13: FAKE_APP_SHELL_ARGV overrides the shell argv, even with []
    d = run(['hc', 'get', 't1', '--json'], {'FAKE_APP_SHELL_ARGV': '["/bin/ksh", "-l"]'})
    got = json.loads(d.stdout)
    if got.get('argv') == ['/bin/ksh', '-l']:
        ok('kinds 13: FAKE_APP_SHELL_ARGV overrides the shell argv')
    else:
        bad('kinds 13: FAKE_APP_SHELL_ARGV overrides the shell argv')
    d = run(['hc', 'get', 't1', '--json'], {'FAKE_APP_SHELL_ARGV': '[]'})
    if json.loads(d.stdout).get('argv') == []:
        ok('kinds 14: the shell argv can be empty')
    else:
        bad('kinds 14: the shell argv can be empty')

    # 15: FAKE_APP_FAIL fails one do command once, then it works again
    d = run(['herdr-app', 'do', 'tab.new', '--space', 'sp1', '--name', 'x',
             '--folder', '/r', '--focus', 'false'], {'FAKE_APP_FAIL': 'tab.new'})
    first = d.returncode != 0
    d = run(['herdr-app', 'do', 'tab.new', '--space', 'sp1', '--name', 'x',
             '--folder', '/r', '--focus', 'false'], {'FAKE_APP_FAIL': 'tab.new'})
    if first and d.returncode == 0:
        ok('kinds 15: FAKE_APP_FAIL fails that command once')
    else:
        bad('kinds 15: FAKE_APP_FAIL fails that command once',
            'first_rc_nonzero=%s second_rc=%d' % (first, d.returncode))

    # 16: ids are never reused — the second space is sp2
    d = run(['herdr-app', 'do', 'space.new', '--name', 'two',
             '--folder', '/r', '--tab', 'one', '--focus', 'false'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    if got.get('space') == 'sp2':
        ok('kinds 16: ids are monotonic and never reused')
    else:
        bad('kinds 16: ids are monotonic and never reused', 'out=%r' % d.stdout.strip())

    # 17: herdr-app ls answers the real nesting
    d = run(['herdr-app', 'ls'])
    got = json.loads(d.stdout) if d.returncode == 0 else {}
    try:
        first = got['spaces'][0]['tabs'][0]['terminals'][0]
        shape = first['terminal'] == 't1' and 'pane' in first
    except (KeyError, IndexError, TypeError):
        shape = False
    if shape:
        ok('kinds 17: herdr-app ls nests spaces, tabs and terminals')
    else:
        bad('kinds 17: herdr-app ls nests spaces, tabs and terminals',
            'out=%r' % d.stdout.strip())

    # 18: the log holds every call as one JSON argv line, tool name included
    lines = Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()
    if lines and all(json.loads(l) and json.loads(l)[0] in ('herdr-app', 'hc')
                     for l in lines):
        ok('kinds 18: every call is one JSON argv line in the log')
    else:
        bad('kinds 18: every call is one JSON argv line in the log',
            '%d lines' % len(lines))


# ── the folder fields ──────────────────────────────────────────────────────

@block('folders')
def folders(_PLANNER):
    """e2e 4 (review finding 2), on the dry-run plan the shell just ran"""
    out = Path(os.environ['SCRATCH'], 'out').read_text()
    repo = os.environ['REPO']

    if 'root   w2C:p1' in out and repo + '\n' in out + '\n' \
            and '/an/old/cwd' not in out:
        ok('e2e 4: a pane with both fields uses foreground_cwd')
    else:
        bad('e2e 4: a pane with both fields uses foreground_cwd')

    for line in out.splitlines():
        if 'root   w2C:p5' in line:
            if line.rstrip().endswith(repo + '/from-cwd'):
                ok('e2e 4: a pane with only cwd uses it')
            else:
                bad('e2e 4: a pane with only cwd uses it', line.strip())
            return
    bad('e2e 4: a pane with only cwd uses it', 'no p5 root line in the plan')


# ── the build, inspected ───────────────────────────────────────────────────

@block('happy')
def happy(_PLANNER):
    """e2e 1 and 5: the exact ordered log of a full run"""
    repo = os.environ['REPO']
    lines = [json.loads(l) for l in
             Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()]
    lines = lines[next(i for i, l in enumerate(lines)
                       if l[:2] == ['herdr-app', 'do']):]
    lines = lines[:max(i for i, l in enumerate(lines)
                       if l[:2] == ['hc', 'label']) + 1]

    def kind(line):
        return line[:3] if line[0] == 'herdr-app' else line[:2]

    want = [['herdr-app', 'do', 'space.new'], ['hc', 'label'],
            ['herdr-app', 'do', 'tab.new'], ['hc', 'label'],
            ['herdr-app', 'do', 'tab.new'], ['hc', 'label'],
            ['herdr-app', 'ls'], ['hc', 'get']]
    for _ in range(4):
        want += [['herdr-app', 'do', 'pane.split'], ['hc', 'label']]
    got = [kind(l) for l in lines]
    if got == want:
        ok('e2e 1: the log is the exact ordered sequence')
    else:
        bad('e2e 1: the log is the exact ordered sequence', '%r' % got[:6])

    space_new = lines[0]
    if space_new == ['herdr-app', 'do', 'space.new', '--name', 'stampede',
                     '--folder', repo, '--tab', 'herd', '--focus', 'false']:
        ok('e2e 1: every argument of space.new is exact')
    else:
        bad('e2e 1: every argument of space.new is exact', '%r' % space_new)

    tab_new = [l for l in lines if kind(l) == ['herdr-app', 'do', 'tab.new']]
    if tab_new == [['herdr-app', 'do', 'tab.new', '--space', 'sp1',
                    '--name', 'ops', '--folder', repo, '--focus', 'false'],
                   ['herdr-app', 'do', 'tab.new', '--space', 'sp1',
                    '--name', 'logs', '--folder', repo, '--focus', 'false']]:
        ok('e2e 1: every argument of tab.new is exact, tabs in number order')
    else:
        bad('e2e 1: every argument of tab.new is exact, tabs in number order',
            '%r' % tab_new)

    splits = [json.loads(l[3]) for l in lines
              if kind(l) == ['herdr-app', 'do', 'pane.split']]
    shapes = [('right', 'p1', repo + '/.herdr-swarm/worktrees/arch-1'),
              ('down', 'p1', repo),
              ('down', 'p4', repo + '/.herdr-swarm/worktrees/arch-2'),
              ('right', 'p2', repo + '/.herdr-swarm/worktrees/helper')]
    exact = len(splits) == 4
    for s, (direction, pane, folder) in zip(splits, shapes):
        argv = ['/bin/sh', '-c', 'cd -- "$1" && shift && exec "$@"', 'sh',
                folder] + ['/bin/zsh', '-l']
        if s != {'direction': direction, 'pane': pane, 'argv': argv}:
            exact = False
    if exact:
        ok('e2e 1: every pane.split object is exact, wrapper argv included')
    else:
        bad('e2e 1: every pane.split object is exact, wrapper argv included',
            '%r' % splits[:1])

    labels = [i for i, l in enumerate(lines) if kind(l) == ['hc', 'label']]
    adjacent = all(i == 0 or lines[i - 1][:2] == ['herdr-app', 'do']
                   for i in labels)
    if adjacent and len(labels) == 7:
        ok('e2e 5: every creation is followed at once by its label')
    else:
        bad('e2e 5: every creation is followed at once by its label')


@block('order')
def order(_PLANNER):
    """e2e 2 + 5 on a world whose tab list came back out of order"""
    lines = [json.loads(l) for l in
             Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()]
    lines = lines[next(i for i, l in enumerate(lines)
                       if l[:2] == ['herdr-app', 'do']):]

    def kind(line):
        return line[:3] if line[0] == 'herdr-app' else line[:2]

    tab_new = [l for l in lines if kind(l) == ['herdr-app', 'do', 'tab.new']]
    labels_ok = True
    for i, l in enumerate(lines):
        if kind(l) == ['hc', 'label']:
            if not (i == 0 or lines[i - 1][:2] == ['herdr-app', 'do']):
                labels_ok = False
    if [t[6] for t in tab_new] == ['ops', 'logs'] and labels_ok \
            and lines[0][8] == 'herd':
        ok('e2e 2 + 5: tabs in number order, and every creation followed at once by its label')
    else:
        bad('e2e 2 + 5: tabs in number order, and every creation followed at once by its label',
            '%r' % [t[7] for t in tab_new])


@block('odd')
def odd(_PLANNER):
    """e2e 3 (review finding 4): an odd folder arrives as one argv element"""
    repo = os.environ['REPO']
    want = repo + "/odd -kasey's corner"
    lines = [json.loads(l) for l in
             Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()]
    splits = [json.loads(l[3]) for l in lines
              if l[:3] == ['herdr-app', 'do', 'pane.split']]
    for s in splits:
        if len(s['argv']) > 4 and s['argv'][4] == want \
                and s['argv'][5:] == ['/bin/zsh', '-l']:
            ok('e2e 3: an odd folder arrives as one argv element, byte for byte')
            return
    bad('e2e 3: an odd folder arrives as one argv element, byte for byte',
        '%r' % splits[:1])


@block('unnamed')
def unnamed(_PLANNER):
    """an empty label is omitted from the command, and (unnamed) in the plan"""
    lines = [json.loads(l) for l in
             Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()]
    out = Path(os.environ['SCRATCH'], 'out').read_text()
    creators = [l for l in lines if l[:2] == ['herdr-app', 'do']]
    if all('--name' not in l or l[l.index('--name') + 1] != ''
           for l in creators):
        ok('unnamed: an empty label is omitted from the command')
    else:
        bad('unnamed: an empty label is omitted from the command')
    if out.count('(unnamed)') >= 2:
        ok('unnamed: the plan says (unnamed) for the space and the tab')
    else:
        bad('unnamed: the plan says (unnamed) for the space and the tab')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('checks.py BLOCK [BLOCK...] (MIRROR_PLANNER names the planner)',
              file=sys.stderr)
        sys.exit(2)
    for name in sys.argv[1:]:
        fn = BLOCKS.get(name)
        if fn is None:
            print('checks.py: no block %r' % name, file=sys.stderr)
            sys.exit(2)
        fn(os.environ.get('MIRROR_PLANNER', ''))
    if FAILED:
        sys.exit(1)
PY

echo '==> 1: the planner'
run_block 'the planner block' planner

echo '==> 2: the fakes'
run_block 'the fakes block' kinds

echo '==> 3: the command, read side: the plan, the dry run, the refusals'

# e2e 10: usage
run_mirror
assert_rc 2 'e2e 10: no id exits 2' "$RC"
run_mirror w2C and-more
assert_rc 2 'e2e 10: two positionals exit 2' "$RC"
run_mirror w2C --bogus
assert_rc 2 'e2e 10: an unknown flag exits 2' "$RC"
run_mirror --help > /dev/null 2>&1 || true
has "$(out_text)" 'usage: stampede mirror' \
  && ok 'e2e 10: --help prints the usage' \
  || bad 'e2e 10: --help prints the usage'

# e2e 8: the dry run — the whole plan, nothing created, Herdr.app unchecked
world base
run_mirror w2C --dry-run
assert_rc 0 'e2e 8: the dry run exits 0' "$RC"
OUT=$(out_text)
has "$OUT" '▸ Mirror herdr w2C → Herdr.app' \
  && ok 'e2e 8: the header names the workspace' \
  || bad 'e2e 8: the header names the workspace'
has "$OUT" 'space  stampede' && has "$OUT" '(from w2C)' \
  && ok 'e2e 8: the space line' \
  || bad 'e2e 8: the space line'
has "$OUT" "root   w2C:p1    $REPO" \
  && ok 'e2e 8: the first root line' \
  || bad 'e2e 8: the first root line'
has "$OUT" "split  w2C:p1    right → w2C:p2    $REPO/.herdr-swarm/worktrees/arch-1" \
  && ok 'e2e 8: the first split line, with its folder' \
  || bad 'e2e 8: the first split line, with its folder'
has "$OUT" "split  w2C:p2    down → w2C:p3    $REPO/.herdr-swarm/worktrees/arch-2" \
  && ok 'e2e 8: splits in replanned order' \
  || bad 'e2e 8: splits in replanned order'
has "$OUT" "$(printf 'tab    logs%-14s1 pane' '')" \
  && ok 'e2e 8: a one-pane tab says 1 pane' \
  || bad 'e2e 8: a one-pane tab says 1 pane'
has "$OUT" 'dry run: nothing was created, and Herdr.app was not checked.' \
  && ok 'e2e 8: the dry-run note' \
  || bad 'e2e 8: the dry-run note'
if [[ ! -s "$FAKE_APP_LOG" ]]; then
  ok "e2e 8: the Herdr.app stub's log stays empty"
else
  bad "e2e 8: the Herdr.app stub's log stays empty"
fi
count_is 5 "e2e 8: five herdr calls, no more (3 lists + 2 layouts)" \
  "$(wc -l < "$FAKE_HERDR_LOG" | tr -d ' ')"

# e2e 4: the folder fields (review finding 2), on a dry-run plan
world folder-fields
run_mirror w2C --dry-run
assert_rc 0 'e2e 4: the folder-fields world plans' "$RC"
run_block 'the folder fields' folders

# a zoomed tab plans like the same tab unzoomed
world zoomed
run_mirror w2C --dry-run
assert_rc 0 'zoomed: the dry run exits 0' "$RC"
has "$(out_text)" "split  w2C:p1    right → w2C:p2" \
  && ok 'zoomed: a zoomed tab plans like the same tab unzoomed' \
  || bad 'zoomed: a zoomed tab plans like the same tab unzoomed'

# e2e 9: refusals. Each exits 1, prints one line that says what to do, and
# leaves the Herdr.app stub untouched (the window-closed probe aside).
refused() { # NAME WORLD EXPECTED_SUBSTRING [ARGS...]
  local name="$1" variant="$2" want="$3"; shift 3
  world "$variant"
  run_mirror "$@"
  assert_rc 1 "$name (rc)" "$RC"
  has "$(err_text)" "$want" && ok "$name" || bad "$name"
  if [[ ! -s "$FAKE_APP_LOG" ]]; then
    ok "$name (nothing was sent to Herdr.app)"
  else
    if lacks "$(cat "$FAKE_APP_LOG")" '"do "'; then
      ok "$name (no creating command was sent)"
    else
      bad "$name (no creating command was sent)"
    fi
  fi
}

refused 'e2e 9: an unknown workspace' base 'Workspaces that exist: w2C (stampede). Mirror one of those.' w9Z
refused 'e2e 9: a workspace with no tabs' no-tabs 'Workspace w2C has no tabs. There is nothing to mirror.' w2C
refused 'e2e 9: a pane with no folder' no-folder 'w2C:p3 has no folder. Go to a folder in that pane and run again.' w2C
refused 'e2e 9: a folder that does not exist' missing-folder "w2C:p2's folder does not exist:" w2C
refused 'e2e 9: a pane_count that disagrees with pane list' count-off 'The layout changed while it was read. Run again.' w2C
refused 'e2e 9: a layout that disagrees with pane list' layout-off 'disagrees with pane list' w2C
refused 'e2e 9: a malformed layout' malformed 'a leaf at 0,13 has no pane' w2C
refused 'e2e 9: a relative folder' relative 'has a folder that is not an absolute path' w2C
world no-workspaces
run_mirror w2C
assert_rc 1 'e2e 9: no workspaces at all (rc)' "$RC"
has "$(err_text)" 'There are no herdr workspaces to mirror.' \
  && ok 'e2e 9: no workspaces at all' \
  || bad 'e2e 9: no workspaces at all'

# herdr not answering: a herdr shim that dies on every call
mkdir -p "$SCRATCH/bin-dead"
printf '#!/bin/bash\nexit 1\n' > "$SCRATCH/bin-dead/herdr"
chmod +x "$SCRATCH/bin-dead/herdr"
world base
PATH="$SCRATCH/bin-dead:$PATH" run_mirror w2C
assert_rc 1 'e2e 9: herdr not answering (rc)' "$RC"
has "$(err_text)" 'did not answer' && ok 'e2e 9: herdr not answering' \
  || bad 'e2e 9: herdr not answering'

# the window closed (E.1) — the one probe the stub sees before the refusal
world base
FAKE_APP_WINDOW_CLOSED=1 run_mirror w2C
assert_rc 1 'e2e 9: the window closed (rc)' "$RC"
has "$(err_text)" 'Herdr.app has no open window — open it and run again.' \
  && ok 'e2e 9: the window closed' \
  || bad 'e2e 9: the window closed'
lacks "$(cat "$FAKE_APP_LOG" 2>/dev/null)" '"do "' \
  && ok 'e2e 9: the window closed (no creating command)' \
  || bad 'e2e 9: the window closed (no creating command)'

echo '==> 4: the command, build: space, tabs, splits, labels, verification'

# e2e 1 + 5: the happy path, and the verification's output
world base
run_mirror w2C
assert_rc 0 'e2e 1: the build exits 0' "$RC"
run_block 'the happy path' happy
count_is 7 'e2e 1: the verification prints one line per pane' \
  "$(out_text | grep -c '✓ w2C:p')"
has "$(out_text)" '✓ w2C:p1 → t1   stampede / herd' \
  && ok 'e2e 1: the verification names pane, terminal, space and tab' \
  || bad 'e2e 1: the verification names pane, terminal, space and tab'
has "$(out_text)" 'mirrored 7 panes into space stampede (sp1)' \
  && ok 'e2e 1: the last line holds the count, the space name and its id' \
  || bad 'e2e 1: the last line holds the count, the space name and its id'

# e2e 9: a second mirror of the same workspace is refused
run_mirror w2C
assert_rc 1 'e2e 9: a second mirror is refused (rc)' "$RC"
has "$(err_text)" 'already mirrored' \
  && ok 'e2e 9: a second mirror is refused' \
  || bad 'e2e 9: a second mirror is refused'

# e2e 2 + 5: tabs returned out of order are created in number order
world base
"$PY" - "$FAKE_HERDR_STATE" <<'EOF'
import json, sys
state = json.load(open(sys.argv[1]))
state['tabs'] = [state['tabs'][1], state['tabs'][2], state['tabs'][0]]
json.dump(state, open(sys.argv[1], 'w'))
EOF
run_mirror w2C
assert_rc 0 'e2e 2: the shuffled world builds (rc)' "$RC"
run_block 'tab order and label timing' order

# e2e 3: an odd folder, byte for byte
world odd
run_mirror w2C
assert_rc 0 'e2e 3: the odd world builds (rc)' "$RC"
run_block 'the odd folder' odd

# an empty label is omitted; the plan says (unnamed)
world unnamed
run_mirror w2C
assert_rc 0 'unnamed: the unnamed world builds (rc)' "$RC"
run_block 'empty labels' unnamed

# e2e 6: a mid-build failure (review finding 1) — the second split fails once
world base
FAKE_APP_FAIL=pane.split:2 run_mirror w2C
assert_rc 1 'e2e 6: the failed build exits 1 (rc)' "$RC"
has "$(err_text)" 'herdr-app do space.close --id sp1 --confirmed true' \
  && ok 'e2e 6: the message prints the close command' \
  || bad 'e2e 6: the message prints the close command'
has "$(err_text)" 'space stampede (sp1)' \
  && ok 'e2e 6: the message names the space and its id' \
  || bad 'e2e 6: the message names the space and its id'
has "$(err_text)" 'stopped after 4 of 7' \
  && ok 'e2e 6: the message says how many panes were created' \
  || bad 'e2e 6: the message says how many panes were created'
count_is 4 'e2e 6: the labels already written stay' \
  "$(hc ls --label "stampede.mirror.ws=w2C" --json | jq '.terminals | length')"
run_mirror w2C
assert_rc 1 'e2e 6: the next run is refused until the space is closed (rc)' "$RC"
has "$(err_text)" 'already mirrored' \
  && ok 'e2e 6: the next run is refused until the space is closed' \
  || bad 'e2e 6: the next run is refused until the space is closed'

# e2e 7: a label that sticks to the wrong pane fails verification although
# the total is right (the 4th label also lands on t1, which then holds two)
world base
FAKE_APP_LABEL_DUP=4 run_mirror w2C
assert_rc 1 'e2e 7: the wrong-pane label fails verification (rc)' "$RC"
has "$(err_text)" 'verification found 0 live terminals for pane w2C:p1 (1 expected)' \
  && ok 'e2e 7: a label on the wrong pane fails verification' \
  || bad 'e2e 7: a label on the wrong pane fails verification'
has "$(err_text)" 'space.close' \
  && ok 'e2e 7: the failure prints the close command too' \
  || bad 'e2e 7: the failure prints the close command too'

# extra: a created terminal not listed yet fails the verification cleanly
world base
FAKE_APP_LS_HIDE_NEWEST=1 run_mirror w2C
assert_rc 1 'extra: a missing terminal fails cleanly (rc)' "$RC"
has "$(err_text)" 'verification found 6 live terminals for workspace w2C: 7 expected' \
  && ok 'extra: a created terminal missing from herdr-app ls fails cleanly' \
  || bad 'extra: a created terminal missing from herdr-app ls fails cleanly'

# extra: an empty shell argv from the app
world base
FAKE_APP_SHELL_ARGV='[]' run_mirror w2C
assert_rc 1 'extra: an empty shell argv is refused (rc)' "$RC"
has "$(err_text)" 'shell argv' \
  && ok 'extra: an empty shell argv is refused' \
  || bad 'extra: an empty shell argv is refused'

# extra: a label call that dies mid-build
world base
FAKE_APP_DIE_ON_LABEL=5 run_mirror w2C
assert_rc 1 'extra: a dying label fails the run (rc)' "$RC"
has "$(err_text)" 'space.close' \
  && ok 'extra: a dying label fails the run with the close command' \
  || bad 'extra: a dying label fails the run with the close command'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
# shellcheck disable=SC2034  # read by suite_guard_wrap when the EXIT trap fires
SUITE_DONE=1
[[ "$FAIL" -eq 0 ]]
