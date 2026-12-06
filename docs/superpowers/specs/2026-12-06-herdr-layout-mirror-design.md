# Design Document: Herdr Layout Mirror (`stampede mirror`)

**Date:** 2026-12-06

**Status:** APPROVED (no amendments; operator sign-off 2026-12-06 — §8 binds)

**Authors:** Coordinator (ZCode) & Operator (HinchK)

**Target:** `stampede` — one new command, `stampede mirror`. Verified against `herdr` 0.9.5
(socket protocol 22), Herdr.app 0.1.20 (`herdr-app`) and herdr-core 0.1.23 (`hc`).

---

## 1. Intent and Why

Stampede seats its swarms in `herdr`, the terminal multiplexer. Herdr.app is a second, separate
system: its own window, its own core (`hc`), its own sockets. A terminal started in one never
appears in the other, so a swarm that lives in the `herdr` TUI is invisible in Herdr.app.

This design adds one command for a CLI user. It copies a `herdr` workspace's layout into
Herdr.app, so the same structure is there to work in.

The copy is **idle shells only** (operator decision, 2026-12-06): a space, the same tabs, and the
same panes in the same places. Each pane is a login shell in that pane's folder. Nothing runs and
nothing moves. The `herdr` workspace is only read.

Making stampede itself seat natively on `hc` — so new swarms appear in Herdr.app with no mirror —
is a separate design. It touches about 100 `herdr` call sites in 16 files and is not started here.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals

- **G1 — Same structure.** One Herdr.app space named after the workspace, one tab per tab in the
  same order with the same names, and the same panes in the same places (split directions).
- **G2 — Idle shell per pane.** Every copied pane is a login shell in the source pane's folder.
- **G3 — Fail closed.** Every check runs before the first write. Any refusal creates nothing.
- **G4 — Never twice.** A second mirror of the same workspace is refused until the first is gone.
- **G5 — Hermetic tests.** The suite runs with stubs on `PATH` and never reaches a real `herdr`,
  Herdr.app or core.

### Non-Goals

- Running anything: agents, log views, the supervisor, or any command.
- Moving or re-launching a process. A terminal cannot move between the two systems.
- Split sizes. `pane.split` takes no ratio, so panes are Herdr's even splits.
- An undo or `--replace` command. Closing the space in Herdr.app is the undo.
- Pane names. A copied name such as `supervisor` would sit over an idle shell.
- A `--focus` flag. The new space is one click away in the sidebar.
- Resuming a half-built mirror.
- Choosing the workspace by directory, or mirroring several at once.
- Any write to `seats.json`, `.herdr-swarm/`, or the target repository.
- The native `hc` backend for stampede itself.

### Anti-Goals

- **Read-only on `herdr`.** The mirror issues only `workspace list`, `tab list`, `pane list` and
  `pane layout`.
- **Never closes.** No `space.close`, `tab.close`, `pane.close`, `hc kill` or `hc rm`.
- **Never types.** No `hc send`, `pane run` or `send-keys`. A folder is set only by the program's
  own start-up arguments.
- **Explicit targets only.** Every write names its space, tab or pane by an id that came from a
  response or from `herdr-app ls`. The mirror never relies on what is focused or shown.
- **The user's view is left alone.** Every creating command passes `--focus false`. Herdr itself
  shows a new space only when it has none to show.
- **Silent degradation is forbidden.** Output the mirror cannot read, or a count that does not
  match, is a failure, never a warning.

---

## 3. Approaches Considered

Evidence for each claim is in Appendix A.

- **A. Split replay with Herdr.app commands (proposed).** Read each tab's layout and replay it
  with `pane.split`. It reproduces any arrangement, stampede-made or hand-made. It costs one
  extra read per multi-pane tab and one small pure planner.
- **B. Labelled `hc run` shells (rejected).** `hc run --cwd` sets a folder exactly, and the app
  adopts the shell through `herdr.space` and `herdr.tab` labels. But the app chooses the place: a
  probe showed four shells become one half-width pane and three shrinking columns (A.1). A 2×2
  swarm tab would turn into slivers.
