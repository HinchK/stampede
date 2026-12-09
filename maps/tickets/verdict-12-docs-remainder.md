---
id: VERDICT-12
title: "Documentation remainder: the grant path on record, three ADR amendments, the legacy guide's banner, the changelog, the dead geometry keys, the automation rule, two glossary terms"
type: wayfinder:doc
status: paused
assignee: arch
blocked_by: VERDICT-1, VERDICT-4, VERDICT-6, VERDICT-9
owns: SECURITY.md, CLAUDE.md, README.md, CONTEXT.md, CONTRIBUTING.md, CHANGELOG.md, docs/lib-guide.md, docs/user-guide.md, docs/legacy-user-guide.md, docs/adr/0011-multi-worker-floor-topologies-and-concurrency.md, docs/adr/0012-task-partitioning-and-disjoint-dispatches.md, docs/adr/README.md, swarm.config.toml, lib/config.sh, lib/setup.py, tests/test_setup.sh
parent: maps/verdict-trust.md
---

# VERDICT-12: the documentation remainder

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

Every statement the 2026-12-08 audit found stale is corrected, or carries a dated amendment. The changelog for this effort exists and is complete. The two terms this map introduced are in the glossary.

## Background

Line numbers are as of `main` at `5d13d85` unless a ticket says otherwise; re-grep at `96b2dd7`, the merge that landed the Cursor stack. The Cursor stack ([VERDICT-1](verdict-1-land-the-cursor-docs-stack.md)) fixed parts of items 4 and 6; each item says what remains.

1. **The grant path.** `SECURITY.md:53-56` and `:89-92`, and `CLAUDE.md:114`, say only a human moves a base branch. `loop-bot-herd.sh:1430-1435`: the supervisor promotes itself when autopilot is on and a grant is valid. `lib/cli/stampede-autopilot.sh:93` mints the grant. `lib/arbiter.sh:672` says "promotes run unattended for the TTL". By design since `cb2a1cf` (AUTOPILOT-1, 2026-11-07).
2. **ADR 0011** (`:54`, `:57`, `:98`, `:114`) promises relocation of cramped panes and a `replicas` key. `lib/layout_engine.sh:59-61` is `check_and_relocate_geometry() { return 0; }`. `replicas` exists nowhere. `swarm.config.toml:36-40` sets `enforce_floor` and `auto_relocate_cramped`, which nothing reads. `GEOM_MIN_*` are emitted (`lib/config.sh:220-221`) and consumed by nothing.
3. **ADR 0012** `:133` says stale leases are purged "during swarm status checks or startup". `lease_reconcile` (`lib/partition.sh:406`) is reachable only from the command line (`:488`). `:141` gives `suggest <ticket>`; the signature is `partition_suggest BASE_REF BRANCH [REPO_DIR]`.
4. **The panes.** The Cursor stack fixed `README.md` and `docs/user-guide.md`: both now name the `logs` tab. What remains here: `docs/legacy-user-guide.md` still has one "Ops" line. (The launcher's two proxy messages are [VERDICT-7](verdict-7-review-range-and-teardown-consent.md)'s.) The default layout is a `logs` tab, 2 by 2 (`herdr-loop-swarm.sh:469-475`, `:533-545`), and `troubleshooting.log` is tailed by the handoff pane.
5. **The legacy guide.** `docs/legacy-user-guide.md` is the only legacy file without an `ARCHIVED` banner (`HANDOFF.md:1` and `LEGACY.md:1` have one). Its `:8-9` and `:360` send readers to `README.md` for the architecture and the ADR index, which are now in `LEGACY.md:29` and `:226`.
6. **The lib guide.** The Cursor stack removed the phantom `owns_parse_ticket` and documented the three `providers_*` functions; an independent review found 157 of 157 named functions resolving in their cited module. What remains: every name the other tickets on this map hand over in their resolutions, the `--pr` sentence in item 10, and the guide's own bar (`docs/lib-guide.md:12`).
7. **The changelog.** `CHANGELOG.md` `[0.6.1]` lists `stampede worktree` and `stampede autopilot` under both `Added` and `Fixed`, and has two `### Fixed` headings (`:170`, `:208`). `[Unreleased]` is empty.
8. **The glossary's citations.** `CONTEXT.md:17` says briefs are written per seat; `lib/briefs.sh:125-129` writes one per template. `:80` cites a slug line that no longer exists; the real one is `loop-bot-herd.sh:121`. `:97` says "four read-only herdr calls"; `lib/mirror.sh:111-113` makes three.
9. **Two terms**, adopted at charting on 2026-12-08, not yet in the glossary:
   - **False Green**: a green Suite Gate result, or a `green` or `promoted` ledger row, that no real run produced. An aborted suite, a blocker not consulted, a reviewer skipped, an enqueue refused.
   - **Unattended Teardown**: a `down` that retires worktrees without the operator's confirmation.
