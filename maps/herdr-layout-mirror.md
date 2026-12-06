# Map: Herdr Layout Mirror

Parent spec: [2026-12-06 herdr layout mirror design](../docs/superpowers/specs/2026-12-06-herdr-layout-mirror-design.md) — approved with no amendments 2026-12-06; spec §8 binds where it differs from §1–§7.

Goal: `stampede mirror <herdr-workspace-id> [--dry-run]` copies one `herdr` workspace into Herdr.app as idle shells: the same tabs, the same pane arrangement, each shell in its pane's folder. Nothing runs, moves, is typed or is closed.

| Ticket | Scope | Status |
|---|---|---|
| [MIRROR-1](tickets/mirror-1-herdr-layout-mirror.md) | the whole spec: planner, command, suite, docs riders | in_progress |

One ticket: the planner, the build and the suite prove each other. Not in this map: the native `hc` backend for stampede itself (spec §2, Non-Goals), which is a separate design that nobody has started.

Note for a dispatch (cut day; `lib/partition.sh` `partition_check`, with the repo as its second argument): the check was `BLOCKED by active ticket FAKE-1` on `tests/lib/fake_herdr.py` and `Makefile`, and `BLOCKED by active ticket HYG-1` on `CHANGELOG.md` and `docs/lib-guide.md` — both pull requests had merged (FAKE-1 `7df32c2`, PR #194; HYG-1 PR #199) with their tickets unresolved. Both were resolved on `main` on 2026-12-06 (`d628556`, `78ad9c9`); the partition check is clear since.