- **C. Fixed grid by pane count (rejected).** No layout read and no planner. It is right only for
  tabs shaped like stampede's own. A three-pane tab or a hand-arranged one comes out different, so
  it is a restyle and not a mirror.
- **D. Writing the app's layout document through the core (rejected).** The core keeps spaces and
  tabs as an opaque document. The app's own guide says to change structure with commands. Writing
  the document directly puts the user's whole layout at risk.
- **How a split pane gets its folder.** A plain split inherits the folder of the pane it split
  (A.4). Typing `cd` into the fresh shell was rejected: it races with shell start-up and leaves
  the launch folder wrong. `terminal.open --folder` was rejected: it places relative to the
  focused pane. Proposed: an `--argv` wrapper that sets the folder before the shell starts (A.5).
- **How "already mirrored" is recorded.** A receipt file under `.herdr-swarm/` would be a second
  ledger that can drift from what runs. A label is an exact query (A.6).
- **One Python module for the whole command.** Considered, because it would remove the
  bash/jq/Python seam. Not chosen: every other `stampede` command is a bash module and `jq` is
  already a hard dependency. Only the planner needs more than `jq`.

---

## 4. Proposed Technical Specification & Invariants

### A. Command surface

```
stampede mirror <herdr-workspace-id> [--dry-run]
```

- The workspace id is required and is the only positional argument (for example `w2C`).
- The command needs no target repository and works from any directory.
- It runs by default. `--dry-run` prints the plan and stops.
- Exit codes: `0` success (or a printed dry run), `1` any refusal or failure, `2` usage (no id,
  more than one positional, unknown flag). `-h` and `--help` print the usage and exit `0`.
- Output uses the existing `say`, `note`, `warn`, `good` and `bad` helpers from `lib/common.sh`.
  Refusals go to stderr, one line each, and say what to do.
- The shell code runs under `/bin/bash` 3.2, the platform floor: no associative arrays, no
  `mapfile`, no `${var,,}`. Every external command's exit status is checked explicitly.

### B. Order of work

1. Check the tools, in both modes: `jq`, `herdr`, `herdr-app` and `hc` are on `PATH`, and
   `resolve_python` (`lib/pyenv.sh`) finds an interpreter. A missing tool exits `1` and names it.
2. Read the source (C) and check it is consistent.
3. Compute the plan (D).
4. Check Herdr.app (E.1). Skipped by `--dry-run`.
5. Print the plan (F.1).
6. `--dry-run` stops here and prints that nothing was created and that Herdr.app was not checked.
7. Build (E.2), then verify (F.2).

A refusal at any step exits `1` with nothing created.

### C. Read (`herdr`, read-only)

| Command | Result read |
|---|---|
| `herdr workspace list` | `.result.workspaces[]`: `workspace_id`, `label` |
| `herdr tab list --workspace <id>` | `.result.tabs[]`: `tab_id`, `number`, `label`, `pane_count` |
| `herdr pane list --workspace <id>` | `.result.panes[]`: `pane_id`, `tab_id`, `foreground_cwd`, `cwd` |
| `herdr pane layout --pane <pane>` | `.result.layout`: `area`, `panes[]`, `splits[]` |

The `herdr` CLI prints `{"id", "result"}` on success and exits `0`. On an error, including a
server that does not answer, it prints on stderr and exits non-zero (A.8).

Rules:

- **Workspace.** The id must be in `workspace list`. If it is not, exit `1` and list the ids and
  labels that do exist. A workspace with no tabs is a refusal.
- **Tabs** are ordered by `number`.
- **Pane count (review finding 3).** For every tab, the number of panes whose `tab_id` is that tab
  must equal the tab's `pane_count`, and every pane's `tab_id` must be a listed tab. A difference
  means the layout changed while it was read: exit `1` and say "run again".
