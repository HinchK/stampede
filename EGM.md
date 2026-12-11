# Stampede Blueprint

## System Overview
A Bash and Python orchestrator that seats LLM agents in Herdr panes and supervises their work against a target repository (`TARGET_DIR`/`$PWD`, usually not this repo). Two root programs do the work: the launcher seats the herd, and the supervisor daemon harvests completions, runs the suite gate, and feeds the integration queue. `bin/stampede` is the front door; `lib/` holds the libraries both programs source. Human-written overview: [README.md](./README.md).

## Local Interface & Invariants
- `herdr-loop-swarm.sh status [dir] | down [dir] [-y] [--keep-ws] | verify [dir] [ms] | up [dir] [-m w|b|r|a|s] [-s] [-n NUM] [-t TOPIC] [--no-review-loop]`: the launcher [herdr-loop-swarm.sh]. Launch order: preflight, hygiene, `ensure_profile "$PWD" 1`, config, model check, `scripts/worktree-sweep.sh --apply --force --swarm-only`, `seat_boot` per seat, verify, start `loop-bot-herd.sh watch`. Each failure before seating exits 1 with no workspace mutation.
- `loop-bot-herd.sh [watch|once|status|pause|resume|drain-on|drain-off|gate-on|gate-off|drain-queued|dispatch W B [T]]`: the supervisor [loop-bot-herd.sh: the `case "${1:-watch}"` dispatch at the end of the file]. Default is `watch`; `cmd_once` runs recovery, health, `harvest_verdicts`, `gate_reap`, then (autopilot only) arbiter drain and promote, then handback, lease release, unpushed and credits watches, frontier drain.
- `yeehaw.sh start --brainstorm|--wayfinder|--seat-only [--topic T]`: wrapper that execs `bin/stampede up` with hardcoded `/Users/hinchk/Fun/stampede` paths [yeehaw.sh]
- Libraries are mandatory from the script's own `lib/`: both programs exit 1 if `arbiter.sh` (and, for the supervisor, `partition.sh`, `lifecycle.sh`) is missing; the target tree is never a fallback
- Workspace is matched by physical cwd, never by `$HERDR_WORKSPACE_ID` alone [herdr-loop-swarm.sh:find_workspace_by_cwd]
- Only a green gate retires a ticket; a missing commit, unresolvable gate dir or unrunnable `TEST_CMD` records `skipped`/`unresolvable`, never green [loop-bot-herd.sh:harvest_verdicts]
- Verdicts dedupe on (ticket, sha); a drift nudge that was not delivered is retried [loop-bot-herd.sh:_drift_already_recorded]
- Leases are released only on integration `integrated|promoted` [loop-bot-herd.sh:lease_release_integrated]
- Promote runs only under autopilot with a valid session grant; the supervisor never pushes [loop-bot-herd.sh:cmd_once]
- Dispatch is fail-closed: sync, then partition guard and lease, then prompt [loop-bot-herd.sh:cmd_dispatch]

## Subdirectories & System Boundaries
- bin: [./bin/EGM.md](./bin/EGM.md) - `stampede` command router
- lib: [./lib/EGM.md](./lib/EGM.md) - libraries: arbiter, attention, config, profile, partition, seating, worktree, headless, lifecycle, telemetry, tickets
- lib/cli: [./lib/cli/EGM.md](./lib/cli/EGM.md) - one file per `stampede <cmd>`
- scripts: [./scripts/EGM.md](./scripts/EGM.md) - `ci-local.sh`, `repo-state.sh`, `worktree-sweep.sh`
- docs: [./docs/EGM.md](./docs/EGM.md) - documents; `docs/dogfood` holds a clone-bootstrap script
- examples: [./examples/EGM.md](./examples/EGM.md) - demo target repo
- Not documented (no source code): `briefs/` templates, `maps/` tickets, `tests/` suites (run via `make test`)

## Global Invariants
- `main` never moves except by a human `promote`; the arbiter merges the gated sha onto `swarm/<slug>/integration` with a compare-and-swap `update-ref` and never resolves conflicts [lib/EGM.md]
- The profile is fail-closed: unresolved `REPO`/`TEST_CMD` abort before any mutation
- Isolated seats never fall back to the repo root [loop-bot-herd.sh:resolve_seat_gate]
- Some libraries (`lib/gh_sync.sh`, `lib/standby.sh`) have no herd caller; check callers before assuming a behavior is live

## Global Side Effects
- State under `<target>/.herdr-swarm/` (control.json, session-verdicts.jsonl, integration.jsonl, leases.json, seats.json, traces, logs, gates, briefs)
- Herdr CLI: workspace, pane, agent prompt/read; git worktrees, branches and CAS ref updates in the target repo
- Network: `gh` calls, OpenRouter credits `curl`, optional docker/podman image build in `ci-local.sh`

## System Verification
- Run: `make check` (`make test` for suites only)
