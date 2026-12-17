---
id: MODELS-1
title: "Per-seat model wizard and seat effort (retroactive record)"
type: wayfinder:feature
status: resolved
assignee: arch
owns: lib/cli/stampede-models.sh, lib/seat_models.py, lib/wizard.sh, lib/providers.sh, lib/setup.py, lib/config.sh
---

# MODELS-1: per-seat model wizard and seat effort

Retroactive ticket. Shipped without one: PR #247 (`4b31def`), follow-ups `cf72222` and `b67f2b7`, PR #248 (`18412b9`, confirm a typed model id the CLI does not list).

`stampede models` stages one choice per enabled seat (type, model from the live list, effort) and edits `swarm.config.toml` in place. Risks found after merge are tracked in #MODELS-2.

## Verification Step

```bash
/bin/bash tests/test_models_wizard.sh
```