- **Folder (review finding 2).** A pane's folder is `foreground_cwd` when that field is non-empty,
  otherwise `cwd`. In a healthy swarm both hold the same folder. They differ after a typed `cd`
  in a shell that does not report its folder, which is how stampede recovers a tab anchor
  (`lib/seating.sh:159`). `foreground_cwd` is the real path, so a link shows as its target.
- **Folder must exist.** A pane with no folder, or with a folder that is not a directory, is a
  refusal naming the pane and the path.
- **Layout** is read once for each tab that has more than one pane, using the first pane of that
  tab as `pane list` returns them. The set of `pane_id` in the layout must equal that tab's panes.
  A difference means the layout changed while it was read: exit `1`.
- **Unreadable output.** Anything that does not parse, or that lacks these keys, exits `1` and
  names the command.

### D. Plan (`lib/mirror_plan.py`, a pure function)

The planner does no I/O. It reads one JSON object on stdin and writes one JSON object on stdout.
It exits `1` with a one-line reason on stderr when the layout is malformed.

A tab with one pane never reaches the planner. Its plan is that pane as `root` and no splits.

Input: `{"layout": <the tab's layout>, "folders": {<pane_id>: <folder>, …}}`.

Output: `{"root": {"pane", "folder"}, "splits": [{"base", "direction", "pane", "folder"}, …]}`.

`root` is the pane at the tab's top-left. Each split means: split the pane copied from `base` in
`direction`; the new pane stands for source pane `pane`.

Algorithm. All values are integers from the layout; no tolerance is needed (A.8, A.11).

1. Sort `splits` by area (`width × height`), largest first. A parent is always larger than its
   children, so this order is parents before children. Equal areas keep the order of `splits[]`,
   which is herdr's own order, so the result is the same on every run.
2. The parent of a split is the smallest split whose rect strictly contains it. The one split
   with no parent is the root, and its rect must equal `area`. Anything else is malformed.
3. A split divides its rect by herdr's own rule. The first child takes `size × ratio` cells,
   rounded half away from zero on herdr's 32-bit product, on the left (`right`) or the top (`down`);
   the second child takes the rest. Python's own `round` rounds half to even and is wrong here:
   with a 25-cell height and ratio 0.5 it gives 12 where herdr gives 13, and the planner then
   refuses a healthy tab (A.11). A child split whose rect starts at the parent's origin is the
   first child. Any other child split is the second. When a child is itself a split, that split's
   rect is used as it is.
4. A region with no split in it is a leaf. Its pane is the one whose rect starts at the region's
  origin. herdr only ever shrinks a pane rect by one cell and never moves it.
5. The first leaf of a split is found by following first children until a leaf.
6. `root` is the first leaf of the root split. For each split in order: `base` is its first leaf,
   and `pane` is the first leaf of its second child's region.

Malformed means any of: no root, more than one root, a root rect that differs from `area`, two
splits on one side of a split, a leaf with no pane, or two panes at one leaf. Each exits `1`.

### E. Build (Herdr.app)

A **label** is a small tag stored on a terminal. Herdr.app adds its own (`herdr.space`,
`herdr.tab`, `herdr.seen`, `where`). The mirror never writes those. It writes two on every
terminal it creates:

- `stampede.mirror.ws=<herdr workspace id>`
- `stampede.mirror.pane=<source pane id>`

**E.1 Herdr.app checks (skipped by `--dry-run`)**

- `herdr-app status` exits `0`. If not: exit `1` with "Herdr.app has no open window — open it and
  run again".
- `hc ls --json` exits `0`.
- `hc ls --label stampede.mirror.ws=<id> --json` returns no live terminal. If it returns any,
  exit `1`, name where they are, and say to close that space in Herdr.app first.

**E.2 Steps**

1. `herdr-app do space.new --name <space name> --folder <folder of the first tab's root pane>
   --tab <first tab's name> --focus false`. The first tab is the one with the lowest `number`.
   The space name is the workspace's label and the tab name is that tab's label. An empty name is
   omitted: Herdr then names a space after its first terminal's folder and a tab by its position.
   Tabs are created in `number` order, so those positions match.
