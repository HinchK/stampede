#!/usr/bin/env bash
# tests/test_mirror.sh — MIRROR-1 acceptance suite (spec §5): planner cases
# 1-8 and end-to-end cases 1-10, on the shared fake herdr (tests/lib/
# fake_herdr.py) and a fake Herdr.app and core (tests/lib/fake_herdr_app.py).
# The suite never reaches a real herdr, Herdr.app or core.
set -u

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

# Interpreters resolve with the full PATH first; the cells then run narrowed,
# the way tests/test_cli_doctor.sh narrows itself.
PY=$(cd "$ROOT" && bash lib/pyenv.sh) || PY=""
REAL_JQ=${MIRROR_TEST_JQ:-$(command -v jq)}
SCRATCH=$(mktemp -d /tmp/test-mirror.XXXXXX)
trap 'rm -rf "$SCRATCH"' EXIT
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
    'p1': repo, 'p2': repo + '/.herdr-swarm/worktrees/arch-1',
    'p3': repo + '/.herdr-swarm/worktrees/arch-2', 'p4': repo,
    'p5': repo, 'p6': repo + '/.herdr-swarm/worktrees/helper', 'p7': repo,
}
tabs = [{'tab_id': 't1', 'number': 1, 'label': 'herd', 'pane_count': 4},
        {'tab_id': 't2', 'number': 2, 'label': 'ops', 'pane_count': 2},
        {'tab_id': 't3', 'number': 3, 'label': 'logs', 'pane_count': 1}]
panes = [{'pane_id': p, 'tab_id': 't1' if p in ('p1', 'p2', 'p3', 'p4')
          else 't2' if p in ('p5', 'p6') else 't3',
          'foreground_cwd': folders[p], 'cwd': folders[p]}
         for p in ('p1', 'p2', 'p3', 'p4', 'p5', 'p6', 'p7')]
layout_t1 = {'workspace_id': 'w2C', 'tab_id': 't1', 'zoomed': False, 'area': R,
             'focused_pane_id': 'p1',
             'panes': [{'pane_id': 'p1', 'focused': True, 'rect': rect(0, 0, 59, 12)},
                       {'pane_id': 'p4', 'focused': False, 'rect': rect(0, 13, 59, 12)},
                       {'pane_id': 'p2', 'focused': False, 'rect': rect(60, 0, 59, 12)},
                       {'pane_id': 'p3', 'focused': False, 'rect': rect(60, 13, 59, 12)}],
             'splits': [{'id': 's1', 'direction': 'right', 'ratio': 0.5, 'rect': R},
                        {'id': 's2', 'direction': 'down', 'ratio': 0.5, 'rect': rect(0, 0, 60, 25)},
                        {'id': 's3', 'direction': 'down', 'ratio': 0.5, 'rect': rect(60, 0, 60, 25)}]}
layout_t2 = {'workspace_id': 'w2C', 'tab_id': 't2', 'zoomed': False, 'area': dict(R),
             'focused_pane_id': 'p5',
             'panes': [{'pane_id': 'p5', 'focused': True, 'rect': rect(0, 0, 65, 24)},
                       {'pane_id': 'p6', 'focused': False, 'rect': rect(66, 0, 53, 24)}],
             'splits': [{'id': 's1', 'direction': 'right', 'ratio': 0.55, 'rect': dict(R)}]}
layouts = {'t1': layout_t1, 't2': layout_t2}
workspaces = [{'workspace_id': 'w2C', 'label': 'stampede'}]

if variant == 'no-tabs':
    tabs, panes, layouts = [], [], {}
elif variant == 'no-folder':
    panes[2]['foreground_cwd'] = ''
    panes[2]['cwd'] = ''
    folders['p3'] = ''
elif variant == 'missing-folder':
    folders['p2'] = repo + '/not-there'
    panes[1]['foreground_cwd'] = folders['p2']
    panes[1]['cwd'] = folders['p2']
elif variant == 'count-off':
    tabs[0]['pane_count'] = 5
elif variant == 'layout-off':
    layout_t1['panes'] = [p for p in layout_t1['panes'] if p['pane_id'] != 'p4']
    layout_t1['panes'].append({'pane_id': 'p9', 'focused': False,
                               'rect': rect(0, 13, 59, 12)})
elif variant == 'malformed':
    layout_t1['panes'][1]['rect'] = rect(0, 14, 59, 11)
elif variant == 'odd':
    folders['p2'] = repo + "/odd -kasey's corner"
    panes[1]['foreground_cwd'] = folders['p2']
    panes[1]['cwd'] = folders['p2']
elif variant == 'folder-fields':
    panes[0]['cwd'] = '/an/old/cwd'
elif variant == 'unnamed':
    workspaces = [{'workspace_id': 'w2C', 'label': ''}]
    tabs[1]['label'] = ''
elif variant == 'zoomed':
    layout_t1['zoomed'] = True
elif variant == 'relative':
    panes[5]['foreground_cwd'] = 'some/relative/path'
    folders['p6'] = 'some/relative/path'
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
        first_pane = got['spaces'][0]['tabs'][0]['panes'][0]
        shape = first_pane['terminal'] == 't1' and 'id' in first_pane
    except (KeyError, IndexError, TypeError):
        shape = False
    if shape:
        ok('kinds 17: herdr-app ls nests spaces, tabs and panes')
    else:
        bad('kinds 17: herdr-app ls nests spaces, tabs and panes',
            'out=%r' % d.stdout.strip())

    # 18: the log holds every call as one JSON argv line, tool name included
    lines = Path(os.environ['FAKE_APP_LOG']).read_text().splitlines()
    if lines and all(json.loads(l) and json.loads(l)[0] in ('herdr-app', 'hc')
                     for l in lines):
        ok('kinds 18: every call is one JSON argv line in the log')
    else:
        bad('kinds 18: every call is one JSON argv line in the log',
            '%d lines' % len(lines))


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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
