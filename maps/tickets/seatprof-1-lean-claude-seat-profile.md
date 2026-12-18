---
id: SEATPROF-1
title: "Lean profile for claude worker seats (settings sources, skills, subagent model)"
type: wayfinder:defect
status: resolved
assignee: arch
blocked_by: none
owns: lib/common.sh, lib/providers.sh, tests/test_providers.sh, tests/test_hooks.sh
parent: .herdr-swarm/research/pm-context-hygiene-design.md
---

# SEATPROF-1: lean profile for claude worker seats

## Intended Outcome

An isolated claude worker seat starts with only what its role needs, instead of the user's whole plugin, skill and MCP set. Subagents it spawns default to a cheaper model. A seat's per-request context at start is measurably smaller.

## Background (probe receipts, `claude` 2.1.351, init event of `claude -p`, haiku, 2026-12-16)

`/usage` showed 54% for skills (73k tokens per request), 66% for the superpowers plugin and 37% for subagent models. Today `providers_start_agent` (`lib/providers.sh:315-340`) starts every claude seat with the user's full settings. I measured the init event under each flag:

| Flags | plugins | skills | slash commands | tools |
|---|---|---|---|---|
| none (today) | 38 | 233 | 316 | 850 |
| `--settings '{"enabledPlugins":{"superpowers@claude-plugins-official":false}}'` | 38 | 233 | 316 | 850 |
| `--disable-slash-commands` | 37 | 0 | 23 | 849 |
| `--strict-mcp-config` | n/a | n/a | n/a | 27 |
| `--setting-sources project,local` | 8 | 20 | n/a | 26 |

- `--settings` with `enabledPlugins` did **not** remove the plugin or any skill. Do not build on it. (An earlier run showed 38 then 37 plugins with no skill change, so the plugin count is noisy; the skill and tool counts are the reliable ones.)
- `--setting-sources project,local` is the big lever: it drops the user settings file, which carries the plugins, the user-level MCP servers and the user hooks.
- The 850 tools are almost all MCP tools from connectors in the user's settings, not from this repo.

## Decision needed from the human before dispatch

`--setting-sources project,local` also drops the **user-level hooks** (`PreToolUse`, `PostToolUse`, `SessionStart`, `SessionEnd` and others in `~/.claude/settings.json`). Several of those are guardrails (for example the destructive-command and credential hooks). A lean seat would run without them unless they are re-added.

Choose one:
1. **Re-add a short guardrail set** to the seat's `--settings` JSON (recommended). The ticket then needs the human to name which hooks, by script path.
2. **Accept** no user hooks in worker seats, because the worktree and the arbiter already bound a worker's blast radius.

## Done-Criteria

1. A new function in `lib/common.sh`, beside `stop_hook_settings`, builds the lean-profile arguments: `--setting-sources project,local`, plus the guardrail hooks per the decision above, plus the existing Stop hook. `stop_hook_settings` keeps its name and output so `lib/headless.sh:61` is unaffected.
2. `providers_start_agent` applies the profile to isolated claude seats only (`cwd` under `.herdr-swarm/worktrees/`, the same test as `lib/providers.sh:333`). The `pm` seat and `looper` keep today's behaviour. `STAMPEDE_SEAT_PROFILE=full` turns the lean profile off for a run.
3. **Subagent model.** The seat settings `env` block sets `CLAUDE_CODE_SUBAGENT_MODEL` to a cheaper model alias. That variable name is **unverified**: it appears in an installed `setup-audit` checklist, not in a source I read. Probe it first (start `claude -p` with the setting and a prompt that spawns one subagent, then read the model from the stream-json init or result events). If it does not take effect, stop and report, and do not ship an unverified setting.
4. **Slash commands.** Do not add `--disable-slash-commands` until the seat can still run `/clear` and `/compact`. Probe those two against the 23 commands it leaves. If they survive, include the flag. If not, leave skills on and report.
5. Seat start must still deliver the brief and the `ARCH DONE` Stop hook. A test in `tests/test_hooks.sh` shows the Stop hook is still wired under the lean profile.
6. New cases in `tests/test_providers.sh` assert the argument list per kind and seat type: isolated claude gets the lean args, root claude does not, `agy` and `opencode` are unchanged, and `STAMPEDE_SEAT_PROFILE=full` restores today's list.
7. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`, which is not in `owns:`, so report it if the seat cannot add it.

Out of scope: rotation or `/clear` automation (ROT-1 to ROT-4 in the design doc); trimming the `pm` or `looper` seats; headless mode profiles.

## Verification Step

```bash
/bin/bash tests/test_providers.sh
/bin/bash tests/test_hooks.sh
# receipt: init event of a lean seat vs a full seat
claude -p "reply ok" --model haiku --output-format stream-json --verbose --setting-sources project,local | head -1
make check
```

Record the before and after counts (plugins, skills, tools) for one seat in the PR description.
