#!/usr/bin/env python3
"""tests/lib/fake_herdr_app.py — the fake Herdr.app and herdr-core (MIRROR-1).

One program behind two shim names, herdr-app and hc, the way
tests/lib/fake_herdr.py is one program behind `herdr`: the shim passes
its own name as the first argument. State lives in $FAKE_APP_STATE (a
JSON file: spaces / tabs / panes / terminals / next / fails /
label_calls); every invocation, failing ones included, is appended to
$FAKE_APP_LOG as one JSON argv line with the tool name first.

It answers exactly what the mirror calls (spec §4.E): herdr-app status,
ls, and do space.new / tab.new / pane.split — pane.split in the one-JSON-
object form `herdr-app --skill` documents beside the flag form — and
hc ls [--label K=V]... --json, hc get, hc label. A split of an unknown
pane fails, so a wrong base pane is caught. Ids are monotonic and never
reused: sp, tb, p and t counters in `next`.

Behavior differences between cells are environment toggles, never local
edits:

  FAKE_APP_WINDOW_CLOSED=1   status, ls and do exit 2, connection refused
  FAKE_APP_FAIL=CMD[:N]      the Nth `do CMD` fails once (default N=1),
                             with an error object on stdout
  FAKE_APP_DIE_ON_LABEL=N    the Nth hc label dies without labelling
  FAKE_APP_LABEL_DUP=N       the Nth hc label also lands on t1, so a
                             label sticks to the wrong pane
  FAKE_APP_LS_HIDE_NEWEST=1  hc ls omits the newest terminal — created
                             but not listed yet; hc get still finds it
  FAKE_APP_SHELL_ARGV        hc get returns this JSON array as the
                             terminal's argv (default ["/bin/zsh", "-l"])
"""
import json
import os
import sys
from pathlib import Path

SHELL = ['/bin/zsh', '-l']


def load(path):
    if path.exists():
        return json.loads(path.read_text())
    return {'spaces': [], 'tabs': [], 'panes': [], 'terminals': [],
            'next': {'space': 1, 'tab': 1, 'pane': 1, 'term': 1},
            'fails': {}, 'label_calls': 0, 'hidden_finished': 0}


