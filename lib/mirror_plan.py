#!/usr/bin/env python3
"""lib/mirror_plan.py — the layout-mirror planner (MIRROR-1, spec §4.D).

Pure: one JSON object on stdin, one on stdout, no other I/O, standard
library only. Input:

    {"layout": <one tab's `herdr pane layout` .result.layout>,
     "folders": {<pane_id>: <folder>}}

Output:

    {"root": {"pane", "folder"},
     "splits": [{"base", "direction", "pane", "folder"}, ...]}

`root` is the pane at the tab's top-left. Each split means: split the pane
copied from `base` in `direction`; the new pane stands for source pane
`pane`. Exit 1 with one line on stderr when the layout is malformed.

herdr 0.9.5 sizes the first child of a split by (src/layout.rs, split_rect):

    ((size as f32) * ratio).round()

Both operands and the product are 32-bit floats, and Rust's `round` goes
half away from zero. Python's own `round` goes half to even and is wrong
here: with a 25-cell height and ratio 0.5 it gives 12 where herdr gives
13, and the planner would then refuse a healthy tab (spec A.11).
"""
import json
import math
import struct
import sys


class Malformed(Exception):
    """a layout the planner refuses to replay"""


def f32(value):
    """the nearest 32-bit float — the arithmetic herdr does"""
    return struct.unpack('f', struct.pack('f', value))[0]


def first_size(size, ratio):
    """the first child's cells along the split axis, by herdr's rule"""
    return int(math.floor(f32(f32(size) * f32(ratio)) + 0.5))


def _integer(value, what):
    if isinstance(value, bool) or not isinstance(value, int):
        raise Malformed('%s is not an integer' % what)
    return value


def _rect(value, what):
    if not isinstance(value, dict):
        raise Malformed('%s is not a rect' % what)
    return {k: _integer(value.get(k), '%s.%s' % (what, k))
            for k in ('x', 'y', 'width', 'height')}


def _area(rect):
    return rect['width'] * rect['height']


def _contains(outer, inner):
    """outer holds inner without sticking out; equal edges are fine"""
    return (outer['x'] <= inner['x'] and outer['y'] <= inner['y'] and
            inner['x'] + inner['width'] <= outer['x'] + outer['width'] and
            inner['y'] + inner['height'] <= outer['y'] + outer['height'])


def _halves(rect, direction, ratio):
    """the two child regions of a split, by herdr's own rounding"""
    if direction == 'right':
        first = first_size(rect['width'], ratio)
        return ({'x': rect['x'], 'y': rect['y'],
                 'width': first, 'height': rect['height']},
                {'x': rect['x'] + first, 'y': rect['y'],
                 'width': rect['width'] - first, 'height': rect['height']})
    if direction == 'down':
        first = first_size(rect['height'], ratio)
        return ({'x': rect['x'], 'y': rect['y'],
                 'width': rect['width'], 'height': first},
                {'x': rect['x'], 'y': rect['y'] + first,
                 'width': rect['width'], 'height': rect['height'] - first})
    raise Malformed('a split has an unknown direction %r' % (direction,))


def _read(layout):
    if not isinstance(layout, dict):
        raise Malformed('the layout is not an object')
    panes_in, splits_in = layout.get('panes'), layout.get('splits')
    if not isinstance(panes_in, list) or not isinstance(splits_in, list):
        raise Malformed('the layout lacks panes or splits')
    panes = []
    for p in panes_in:
        if not isinstance(p, dict):
            raise Malformed('a pane is not an object')
        pid = p.get('pane_id')
        if not isinstance(pid, str) or not pid:
            raise Malformed('a pane has no pane_id')
        panes.append((pid, _rect(p.get('rect'), 'pane %s rect' % pid)))
    splits = []
    for s in splits_in:
        if not isinstance(s, dict):
            raise Malformed('a split is not an object')
        direction, ratio = s.get('direction'), s.get('ratio')
        if direction not in ('right', 'down'):
            raise Malformed('a split has no direction')
        if isinstance(ratio, bool) or not isinstance(ratio, (int, float)):
            raise Malformed('a split has no ratio')
        splits.append({'id': s.get('id'), 'direction': direction,
                       'ratio': ratio,
                       'rect': _rect(s.get('rect'), 'split rect')})
    return _rect(layout.get('area'), 'area'), panes, splits


