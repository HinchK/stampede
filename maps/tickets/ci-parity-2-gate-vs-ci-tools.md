---
id: CI-PARITY-2
title: "Warn when the Suite Gate skips a tool the target repo's CI runs"
type: wayfinder:task
status: in_progress
assignee: arch
owns: lib/preflight.sh, lib/cli/stampede-doctor.sh, herdr-loop-swarm.sh, tests/test_gate_parity.sh, tests/test_cli_doctor.sh, docs/lib-guide.md, maps/tickets/ci-parity-2-gate-vs-ci-tools.md
parent: maps/dispatch-safety-and-review-policy.md
---

# CI-PARITY-2: the Suite Gate must not check less than CI

On fortBLAST the gate ran `uv run pytest -q` while CI also ran `ruff` and the web
suite; all 8 red CI runs on fortBLAST `main` (Dec 5–6) failed on `ruff` or the web
tests. Design: `docs/superpowers/specs/2026-12-17-gate-ci-parity-design.md`, Part B.

## Done-Criteria

1. `gate_parity_check DIR TEST_CMD` in `lib/preflight.sh` warns when a workflow `run:`
   step uses a listed tool that `TEST_CMD` and the files it names never mention.
2. `stampede up` prints the warning right after `ensure_profile`; `stampede doctor`
   shows a `gate-parity` row. Neither changes an exit code.
3. `make check` green. Blocked on MAIN-RED-1 (`tests/test_rotate.sh` D5) until that lands.

## Verification Step

```bash
/bin/bash tests/test_gate_parity.sh | tail -1
/bin/bash tests/test_cli_doctor.sh | tail -1
bin/stampede doctor ~/_FortBLAST | grep gate-parity
make check
```
