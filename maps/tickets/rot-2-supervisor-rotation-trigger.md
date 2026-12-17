---
id: ROT-2
title: "Supervisor rotates idle non-anchor seats after N completed tickets"
type: wayfinder:feature
status: backlog
assignee: arch
blocked_by: ROT-1, VERDICT-8
owns: loop-bot-herd.sh, lib/config.sh, tests/test_async_gate.sh
parent: .herdr-swarm/research/pm-context-hygiene-design.md
---

# ROT-2: automatic rotation trigger

## Intended Outcome

After a seat finishes N tickets, the supervisor rotates it at the next boundary using ROT-1's `lib/rotate.sh`, with no human step.

## Dependencies

- **ROT-1** must be merged: this ticket only calls its library.
- **VERDICT-8** is also in `loop-bot-herd.sh`; do not run them together.

## Done-Criteria

1. `[rotation] after_tickets = N` in `swarm.config.toml`, parsed by `lib/config.sh`. Default `0` (off). `swarm.config.toml` itself is not edited by this ticket.
2. In the harvest pass of `loop-bot-herd.sh`, after a verdict is recorded and the seat's ticket count reaches N, call ROT-1's rotate function. A refusal is logged and retried at the next boundary. It never blocks the gate or the verdict.
3. Token-fill triggers, `looper`, `pm`, and the SessionStart hook are out of scope.
4. A test seeds a seat at N-1 tickets, records a verdict, and asserts that rotation was invoked once. A second case asserts that with the setting at `0` it is never invoked. The suite fails if the call is removed.
5. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`.

## Verification Step

```bash
/bin/bash tests/test_async_gate.sh
grep -n 'rotate' loop-bot-herd.sh | head
make check
```
