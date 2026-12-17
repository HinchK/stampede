---
id: CFG-PATH-1
title: "Arbiter and autopilot CLIs honour the configured swarm config path (retroactive record)"
type: wayfinder:defect
status: in_progress
assignee: arch
owns: lib/attention.py, lib/cli/stampede-arbiter.sh, lib/cli/stampede-autopilot.sh, tests/test_arbiter.sh, tests/test_cli_config_path.sh
---

# CFG-PATH-1: config path in the arbiter and autopilot CLIs

Retroactive ticket. The work lives on `swarm/stampede-dev/arch-2-stampede-dev` (tip `32476ef`). `lib/cli/stampede-arbiter.sh:32` and `lib/cli/stampede-autopilot.sh:60` hard-code `$repo/swarm.config.toml`, which stopped matching after the rename to `stampede-dev`.

State on 2026-12-17: queued for integration but never gated. It sits behind #234 and the gate-timeout wedge (#GATE-TIMEOUT-1). An earlier tip, `eb81a58`, went `integration_red` in `test_arbiter.sh`.

Open PR #249 carries only an earlier WIP commit (`8ad5fd3`, RED test, no implementation). Do not promote it. Replace it after `32476ef` integrates.

## Verification Step

```bash
/bin/bash tests/test_cli_config_path.sh
/bin/bash tests/test_arbiter.sh
```