2. **Label that terminal at once** (review finding 1): `hc label <terminal>
   stampede.mirror.ws=<id> stampede.mirror.pane=<root pane of the first tab>`.
3. For each further tab, in order: `herdr-app do tab.new --space <space id> --name <tab name>
   --folder <folder of that tab's root pane> --focus false`, then label its terminal at once.
4. One `herdr-app ls` gives each tab's root pane: the pane of the terminal that creation
   returned. One `hc get <first root terminal> --json` gives the app's own shell as `argv` (here
   `/bin/zsh -l`). An empty `argv` exits `1`.
5. For each tab, for each planned split in order:
   - `herdr-app do pane.split <json>` where `<json>` is built by `jq`:
     `{"direction": <direction>, "pane": <pane copied from base>, "argv": [...]}`.
   - `argv` is `["/bin/sh", "-c", "cd -- \"$1\" && shift && exec \"$@\"", "sh", <folder>]`
     followed by the app's shell `argv`. The folder travels as one argument and is never joined
     into a command string.
   - Label the returned terminal at once.
6. Verify (F.2).

`space.new` and `tab.new` return `{"space", "tab", "terminal"}`. `pane.split` returns
`{"pane", "terminal"}` (A.2 to A.4). A non-zero exit, an `error` object, or a missing key fails
the run.

**When a step fails**

The run stops and exits `1`. The labels already written stay. The message names the space and its
id, says how many of the panes were created, and prints the ready command to close it (item 7 of
the review):

```
herdr-app do space.close --id <space id> --confirmed true
```

The mirror never runs that command. The next run is refused until the space is closed, because
its terminals still carry the label.

### F. Output and verification

**F.1 Plan** (always printed before anything is created)

```
▸ Mirror herdr w2C → Herdr.app
  space  stampede          (from w2C)
  tab    herd              4 panes
    root   w2C:p1      /Users/x/repo
    split  w2C:p1  right → w2C:p2   /Users/x/repo/.herdr-swarm/worktrees/arch-1
    split  w2C:p1  down  → w2C:p4   /Users/x/repo
    split  w2C:p2  down  → w2C:p3   /Users/x/repo/.herdr-swarm/worktrees/arch-2
  tab    ops               2 panes
    root   w2C:p5      /Users/x/repo
    split  w2C:p5  right → w2C:p6   /Users/x/repo/.herdr-swarm/worktrees/helper
  tab    logs              1 pane
    root   w2C:p7      /Users/x/repo
```

**F.2 Verification**

`hc ls --label stampede.mirror.ws=<id> --json` must return exactly one live terminal per source
pane. Any other count exits `1` with the same failure message as above. On success the command
prints one line per pane (`✓ w2C:p2 → t2c   stampede / herd`) and a last line with the count and
the space name and id.

### G. Invariants

1. The only `herdr` calls are the four reads in C. The only other reads are `herdr-app status`,
   `herdr-app ls`, `hc get` and `hc ls`.
2. The only writes are `space.new`, `tab.new`, `pane.split` and `hc label`.
3. Every terminal is labelled immediately after the command that creates it.
4. At most one mirror of a workspace exists at a time (E.1 plus invariant 3).
5. No file is written in the target repository or in `.herdr-swarm/`.

---

## 5. Testing

One suite, `tests/test_mirror.sh`, run by `make test` under `/bin/bash`. It puts stubs on `PATH`
the way `tests/test_quota.sh` stubs `curl`.

**Stubs**

- `herdr`: the shared `tests/lib/fake_herdr.py` gains one behaviour. `pane layout` returns a
  layout seeded in its state for that pane's tab, and today's default otherwise. No other suite
  changes.
