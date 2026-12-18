---
id: GATE-TIMEOUT-1
title: "Integration gate budget (300s) is below the suite's runtime and wedges the queue"
type: wayfinder:defect
status: resolved
assignee: arch
owns: lib/arbiter.sh, lib/config.sh, loop-bot-herd.sh, swarm.config.toml, tests/test_arbiter.sh
---

# GATE-TIMEOUT-1: gate budget wedges integration

## Intended Outcome

A repo whose suite takes longer than 300s can still integrate, and one undetermined gate cannot starve the queue behind it indefinitely.

## Background (audit 2026-12-17, quoted evidence)

- `loop-bot-herd.sh:43` defaults `SUITE_TIMEOUT_S` to 300 and only the supervisor's environment can override it. `swarm.config.toml` has no setting. `worker_timeout_s` is a different knob.
- `gate-logs/arbiter-drain.log`: 14 consecutive passes (21:34 to 22:45) all end `#234 integration gate UNDETERMINED — test suite timed out after 300s`. `make test` exceeded 300s on 14 of 14 local attempts.
- `lib/arbiter.sh:374` picks the oldest record and an undetermined result stops the pass, so #CFG-PATH-1 at `32476ef` has no gate logs at all.
- Supervisor restarts send SIGHUP to in-flight drains, which `lib/gate_timeout.py:14,42` forwards to the suite (unreproduced as the cause).
- Immediate workaround, operator action: restart the supervisor with `SUITE_TIMEOUT_S=900` exported.

## Done-Criteria

1. A `[gate] suite_timeout_s` setting in `swarm.config.toml`, exported by `lib/config.sh`, read by the supervisor. Default unchanged. Named apart from `worker_timeout_s`.
2. N consecutive undetermined results for one (ticket, sha) escalate to the human with a "budget too small" message, and the drain moves on to the next record.
3. Tests in `tests/test_arbiter.sh` for both behaviours.
4. `make check` green.

Out of scope: a lighter gate for docs-only tickets (decide separately).

## Verification Step

```bash
/bin/bash tests/test_arbiter.sh
make check
```
