# lib/cli

## Overview
Subcommand modules for the `stampede` CLI. `bin/stampede` dispatches by convention: for `stampede <cmd>` it sources `lib/cli/stampede-<cmd>.sh` and calls `stampede_cmd_<cmd>` (dashes folded to underscores) [bin/stampede:91-97]. Each module is a thin front end over a `lib/` library, a Python helper, or a script.

## Interface
- `stampede-arbiter.sh`
  - `stampede_cmd_arbiter [repo] init-ref|drain|promote [--pr] [--confirm]|enqueue <ticket> <seat> <sha>|enqueue-and-drain <ticket> <seat> <sha>|grant-session [--ttl s]|revoke-session|pr-body <file>`: validates the subcommand, then forwards the remaining args to `bash lib/arbiter.sh`.
- `stampede-attention.sh`
  - `stampede_cmd_attention [repo] [quiet|medium|loud|resume TICKET|next [X]]`: calls `lib/attention.py mode|resume|next <repo>`. `$1` is always read as the repo.
- `stampede-autopilot.sh`
  - `stampede_cmd_autopilot [repo] on|off|status [--ttl SECONDS]` (ttl defaults to 14400)
    - `on`: grants an arbiter session, runs `init-ref` if needed, sets attention to quiet.
    - `off`: revokes the session and restores the saved attention mode.
    - `status`: read-only report.
- `stampede-doctor.sh`
  - `stampede_cmd_doctor [repo]`: prints a SEAT/KINDS/STATE table (OK, FALLBACK, MISSING, BAD-KIND, SKIP), then advisory `herdr agent explain` output, then the preflight matrix.
- `stampede-headless.sh`
  - `stampede_cmd_headless [dir] [--max-tickets N=5] [--timeout M=1800s]`: runs an unattended batch (dispatch, gate, enqueue) in an isolated worktree with no Herdr panes.
    - Exit 0: every dispatched ticket's latest record is green and no dead-letter record was written.
    - Exit 1: an error, a dead-letter record, or a dispatched ticket that is not green.
    - Exit 3: the batch timed out, but every dispatched ticket was green.
- `stampede-init.sh`
  - `stampede_cmd_init [dir] [--non-interactive] [--preset minimal|standard] [--kinds k1,k2] [--force]`: writes `<dir>/swarm.config.toml`.
    - `minimal` writes `looper` and `arch_1`. `standard` writes `pm`, `arch_1`, `looper`, `docs` and `gh`. Only `arch_1` gets `worktree = true`.
    - Exit 2: usage error. Exit 1: refused.
- `stampede-mirror.sh`
  - `stampede_cmd_mirror <herdr-workspace-id> [--dry-run]`: calls `mirror_run` from `lib/mirror.sh`.
- `stampede-quota.sh`
  - `stampede_cmd_quota`: prints a SEAT/KIND/HEADROOM table using `quota_probe_kind` and `quota_probe_openrouter`. Exits 1 if any probe returns `error:`.
- `stampede-setup.sh`
  - `stampede_cmd_setup [args...]`: runs `lib/setup.py <root> "$@"`. This file parses no arguments.
- `stampede-status.sh`
  - `stampede_cmd_status [--rich] [--json] [--window DAYS=7] [dir]`: read-only dashboard.
    - `--json` prints one object with these keys: `command`, `read_only`, `empty`, `generated_at`, `sources`, `sessions`, `tickets`, `gates`, `integration`, `seats`, `providers`, `reverdicts`, `reviews`, `activity`, `presence`.
    - Without `--json`, it renders an ANSI table from the same object.
    - `--rich` is accepted and does nothing.
- `stampede-version.sh`
  - `stampede_cmd_version`: prints `stampede <VERSION> (<git describe>)`.
- `stampede-worktree.sh`
  - `stampede_cmd_worktree [args...]`: runs `scripts/worktree-sweep.sh "$@"`.

## Invariants
- **Arbiter**
  - The arbiter CLI fails closed. If `TEST_CMD` from `.herdr-swarm/profile.env` fails `test_cmd_is_runnable`, the command returns 1 ("refusing an ungated integration") before any subcommand reaches `lib/arbiter.sh` [stampede-arbiter.sh:stampede_cmd_arbiter].
  - Subcommands outside the whitelist return 2. If `$1` is not a known subcommand but `$2` is, the command prints "repository directory not found" and returns 2 [stampede-arbiter.sh:ARB-CLI-1].
- **Autopilot**
  - `on` runs `grant-session` first. If the grant fails, no other switch is touched. If `init-ref` fails afterwards, the grant has already been written [stampede-autopilot.sh:on].
  - `autopilot-prev-mode` is written only when it does not exist yet, so running `on` twice keeps the original attention mode [stampede-autopilot.sh:on].
