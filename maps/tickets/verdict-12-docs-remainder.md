---
id: VERDICT-12
title: "Documentation remainder: the grant path on record, three ADR amendments, the legacy guide's banner, the changelog, the dead geometry keys, the automation rule, two glossary terms"
type: wayfinder:doc
status: backlog
assignee: arch
blocked_by: VERDICT-1, VERDICT-4, VERDICT-6, VERDICT-9
owns: SECURITY.md, CLAUDE.md, README.md, CONTEXT.md, CONTRIBUTING.md, CHANGELOG.md, docs/lib-guide.md, docs/user-guide.md, docs/legacy-user-guide.md, docs/adr/0011-multi-worker-floor-topologies-and-concurrency.md, docs/adr/0012-task-partitioning-and-disjoint-dispatches.md, docs/adr/README.md, swarm.config.toml, lib/config.sh, lib/setup.py, tests/test_setup.sh
parent: maps/verdict-trust.md
---

# VERDICT-12: the documentation remainder

## Intended Outcome

Every statement the 2026-12-08 audit found stale is corrected, or carries a dated amendment. The changelog for this effort exists and is complete. The two terms this map introduced are in the glossary.

## Background

Line numbers are as of `main` at `5d13d85`. The Cursor stack ([VERDICT-1](verdict-1-land-the-cursor-docs-stack.md)) fixes none of the following; it was checked against its own cumulative diff.

1. **The grant path.** `SECURITY.md:53-56` and `:89-92`, and `CLAUDE.md:114`, say only a human moves a base branch. `loop-bot-herd.sh:1430-1435`: the supervisor promotes itself when autopilot is on and a grant is valid. `lib/cli/stampede-autopilot.sh:93` mints the grant. `lib/arbiter.sh:672` says "promotes run unattended for the TTL". By design since `cb2a1cf` (AUTOPILOT-1, 2026-11-07).
2. **ADR 0011** (`:54`, `:57`, `:98`, `:114`) promises relocation of cramped panes and a `replicas` key. `lib/layout_engine.sh:59-61` is `check_and_relocate_geometry() { return 0; }`. `replicas` exists nowhere. `swarm.config.toml:36-40` sets `enforce_floor` and `auto_relocate_cramped`, which nothing reads. `GEOM_MIN_*` are emitted (`lib/config.sh:220-221`) and consumed by nothing.
3. **ADR 0012** `:133` says stale leases are purged "during swarm status checks or startup". `lease_reconcile` (`lib/partition.sh:406`) is reachable only from the command line (`:488`). `:141` gives `suggest <ticket>`; the signature is `partition_suggest BASE_REF BRANCH [REPO_DIR]`.
4. **The panes.** `README.md:36-37` and `docs/user-guide.md:49-50` put the model-free panes "in Ops" and name a troubleshooting pane. The default layout is a `logs` tab, 2 by 2 (`herdr-loop-swarm.sh:469-475`, `:533-545`), and `troubleshooting.log` is tailed by the handoff pane.
5. **The legacy guide.** `docs/legacy-user-guide.md` is the only legacy file without an `ARCHIVED` banner (`HANDOFF.md:1` and `LEGACY.md:1` have one). Its `:8-9` and `:360` send readers to `README.md` for the architecture and the ADR index, which are now in `LEGACY.md:29` and `:226`.
6. **The lib guide.** `docs/lib-guide.md:168` names `owns_parse_ticket`, which does not exist. Three `providers_*` functions are undocumented (`lib/providers.sh:193`, `:222`, `:248`), against the guide's own bar (`:12`). Plus every name the other tickets on this map hand over in their resolutions.
7. **The changelog.** `CHANGELOG.md` `[0.6.1]` lists `stampede worktree` and `stampede autopilot` under both `Added` and `Fixed`, and has two `### Fixed` headings (`:170`, `:208`). `[Unreleased]` is empty.
8. **The glossary's citations.** `CONTEXT.md:17` says briefs are written per seat; `lib/briefs.sh:125-129` writes one per template. `:80` cites a slug line that no longer exists; the real one is `loop-bot-herd.sh:121`. `:97` says "four read-only herdr calls"; `lib/mirror.sh:111-113` makes three.
9. **Two terms**, adopted at charting on 2026-12-08, not yet in the glossary:
   - **False Green**: a green Suite Gate result, or a `green` or `promoted` ledger row, that no real run produced. An aborted suite, a blocker not consulted, a reviewer skipped, an enqueue refused.
   - **Unattended Teardown**: a `down` that retires worktrees without the operator's confirmation.

## Done-Criteria

1. `SECURITY.md` and `CLAUDE.md` say that only a human, or a supervisor holding a time-boxed grant that a human minted from a non-agent pane, moves a base branch. They say that grant issuance and expiry are in scope for reports.
2. Dated amendments, not rewrites, on ADR 0011 and ADR 0012, stating what the code does now. `docs/adr/README.md` is updated. The dead `[geometry]` keys are removed from `swarm.config.toml`, from `lib/setup.py`'s renderer and from the `GEOM_MIN_*` emits in `lib/config.sh`; `tests/test_setup.sh` stops asserting them.
3. README and the user guide name the `logs` tab and drop the troubleshooting pane. The legacy guide gets the `ARCHIVED` banner and its links repointed.
4. `docs/lib-guide.md` at its truth bar: the phantom name removed, the three functions documented, and every name handed over by this map's tickets present.
5. `CHANGELOG.md`: the `[0.6.1]` duplicate removed, keeping the first copy's wording and merging the two Fixed sections. `[Unreleased]` has one bullet per ticket this map resolved, and none is missing. Check each resolved ticket on the map against the file.
6. `CONTEXT.md`: the three stale citations corrected; the two terms added as glossary entries (definition, implementation pointer, `_Avoid_` line), with no implementation detail.
7. `CONTRIBUTING.md` carries the standing rule for automation pull requests: one stack at a time; documentation and usage text only; a behaviour change closes the pull request.
8. `make check` is green and `make version-check` passes.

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
