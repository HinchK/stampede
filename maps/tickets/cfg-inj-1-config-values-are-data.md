---
id: CFG-INJ-1
title: "Config values must never run code"
type: wayfinder:defect
status: in_progress
assignee: claude
owns: lib/config.sh, lib/briefs.sh, tests/test_config.sh, tests/test_briefs.sh, maps/tickets/cfg-inj-1-config-values-are-data.md
github_issue: 241
---

# CFG-INJ-1: seat keys, names, key paths and the slug are data

## Intended Outcome

No value from `swarm.config.toml` (seat keys, seat names, key paths, the project slug) can run code during launch or config reads.

## Background

Audit 2026-12-11 items 1 and 2. `config_dump_env` put the seat key into `export SEAT_*_<key>` unchecked, and the launcher `eval`s that output: `[seats."a;touch FILE;x"]` ran `touch`. `config_get` pasted its key path into Python source, and `render_all_briefs` pasted the slug the same way (open since AUDIT-1 #2).

## Done-Criteria

- `config_dump_env` refuses a seat key not matching `[A-Za-z_][A-Za-z0-9_]*` and a seat name not matching `[a-z][a-z0-9_-]*`, before it emits `SEAT_KEYS` or any seat variable.
- `config_get` passes the key path as `sys.argv`.
- `render_all_briefs` passes the slug as `sys.argv`.

## Verification Step

- `tests/test_config.sh` 10a-10e and `tests/test_briefs.sh` [11] pass; each injection attempt leaves no marker file.
- Every tracked `*.toml` still dumps.
- `make check` green; CI green on both legs.
