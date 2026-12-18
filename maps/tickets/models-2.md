---
id: MODELS-2
title: "Models wizard: reject conflicting agy effort, make cost_tier consistent"
type: wayfinder:defect
status: resolved
assignee: arch
blocked_by: PR #248 merge
owns: lib/cli/stampede-models.sh, lib/seat_models.py, lib/setup.py, tests/test_models_wizard.sh, tests/test_setup.sh
parent: #MODELS-1
---

# MODELS-2: post-merge #MODELS-1 risks

## Intended Outcome

`stampede models` refuses an `agy` seat whose model-id effort suffix contradicts `--effort`, and `cost_tier` gives the same tier for the same effort suffix across `agy`-listed Claude ids.

## Background

Both risks come from the PR #248 description and were found after PR #247 merged. Neither is fixed by #248.

1. `agy 1.5.30` rejects a model id whose effort suffix conflicts with `--effort` (for example `--model gemini-4-neon-low --effort high`). `stampede models --seat looper=:gemini-4-neon-low:high` accepts it and writes it to `swarm.config.toml`. The seat then fails at launch.
2. `cost_tier` is inconsistent for `agy`-listed Claude ids: `claude-sonnet-5-5-low` gives `low`, `claude-opus-5-5-low` gives `high`. In `lib/setup.py:96-106` the `opus`/`fable` check runs before the `-low` suffix check, so the family wins over the suffix for those two families only.

## Dependency

Do not dispatch until PR #248 has merged to `main`. It edits `lib/cli/stampede-models.sh` and `tests/test_models_wizard.sh`, the same files this ticket owns, so running both together forces a rebase.

## Done-Criteria

1. `--seat S=KIND:MODEL:EFFORT` for kind `agy` exits non-zero with a one-line message naming the model and the effort when the model id ends in an effort suffix (`-low`, `-medium`, `-high`, `-xhigh`) that differs from EFFORT. It writes nothing to the config. A matching suffix, a model with no suffix, and an empty EFFORT are still accepted.
2. The interactive wizard path applies the same rule, so a typed or listed id cannot be paired with a conflicting effort.
3. `cost_tier` returns the same tier for the same effort suffix across Claude ids on `agy`. Decided with the driver on 2026-12-14: an explicit effort suffix decides the tier, and the model family decides only when there is no suffix. So `claude-opus-5-5-low` gives `low`, the same as `claude-sonnet-5-5-low`. In `lib/setup.py` the `-low`/`-high`/`-xhigh`/`-medium` suffix checks therefore run before the `opus`/`fable` family check.
4. `cost_tier` is defined in `lib/setup.py:96` and called from `lib/seat_models.py:101` and `:123`. The fix goes in `lib/setup.py`, with its cases in `tests/test_setup.sh` (both in `owns:`). Check every other caller of `cost_tier` still gets a sensible tier.
5. New cases in `tests/test_models_wizard.sh`: conflicting suffix and effort (rejected, config untouched); matching suffix (accepted). New cases in `tests/test_setup.sh`: `claude-sonnet-5-5-low` and `claude-opus-5-5-low` give the same tier.
6. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md` (`CHANGELOG.md` is not in `owns:`; if the seat cannot add it, report it rather than editing).

Out of scope: changing `agy`'s own behaviour; the confirm-typed-id fix, which is PR #248.

## Verification Step

```bash
/bin/bash tests/test_models_wizard.sh
/bin/bash tests/test_setup.sh
bin/stampede models --seat looper=agy:gemini-4-neon-low:high --dry-run   # expect non-zero, config untouched
make check
```
