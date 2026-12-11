# bin

## Overview
Single entry point `stampede`. It routes lifecycle commands to the launcher and every other command to `lib/cli/`.

## Interface
- `stampede [flags]` or no args: `exec herdr-loop-swarm.sh "$@"` [bin/stampede]
- `stampede up|down|verify ...`: exec the launcher with all args
- `stampede status`: launcher; with `--rich`/`--json`/`-h`/`--help` and `lib/cli/stampede-status.sh` present, sources it and calls `stampede_cmd_status`
- `stampede -h|--help|help`: prints usage (lists `lib/cli/stampede-*.sh` by glob), exit 0
- `stampede <cmd> ...`: sources `lib/cli/stampede-<cmd>.sh`, calls `stampede_cmd_<cmd>` (dashes become underscores). Per-command contracts: [../lib/cli/EGM.md](../lib/cli/EGM.md)

## Invariants
- Paths resolve from `BASH_SOURCE`, never `$PWD` [bin/stampede:SCRIPT_DIR]
- A CLI file lacking `stampede_cmd_<cmd>` prints to stderr and exits 1 [bin/stampede:declare -f]
- Unknown command: usage to stderr, exit 1

## Side Effects
- Lifecycle commands `exec`, replacing the process; other commands are sourced into the shell

## Verification
- Run: `make test`