10. **From the stack review (2026-12-08), all minor.** Line numbers are as of the merged stack, `96b2dd7`.
    - `LEGACY.md:189` says verify "exits 0 if all seats reach idle or done", against `lib/lifecycle.sh:737-748` and `herdr-loop-swarm.sh:661-664` and the stack's own ADR 0005 amendment.
    - `CONTEXT.md:49` says greens wait for a human to run drain; ADR 0014 §7 and `loop-bot-herd.sh:1432-1433` say otherwise under autopilot.
    - `docs/adr/README.md:24` drops the 2026-10-15 amendment date that the ADR 0014 header keeps.
    - `CLAUDE.md:54` omits `drain-queued` from the supervisor's command list (`loop-bot-herd.sh:1471`, `:1485`).
    - `CLAUDE.md:127-128`: the parenthetical naming `lib/cli/stampede-headless.sh` belongs on the previous sentence.
    - `docs/lib-guide.md:62` says reaching the base branch is a human act "with or without `--pr`"; with `--pr` the base branch does not move (`lib/arbiter.sh:694-706`).
    - `docs/adr/0005-preflight-matrix-and-seat-verification.md:67` says the launcher refuses a missing or non-runnable `TEST_CMD`; on a terminal it prompts first.
    - `examples/demo-repo/README.md:16-17` says nothing is ever pushed; `promote --pr` would push to that remote (`lib/arbiter.sh:697`).
    - `SECURITY.md:43` cites `VERSION` and `CHANGELOG.md` as receipts for tags; the receipt for a tag is `git tag`.
    - `docs/worktree-swarm.md:95` indents `"version": 2,` by two spaces against four for its siblings.

## Done-Criteria

1. `SECURITY.md` and `CLAUDE.md` say that only a human, or a supervisor holding a time-boxed grant that a human minted from a non-agent pane, moves a base branch. They say that grant issuance and expiry are in scope for reports.
2. Dated amendments, not rewrites, on ADR 0011 and ADR 0012, stating what the code does now. `docs/adr/README.md` is updated. The dead `[geometry]` keys are removed from `swarm.config.toml`, from `lib/setup.py`'s renderer and from the `GEOM_MIN_*` emits in `lib/config.sh`; `tests/test_setup.sh` stops asserting them.
3. The legacy guide gets the `ARCHIVED` banner, its links repointed, and its one "Ops" line corrected. (README and the user guide were fixed by the Cursor stack.)
4. `docs/lib-guide.md` at its truth bar: every name handed over by this map's tickets present, and the `--pr` sentence at `:62` corrected. (The phantom name and the three `providers_*` functions were fixed by the Cursor stack.)
5. `CHANGELOG.md`: the `[0.6.1]` duplicate removed, keeping the first copy's wording and merging the two Fixed sections. `[Unreleased]` has one bullet per ticket this map resolved, and none is missing. Check each resolved ticket on the map against the file.
6. `CONTEXT.md`: the three stale citations corrected; the two terms added as glossary entries (definition, implementation pointer, `_Avoid_` line), with no implementation detail.
7. `CONTRIBUTING.md` carries the standing rule for automation pull requests: one stack at a time; documentation and usage text only; a behaviour change closes the pull request.
8. Every item in Background item 10 is fixed, or left with a line in the resolution saying why.
9. `make check` is green and `make version-check` passes.

Out of scope: everything under "Out of scope" on the map, including the dead configuration exports other than `[geometry]`.

## Verification Step

```bash
grep -n 'only a human' SECURITY.md CLAUDE.md                              # each match carries the grant clause
grep -rn 'GEOM_MIN\|enforce_floor\|auto_relocate_cramped' lib swarm.config.toml tests   # expect no output
head -3 docs/legacy-user-guide.md | grep -c ARCHIVED                      # 1
grep -n 'False Green\|Unattended Teardown' CONTEXT.md                     # present
grep -c '^### Fixed' CHANGELOG.md | head -1                               # counted against the versions that have one
make check && make version-check
```
