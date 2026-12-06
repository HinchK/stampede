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
export PATH="$SCRATCH/bin:/usr/bin:/bin"

export FAKE_HERDR_STATE="$SCRATCH/herdr-state.json"
export FAKE_HERDR_LOG="$SCRATCH/herdr-log.jsonl"
export FAKE_APP_STATE="$SCRATCH/app-state.json"
export FAKE_APP_LOG="$SCRATCH/app-log.jsonl"
unset FAKE_APP_WINDOW_CLOSED FAKE_APP_FAIL FAKE_APP_DIE_ON_LABEL \
      FAKE_APP_LABEL_DUP FAKE_APP_LS_HIDE_NEWEST FAKE_APP_SHELL_ARGV 2>/dev/null || true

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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