- `herdr-app` and `hc`: one new `tests/lib/fake_herdr_app.py` behind two shim names. State is in
  `$FAKE_APP_STATE` and every call is logged to `$FAKE_APP_LOG`. Ids are monotonic and never
  reused. A `do` command that creates returns the shapes in A.2 to A.4. `hc ls --label` is an
  exact match on every label given, live terminals only. A split of an unknown pane fails, so a
  wrong base pane is caught. Two toggles: `FAKE_APP_WINDOW_CLOSED=1` makes `status` exit non-zero,
  and `FAKE_APP_FAIL=<command>` makes that `do` command fail once.

**Planner cases** (direct calls on hand-built JSON)

1. A 2×2 tab.
2. Three panes: one tall pane on the left, two on the right.
3. A nested `right` split on the first side.
4. Gapped rects: pane widths and heights one cell smaller.
5. Malformed: a leaf with no pane.
6. Malformed: two panes at one leaf.
7. Malformed: a root rect that differs from `area`.
8. Rounding: a 25-cell height split `down` at ratio 0.5. The second pane starts at row 13, not 12.

**End-to-end cases**

1. **Happy path.** Three tabs of four, two and one panes. The log must equal the exact ordered
   sequence: `space.new`, its `hc label`, `tab.new`, its label, `ls`, `get`, each `pane.split`
   followed by its label.
2. **Tab order.** Tabs returned out of order are created in `number` order.
3. **Odd folder names** (review finding 4). A folder with a space, an apostrophe and a leading
   dash arrives as exactly one `argv` element, byte for byte.
4. **Folder field** (review finding 2). A pane with both fields uses `foreground_cwd`. A pane with
   only `cwd` uses it.
5. **Label timing** (review finding 1). After each creating command, the next log line is its
   `hc label`.
6. **Mid-build failure** (review finding 1). `FAKE_APP_FAIL=pane.split` on the second split: exit
   `1`, the labels already written stay, the message holds the space id and the close command,
   and a second run is refused as already mirrored.
7. **Verify failure.** A created terminal that is not live gives exit `1`.
8. **Dry run.** The plan prints, and the Herdr.app stub's log stays empty.
9. **Refusals.** Each exits `1` and leaves the Herdr.app stub's log empty: unknown workspace,
   `herdr` not answering, a workspace with no tabs, a pane with no folder, a folder that does not
   exist, a `pane_count` mismatch (review finding 3), a layout that disagrees with `pane list`, the
   window closed, already mirrored, a malformed layout.
10. **Usage.** No id, two positionals and an unknown flag exit `2`. `--help` exits `0`.

**Mutation checks** (receipts in the ticket, because green alone is not evidence)

- Reverse the planner's sort: case "2×2" must fail.
- Remove the `pane_count` comparison: its refusal case must fail.
- Move labelling to the end of the build: "Label timing" and "Mid-build failure" must fail.
- Use Python's own `round` in the planner: the rounding case must fail.

**Gate.** `make check` is green under `/bin/bash`, and CI is green on the pull request with both
legs read step by step.

**Live receipts** (required before the ticket is resolved)

- **R1.** A real `herdr pane layout` capture from a live stampede tab, pasted into the ticket. It
  must show `splits[].rect` as whole regions and pane rect origins equal to their region origins.
  This closes the one thing never observed live (A.10).
- **R2.** A real run on a live swarm workspace: `hc ls --label stampede.mirror.ws=<id> --json`
  returns one live terminal per source pane, and a `herdr-app shot` shows the same arrangement as
  the TUI.

---

## 6. Files and riders

| File | Role |
|---|---|
| `lib/cli/stampede-mirror.sh` | Thin wrapper: arguments and help. `stampede_cmd_mirror`. |
| `lib/mirror.sh` | Policy: preflight, read, build, verify, output. |
| `lib/mirror_plan.py` | The planner. Standard library only. |
| `tests/test_mirror.sh` | The suite. |
| `tests/lib/fake_herdr_app.py` | The fake app and core. |
| `tests/lib/fake_herdr.py` | One new behaviour: `pane layout`. |
| `Makefile` | `py_compile` list gains `lib/mirror_plan.py` and `tests/lib/fake_herdr_app.py` (item 8 of the review). |

