---
id: VERDICT-6
title: "Ticket eligibility, the remaining rules: cycle detection, synonyms on record, an un-annotated ticket blocks, the shim retires, ADR 0020 amended"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: ELIG-2
owns: lib/tickets.py, lib/partition.sh, tests/test_tickets.sh, tests/test_partition.sh, docs/adr/0020-ticket-eligibility-and-status-categories.md
parent: maps/verdict-trust.md
---

# VERDICT-6: eligibility's remaining rules

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

A dependency cycle is refused, by name. `blocked_by` and `depends_on` mean the same thing, and the record says so. A claimed ticket with no `owns:` holds the whole repository, as ADR 0012 promises. ADR 0020 describes what is live.

## Background

Line numbers are as of `main` at `5d13d85`.

**Cycles.** `lib/tickets.py:185-197` (`_open_blockers`) reports a blocker open while that blocker's own blockers are open. So `A blocked_by B` together with `B blocked_by A` waits forever, each reporting "blocked by" the other. That is safe, because nothing is dispatched, and silent, because nobody is told it is a loop.

**Synonyms.** `lib/tickets.py:92` pours both keys into one list. Decided with the driver on 2026-12-08: they stay synonyms, both waiting for integration, until a real ticket needs "done but not merged".

**The un-annotated ticket.** `lib/partition.sh:175-191` (`_partition_active_conflicts`) blocks only an exclusive candidate, or two non-empty owns sets that overlap. ADR 0012 §E (`:135-140`) says a ticket without `owns:` owns the whole repository. A claimed ticket whose claims row has an empty owns (for example status `in_progress` after its lease was released) lets an owns-bearing ticket onto the same tree.

**The shim.** `lib/partition.sh:294-310` (`ticket_blockers_open`) calls `tickets.py record` and treats any terminal blocker as closed. It never reads the integration ledger. Its one caller is the interactive dispatch guard, `loop-bot-herd.sh:1251`. That is why the v0.7.0 change "blocked_by waits for integration" reaches the headless path only. [ELIG-2](elig-2-supervisor-and-attention-onto-eligibility.md) moves that caller onto the module; this ticket deletes the shim once it has no caller.

**ADR 0020** `:10` says attention and gh_sync use the module. They do not until ELIG-2 and ELIG-3 land.

## Done-Criteria

1. `lib/tickets.py`: `eligible` refuses a ticket whose blocker chain is cyclic, with a reason that names the cycle in order (`dependency cycle: A → B → C → A`). A cycle is never dispatched. This is not the ticket that caches the ticket index.
2. Fixtures in `tests/test_tickets.sh`: an unresolved blocker; a terminal blocker not yet integrated; an integrated blocker; a blocker with no ticket record; a two-ticket cycle; a three-ticket cycle; the same blocker listed under both spellings (reported once).
3. A short comment at `lib/tickets.py:92` states that the two keys are synonyms and that both wait for integration.
4. `lib/partition.sh`: a claims row with empty owns blocks every candidate in `_partition_active_conflicts`. The case is in `tests/test_partition.sh`: a claimed ticket without owns versus an owns-bearing candidate gives rc 1 and names the holder.
5. `ticket_blockers_open` is deleted with its tests, and `grep -rn ticket_blockers_open lib loop-bot-herd.sh` prints nothing. If ELIG-2 left a caller, stop and report it instead of editing that file.
6. ADR 0020 gains a dated amendment: which dispatch paths ask the module now that ELIG-2 and ELIG-3 are in; the synonyms decision. `CONTEXT.md` §16 is owned by [VERDICT-12](verdict-12-docs-remainder.md): hand the matching wording over in this ticket's resolution instead of editing that file here.
7. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: splitting the two keys; moving attention or gh_sync (ELIG-2, ELIG-3); caching the index; compacting ledgers.

## Verification Step

```bash
/bin/bash tests/test_tickets.sh && /bin/bash tests/test_partition.sh
grep -n 'dependency cycle' lib/tickets.py
grep -rn ticket_blockers_open lib loop-bot-herd.sh            # expect no output
make check
```