def plan(layout, folders):
    """the replay plan for one tab, or Malformed"""
    tab_area, panes, splits = _read(layout)

    # Parents before children: a parent is always larger than its children,
    # so largest area first. Equal areas keep the order of splits[], which
    # is herdr's own preorder, so the plan is the same on every run.
    order = sorted(splits, key=lambda s: -_area(s['rect']))

    roots = []
    for s in order:
        parents = [p for p in order
                   if p is not s and _area(p['rect']) > _area(s['rect'])
                   and _contains(p['rect'], s['rect'])]
        if not parents:
            roots.append(s)
            continue
        s['parent'] = min(parents, key=lambda p: _area(p['rect']))
    if not roots:
        raise Malformed('no root split')
    if len(roots) > 1:
        raise Malformed('more than one root split')
    root = roots[0]
    if root['rect'] != tab_area:
        raise Malformed('the root split is not the tab area')

    # Each split's place in its parent, and only one split per side.
    for s in order:
        if s is root:
            continue
        parent = s['parent']
        first, second = _halves(parent['rect'], parent['direction'],
                                parent['ratio'])
        if s['rect'] == first:
            s['side'] = 1
        elif s['rect'] == second:
            s['side'] = 2
        else:
            raise Malformed('split %r is on neither side of its parent'
                            % (s['id'],))
        for other in order:
            if other is s or other.get('parent') is not parent:
                continue
            if other.get('side') == s['side']:
                raise Malformed('two splits on one side of split %r'
                                % (parent['id'],))

    def split_at(region):
        for s in order:
            if s['rect'] == region:
                return s
        return None

    def first_leaf(region):
        """follow first children until a region with no split in it"""
        s = split_at(region)
        if s is None:
            return region
        first, _second = _halves(region, s['direction'], s['ratio'])
        return first_leaf(first)

    def leaf_regions(region, out):
        s = split_at(region)
        if s is None:
            out.append(region)
            return
        first, second = _halves(region, s['direction'], s['ratio'])
        leaf_regions(first, out)
        leaf_regions(second, out)

    def leaf_pane(region):
        """the pane of a leaf: herdr only shrinks pane rects, never moves
        them, so the pane's rect starts at the region's origin"""
        starts = [pid for pid, r in panes
                  if r['x'] == region['x'] and r['y'] == region['y']
                  and _contains(region, r)]
        if not starts:
            raise Malformed('a leaf at %d,%d has no pane'
                            % (region['x'], region['y']))
        if len(starts) > 1:
            raise Malformed('two panes at the leaf at %d,%d'
                            % (region['x'], region['y']))
        return starts[0]

    regions = []
    leaf_regions(tab_area, regions)
    claimed = set(leaf_pane(region) for region in regions)
    outside = [pid for pid, _r in panes if pid not in claimed]
    if outside:
        raise Malformed('pane %s is outside the split tree' % outside[0])

    def folder(pid):
        f = folders.get(pid)
        if not isinstance(f, str) or not f:
            raise Malformed('no folder for pane %s' % pid)
        return f

    root_pane = leaf_pane(first_leaf(root['rect']))
    placed = {'root': {'pane': root_pane, 'folder': folder(root_pane)},
              'splits': []}
    for s in order:
        first, second = _halves(s['rect'], s['direction'], s['ratio'])
        base = leaf_pane(first_leaf(first))
        pane = leaf_pane(first_leaf(second))
        placed['splits'].append({'base': base, 'direction': s['direction'],
                                 'pane': pane, 'folder': folder(pane)})
    return placed


def main():
    try:
        request = json.load(sys.stdin)
    except ValueError:
        print('mirror_plan: the request is not JSON', file=sys.stderr)
        return 1
    if not isinstance(request, dict) or 'layout' not in request \
            or 'folders' not in request:
        print('mirror_plan: the request needs a layout and folders',
              file=sys.stderr)
        return 1
    if not isinstance(request['folders'], dict):
        print('mirror_plan: folders is not an object', file=sys.stderr)
        return 1
    try:
        placed = plan(request['layout'], request['folders'])
    except Malformed as exc:
        print('mirror_plan: %s' % exc, file=sys.stderr)
        return 1
    json.dump(placed, sys.stdout)
    print()
    return 0


if __name__ == '__main__':
    sys.exit(main())