`bin/stampede` does not change: it dispatches `lib/cli/stampede-<cmd>.sh` by convention.

**Riders that ride with the code**

- `CHANGELOG.md`: one `[Unreleased]` entry under Added.
- `docs/lib-guide.md`: a row and a section for each new module, and its file counts updated. Its
  truth bar is that every public function is named and the coverage table equals `ls`.

**Riders the house rules require (`CONTRIBUTING.md`)**

- One ADR in `docs/adr/` for the three decisions: a mirror creates new terminals and never moves
  or re-launches; labels are the record; splits are replayed.
- One `CONTEXT.md` entry, "Layout Mirror", with its `_Avoid_` line: never move or re-launch a
  process, never close, never write `seats.json`.

**After approval:** cut one ticket (`MIRROR-1`) from this spec, then write the implementation plan.

---

## 7. Summary of proposed decisions

1. `stampede mirror <herdr-workspace-id> [--dry-run]` copies one workspace's layout into Herdr.app
   as idle shells.
2. The arrangement is reproduced by replaying each tab's splits with `pane.split` (Approach A).
3. Each split pane gets its folder from an `--argv` wrapper. Nothing is ever typed.
4. Every created terminal carries `stampede.mirror.ws` and `stampede.mirror.pane` labels, written
   immediately after creation. They are the record and the "already mirrored" check.
5. A pane's folder is `foreground_cwd`, else `cwd`.
6. The run refuses on any inconsistency, including a layout that changes while it is read.
7. There is no undo, no `--focus` and no pane names.

**Open for the operator**

- Decision 2 assumes Approach A, the recommendation. The question was asked twice without an
  answer. The review's verdict was written under this assumption, and the operator then asked to
  proceed with that verdict. Choosing Approach C instead deletes the layout read and the planner.
- The command runs by default and has no undo. Both were proposed defaults and were not
  overruled.

Both are settled in §8.

---

## 8. Operator Sign-off (2026-12-06)

Approved by HinchK with the word `approve`, with no amendments, against the draft text that is
committed as `c5d872b` (sha256 prefix `3d34382b20f9738f`). §1–§7 stand as proposed except where
this section says otherwise; **where this section and §1–§7 differ, this section binds.**

### What the approval settles

1. **Approach A, split replay, is the arrangement** (closes the first open item of §7). Decision
   2 is no longer an assumption. Approach C is not built.
2. **The command runs by default and has no undo** (closes the second open item of §7).
   `--dry-run` prints the plan and builds nothing.
3. **The review's verdict stands as executed.** Findings 1–6 are in the spec. Findings 7 and 8
   ride with the code (§4.E.2 and §6).
4. **The two house-rule riders stand** (§6: one ADR, one `CONTEXT.md` entry). They were added
   beyond the review's verdict and were not struck.

### What the approval does not cover

It covers this spec and the implementation plan written from it. It is not a word to push or to
merge: the code lands as `MIRROR-1` on a task branch through a pull request
(`CONTRIBUTING.md`, git safety rule 4). The native `hc` backend (§2, Non-Goals) stays a separate
spec that nobody has started.

Implementation cut: `MIRROR-1`.

---

## Appendix A. Evidence

All from 2026-12-06 on this machine. The probe used one scratch space in Herdr.app, created with
`--focus false` and closed afterwards. One residue remains: `stampede-probe` in the app's list of
recent spaces.

- **A.1 Default placement.** Three `hc run` shells labelled `herdr.space` and `herdr.tab` joined a
  tab that held one pane. `herdr-app shot` showed one pane about half the tab wide and three
  columns to its right, each narrower than the last.
- **A.2** `herdr-app do space.new --name stampede-probe --folder /tmp/stampede-probe.73gaGZ/work
  --tab probe --focus false` returned `{"space": "spb02623c413f92a88d5c21658da54a18f",
  "tab": "tb82fa6446eeaca32eaa6018a895bd2aeb", "terminal": "t25"}`. `herdr-app ls` still showed
  the user's space as `active: true`.