def main():
    tool = sys.argv[1]
    a = sys.argv[2:]
    state_path = Path(os.environ['FAKE_APP_STATE'])
    log_path = Path(os.environ['FAKE_APP_LOG'])
    state = load(state_path)
    with log_path.open('a') as log:
        log.write(json.dumps([tool] + a) + '\n')

    def save():
        state_path.parent.mkdir(parents=True, exist_ok=True)
        state_path.write_text(json.dumps(state))

    def emit(value):
        save()
        print(json.dumps(value))
        sys.exit(0)

    def refuse(message, code):
        save()
        print(message, file=sys.stderr)
        sys.exit(code)

    def fail_object(command, message):
        save()
        print(json.dumps({'error': {'code': 'FAKE_APP_FAIL',
                                    'message': message}}))
        sys.exit(4)

    def fail_now(command):
        """count this attempt; True when FAKE_APP_FAIL names it and the
        count reaches N (default 1)"""
        want = os.environ.get('FAKE_APP_FAIL', '')
        name, _, nth = want.partition(':')
        nth = int(nth) if nth.isdigit() else 1
        if not name or command != name:
            return False
        state['fails'][command] = state['fails'].get(command, 0) + 1
        return state['fails'][command] == nth

    def flags(args):
        out = {}
        for i in range(0, len(args) - 1, 2):
            if args[i].startswith('--'):
                out[args[i][2:]] = args[i + 1]
        return out

    def new_terminal(folder, argv=None):
        n = state['next']['term']
        state['next']['term'] = n + 1
        state['terminals'].append(
            {'address': 't%d' % n, 'agent': None, 'cwd': folder,
             'state': 'live', 'turn': None, 'where': None, 'labels': {},
             'argv': argv if argv is not None else list(SHELL)})
        return 't%d' % n

    def new_pane(tab):
        n = state['next']['pane']
        state['next']['pane'] = n + 1
        state['panes'].append({'id': 'p%d' % n, 'tab': tab})
        return 'p%d' % n

    if tool == 'herdr-app':
        if os.environ.get('FAKE_APP_WINDOW_CLOSED'):
            refuse('no Herdr window at %s/herdr-app.sock: '
                   'Connection refused (os error 61)'
                   % os.environ.get('TMPDIR', '/tmp'), 2)
        if a[:1] == ['status']:
            emit({'status': 'ok', 'version': '0.1.20'})
        if a[:1] == ['ls']:
            emit({'spaces': [
                {'id': s['id'], 'name': s['name'], 'tabs': [
                    {'id': t['id'], 'name': t['name'], 'terminals': [
                        {'terminal': p['terminal'], 'pane': p['id']}
                        for p in state['panes'] if p['tab'] == t['id']]}
                    for t in state['tabs'] if t['space'] == s['id']]}
                for s in state['spaces']]})
        if a[:2] == ['do', 'space.new']:
            f = flags(a[2:])
            if fail_now('space.new'):
                fail_object('space.new', 'space.new refused')
            ns, nt = state['next']['space'], state['next']['tab']
            state['next']['space'], state['next']['tab'] = ns + 1, nt + 1
            state['spaces'].append({'id': 'sp%d' % ns, 'name': f.get('name', ''),
                                    'folder': f.get('folder', '')})
            state['tabs'].append({'id': 'tb%d' % nt, 'space': 'sp%d' % ns,
                                  'name': f.get('tab', '')})
            pane = new_pane('tb%d' % nt)
            term = new_terminal(f.get('folder', ''))
            for p in state['panes']:
                if p['id'] == pane:
                    p['terminal'] = term
            emit({'space': 'sp%d' % ns, 'tab': 'tb%d' % nt, 'terminal': term})
        if a[:2] == ['do', 'tab.new']:
            f = flags(a[2:])
            space = f.get('space', '')
            if not any(s['id'] == space for s in state['spaces']):
                refuse('tab.new: no space %r' % space, 4)
            if fail_now('tab.new'):
                fail_object('tab.new', 'tab.new refused')
            nt = state['next']['tab']
            state['next']['tab'] = nt + 1
            state['tabs'].append({'id': 'tb%d' % nt, 'space': space,
                                  'name': f.get('name', '')})
            pane = new_pane('tb%d' % nt)
            term = new_terminal(f.get('folder', ''))
            for p in state['panes']:
                if p['id'] == pane:
                    p['terminal'] = term
            emit({'space': space, 'tab': 'tb%d' % nt, 'terminal': term})
        if a[:2] == ['do', 'pane.split']:
            if len(a) != 3 or not a[2].startswith('{'):
                refuse('pane.split takes one JSON object '
                       '(herdr-app --skill documents it beside the flag form)', 2)
            try:
                obj = json.loads(a[2])
            except ValueError:
                refuse('pane.split: the argument is not JSON', 2)
            if not isinstance(obj, dict) \
                    or obj.get('direction') not in ('right', 'down') \
                    or 'pane' not in obj or not isinstance(obj.get('argv'), list):
                refuse('pane.split: the object needs direction, pane and argv', 2)
            base = next((p for p in state['panes']
                         if p['id'] == obj['pane']), None)
            if base is None:
                print(json.dumps({'error': {'code': 'unknown-pane',
                                            'message': 'no pane %s' % obj['pane']}}))
                sys.exit(4)
            if fail_now('pane.split'):
                fail_object('pane.split', 'pane.split refused')
            pane = new_pane(base['tab'])
            term = new_terminal(
                next((t['cwd'] for t in state['terminals']
                      if t['address'] == base['terminal']), ''), obj['argv'])
            for p in state['panes']:
                if p['id'] == pane:
                    p['terminal'] = term
            emit({'pane': pane, 'terminal': term})
        refuse('herdr-app: unsupported: %s' % ' '.join(a), 2)

    if tool == 'hc':
        if a[:1] == ['ls']:
            labels = []
            rest = a[1:]
            while rest[:1] and rest[0].startswith('--label'):
                if rest[0] == '--label':
                    labels.append(rest[1])
                    rest = rest[2:]
                else:
                    rest = rest[1:]
            if rest not in (['--json'], []):
                refuse('hc ls: unsupported: %s' % ' '.join(rest), 2)
            want = dict(pair.split('=', 1) for pair in labels)
            rows = [dict(t, argv=None) for t in state['terminals']
                    if t['state'] == 'live'
                    and all(t['labels'].get(k) == v for k, v in want.items())]
            for row in rows:
                del row['argv']
            if os.environ.get('FAKE_APP_LS_HIDE_NEWEST') and rows:
                newest = max(state['terminals'],
                             key=lambda t: int(t['address'][1:]))
                rows = [r for r in rows if r['address'] != newest['address']]
            emit({'terminals': rows,
                  'hidden_finished': state.get('hidden_finished', 0)})
        if a[:1] == ['get']:
            term = next((t for t in state['terminals']
                         if t['address'] == (a[1] if len(a) > 1 else '')), None)
            if term is None:
                refuse('hc get: no terminal %r' % (a[1:2] or ''), 1)
            record = dict(term)
            shell = os.environ.get('FAKE_APP_SHELL_ARGV')
            if shell is not None:
                try:
                    record['argv'] = json.loads(shell)
                except ValueError:
                    refuse('FAKE_APP_SHELL_ARGV is not a JSON array', 2)
            emit(record)
        if a[:1] == ['label']:
            state['label_calls'] = state.get('label_calls', 0) + 1
            nth = state['label_calls']
            die = os.environ.get('FAKE_APP_DIE_ON_LABEL', '')
            if die.isdigit() and nth == int(die):
                save()
                sys.exit(1)
            term = next((t for t in state['terminals']
                         if t['address'] == (a[1] if len(a) > 1 else '')), None)
            if term is None:
                refuse('hc label: no terminal %r' % (a[1:2] or ''), 1)
            pairs = [p.split('=', 1) for p in a[2:] if '=' in p]
            for k, v in pairs:
                term['labels'][k] = v
            dup = os.environ.get('FAKE_APP_LABEL_DUP', '')
            if dup.isdigit() and nth == int(dup):
                witness = next((t for t in state['terminals']
                                if t['address'] == 't1' and t is not term), None)
                if witness is not None:
                    for k, v in pairs:
                        witness['labels'][k] = v
            emit({'labelled': term['address']})
        refuse('hc: unsupported: %s' % ' '.join(a), 2)

    refuse('fake_herdr_app: unknown tool %r' % tool, 2)


if __name__ == '__main__':
    main()