- **Headless**
  - The run refuses before any dispatch if `ensure_profile "$dir" 0` fails, and it refuses to run on the root checkout if `worktree_provision` fails [stampede-headless.sh:stampede_cmd_headless].
  - The worker seat is named `headless-<name>` so it can never collide with an interactive seat in `seats.json` [stampede-headless.sh:HL-LEDGER-1].
  - `CONFIG_REVIEW_LOOP=0`: the reviewer loop is off in batch mode [stampede-headless.sh:stampede_cmd_headless].
  - A ticket concludes only when its latest session-log record is green or dead_letter [stampede-headless.sh:_hl_latest_suite, HL-RED-1].
  - Dead-letter records are counted only from past the baseline taken at batch start [stampede-headless.sh:HL-DL-1].
  - When the timeout hits, unconcluded tickets are dead-lettered and their leases released [stampede-headless.sh:deadline].
  - `partition_check` rc 1, a failed `lease_acquire`, or a failed spawn parks the ticket. A failed spawn also releases the lease [stampede-headless.sh:stampede_cmd_headless].
- **Init**
  - Init fails closed when the provider chain is empty or no provider probes OK; nothing is written [stampede-init.sh:stampede_cmd_init].
  - The config is written to a temp file and checked by `config_dump_env` before `mv`. An existing config is refused without `--force`; with `--force` it is backed up to `.bak` first [stampede-init.sh:stampede_cmd_init].
- **Doctor and quota**
  - In doctor, disabled seats are SKIP and never fail the run. The agent-lifecycle section is advisory. `preflight_exit_code` failure fails the run [stampede-doctor.sh:stampede_cmd_doctor].
  - Quota telemetry is best-effort and never changes the exit code [stampede-quota.sh:_quota_row].
- **Status**
  - A missing state directory is a friendly empty state that returns 0 [stampede-status.sh:is_empty].
  - Absent data renders as null, never zero [stampede-status.sh:gates_json, _status_activity_json].
  - Torn JSONL lines are dropped [stampede-status.sh:_status_read_jsonl].
  - A seat is reported present only when its pane exists with the expected cwd. Otherwise it is INDETERMINATE [stampede-status.sh:_status_presence_json].
- **Version**
  - Version never fails and always returns 0 [stampede-version.sh:stampede_cmd_version].

## Side Effects
- **arbiter**: `eval`s `config_dump_env` into the shell and exports `REPO_DIR`, `STATE_DIR`, `TEST_CMD`, `SWARM_CONFIG_NAME` and `PROJECT_SLUG`. It spawns `bash lib/arbiter.sh` [stampede-arbiter.sh:stampede_cmd_arbiter].
- **autopilot**
  - Writes `.herdr-swarm/control.json` (flags `autopilot` and `frontier_drain`) through mktemp + mv [stampede-autopilot.sh:_ap_ctl].
  - Writes and deletes `.herdr-swarm/autopilot-prev-mode`.
  - Spawns `lib/arbiter.sh grant-session|init-ref|revoke-session` and `lib/attention.py mode`.
- **headless**
  - Exports `HEADLESS_MODE=1`, `REPO_DIR`, `STATE_DIR` and `CONFIG_REVIEW_LOOP=0`, then sources `loop-bot-herd.sh status`.
  - Provisions a worktree and branch, and upserts `$STATE_DIR/seats.json` (tmp + mv).
  - Acquires and releases leases in `leases.json` and spawns worker subprocesses that log to `$STATE_DIR/logs/<seat>.log`.
  - Runs the arbiter drain and appends to `dead-letter.jsonl` [stampede-headless.sh:stampede_cmd_headless].
- **init**: writes `swarm.config.toml` through `.tmp` + mv, and with `--force` writes `swarm.config.toml.bak`. It probes provider binaries and may read stdin [stampede-init.sh:stampede_cmd_init].
- **doctor**: runs provider probes, `herdr agent list|explain` and `preflight_run`. It writes no files [stampede-doctor.sh:stampede_cmd_doctor].
- **quota**: calls `lib/telemetry.py log ... quota.probe` once per probed row and writes to `.herdr-swarm/traces` [stampede-quota.sh:_quota_row].
- **status**: reads traces, `session-verdicts.jsonl`, `integration.jsonl` and `seats.json`. It runs `herdr pane list` and read-only `git log`. It writes nothing [stampede-status.sh:stampede_cmd_status].
- **mirror, setup and worktree**: these files only delegate, to `mirror_run`, `lib/setup.py` and `scripts/worktree-sweep.sh`. They write nothing themselves.
- **version**: reads `VERSION` and runs `git describe` (read-only).

## Verification
- Run: `make test`