- **A.3** `herdr-app do tab.new --space spb02623c413f92a88d5c21658da54a18f --name probe2 --folder
  /tmp/stampede-probe.73gaGZ/work2 --focus false` returned
  `{"space": "spb02623c413f92a88d5c21658da54a18f",
  "tab": "tbfd39325ec7459d48192ef35077c81a38", "terminal": "t29"}`.
- **A.4** `herdr-app do pane.split --pane p2e63dd25cd7de50c88a4b27601a7046f --direction down`
  returned `{"pane": "pa03a030a3c6860e4782fa39d11acc7fe", "terminal": "t2b"}`. `hc get t2b`
  showed `cwd` equal to the split pane's folder and `argv` equal to `["/bin/zsh", "-l"]`. The
  split pane kept the top part.
- **A.5** `herdr-app do pane.split --pane p893b50f9833dc58cca77cb6ffae2832f --direction down` with
  `argv` `["/bin/sh", "-c", "cd -- \"$1\" && shift && exec \"$@\"", "sh",
  "/tmp/stampede-probe.73gaGZ/work", "/bin/zsh", "-l"]` returned
  `{"pane": "p3348ea9b959c93cd75ac8015bc8f8a1e", "terminal": "t2d"}`. `hc get t2d --json` showed
  `foreground.cwd` as `/private/tmp/stampede-probe.73gaGZ/work`, and its prompt showed that
  folder.
- **A.6** `hc label t2b stampede.mirror.ws=w2C stampede.mirror.pane=w2C:p1` exited `0`.
  `hc ls --label stampede.mirror.ws=w2C --json` returned exactly the three labelled terminals,
  and `hc get` showed them under `labels`.
- **A.7** `herdr-app do space.close --id spb02623c413f92a88d5c21658da54a18f --confirmed true`
  returned `{"ok": true}` and ended the space's terminals. Recorded only for the hint in E.2. The
  mirror never runs it.
- **A.8 `herdr` 0.9.5 source.**
  - `src/layout.rs`: `split_rect` gives the first child `round(size × ratio)` cells and the second
    the rest. `collect_splits` records each split's whole region as `area`.
  - `src/app/api/panes.rs`: `pane_layout_snapshot` puts that `area` in the split's `rect`, and
    passes pane rects through `apply_pane_chrome`.
  - `src/ui/panes.rs`: `apply_pane_chrome` shrinks a pane's width or height by one cell for gaps.
    It never moves the origin.
  - `src/app/creation.rs`: a pane's `cwd` comes from the terminal runtime. `foreground_cwd` is the
    folder of the process group in the foreground.
  - `src/cli.rs`: `print_response` prints the response on stdout for exit `0`, and on stderr for
    exit `1`.
- **A.9** `herdr api schema` (protocol 22): result keys `.result.workspaces`, `.result.tabs`,
  `.result.panes` and `.result.layout`. `TabInfo.pane_count` is required. `PaneInfo.cwd` and
  `PaneInfo.foreground_cwd` are optional. `PaneLayoutSplit` has `id`, `direction`, `ratio` and
  `rect`.
- **A.10 Never observed live.** No real `herdr pane layout` was captured, because the session ran
  outside Herdr and the `herdr` skill forbids reading it from there. C and D rest on A.8, A.9 and
  A.11. Receipt R1 closes this.
- **A.11 Planner check.** A throwaway port of herdr's `split_rect`, snapshot and gap shrink
  (`src/layout.rs`, `src/ui/panes.rs`) generated 2,000 random tab layouts: 2 to 8 panes, five tab
  sizes from 61×17 to 200×50, ratios from 0.1 to 0.9, gapped pane rects. 703 were skipped as too
  cramped for a real tab. The algorithm in D, with herdr's rounding, recovered all 1,297 others.
  The replay rebuilt the same tree, no two copied panes overlapped, and every pair of panes kept at
  least one relation it had. With Python's own `round`, 182 of the 1,297 were refused. The script
  was deleted afterwards. It is not product code.
