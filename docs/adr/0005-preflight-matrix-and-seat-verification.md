# ADR 0005: Preflight Dependency Matrix and Post-Seating Readiness Verification Gate

- **Status**: Accepted (Amended 2026-12-08)
- **Date**: 2026-09-19 (Amended 2026-12-08)
- **Deciders**: `arch`, `pm`, `looper`
- **Consulted**: [T-008](../../maps/tickets/preflight-dependency-and-daemon-verification.md), [T-010](../../maps/tickets/seat-verification-protocol.md), [T-INT-4](../../maps/tickets/launcher-preflight-and-subcommands.md)

---

## 1. Context and Problem Statement

A multi-agent swarm operates as an orchestrated distributed system within a terminal multiplexer. In early versions, starting the swarm suffered from two distinct failure modes at opposite ends of the startup sequence:

1. **Blind Startup Failures**: Swarm initialization began creating workspaces, tabs, and panes before validating whether required system dependencies were present. If `jq`, `tomllib`, or `gh` authentication was missing, the script failed midway, leaving orphaned panes, unseated agent shells, and corrupted state.
2. **Kickoff Race Conditions (Post-Seating Desynchronization)**: Spawning an agent process in a pane (`herdr agent start`) is asynchronous. In early versions, kickoff task prompts were dispatched immediately after seating. Because agent runtimes take 3–15 seconds to initialize their models and read their standing briefs, early prompts collided with agent boot routines, resulting in dropped prompts, uninitialized agent roles, or ungrounded responses.

---

## 2. Decision Drivers

- **Zero Orphaned Panes**: Workspace and pane creation must never commence unless all dependencies and credentials are fully verified.
- **Fail-Closed Gatekeeping**: If a critical dependency is missing, the launcher must abort immediately with human-actionable remediation instructions.
- **Boot Synchronization**: Kickoff work dispatches must be blocked until every seated agent has completed booting, loaded its runtime, and acknowledged or settled its standing brief.
- **Observability and Portability**: Verification routines must support human-readable text output, silent exit codes for scripting, and JSON output for automated telemetry.

---

## 3. Considered Options

- **Option A (Inline Ad-Hoc Checks)**: Add scattered `which` checks throughout `herdr-loop-swarm.sh`. (Fragile, lacks structured remediation, and duplicates logic).
- **Option B (Fixed Sleep Delays)**: Insert arbitrary `sleep 10` delays after seating to let agents boot. (Flaky across different machines, models, and network conditions; either wastes time or fails on slow boots).
- **Option C (Two-Stage Verification Gates: Preflight Matrix & Seat Readiness Verification)**: Implement a standalone preflight validation matrix (`lib/preflight.sh`) executed before workspace creation, combined with an active post-seating readiness gate (`swarm_verify_seats` in `lib/lifecycle.sh`) that waits for agents to reach `idle` or `done` states.

---

## 4. Decision

We adopted **Option C**. We established a rigorous two-stage gating architecture:

```
[Start] ──> [Stage 1: Preflight Matrix] ──(Fail: Halt with Remediation)
                     │
                 (Pass: 0)
                     ▼
           [Workspace & Seating]
                     │
                     ▼
            [Stage 2: Seat Verification Gate] ──(Fail: Autonomous Mode Abort)
                     │
                 (Pass: 0)
                     ▼
            [Kickoff Execution]
```

### A. Stage 1: The Preflight Dependency Matrix (`lib/preflight.sh`)
Before any workspace creation or pane mutation occurs, `preflight_run` records these checks, in order:

1. **Herdr Daemon Liveness**: Verifies the daemon is responsive via `herdr workspace list` (up to 3 tries, one second apart).
2. **`jq` Utility**: Confirms `jq` is installed for JSON parsing and ledger manipulation.
3. **`git` Utility**: Confirms Git is installed.
4. **`python3` & `tomllib`**: Resolves a Python with native `tomllib` (`lib/pyenv.sh` `resolve_python`, Python 3.11+) for parsing `swarm.config.toml`.
5. **`timeout(1)`**: Resolves a runnable `timeout` (`lib/common.sh` `resolve_timeout`). A missing bound is an error.
6. **GitHub CLI and Authentication**: One check. Missing `gh`, or `gh` that fails `gh auth status`, is an error.
7. **Agent CLI Runtimes**: Inspects `agy`, `claude`, and `opencode`. Absence is a warning, not an error.
8. **Git Repository**: Verifies the working directory is a Git work tree (`git rev-parse --is-inside-work-tree`). Absence is a warning.

The suite command is not one of these checks. After preflight passes, the launcher calls `ensure_profile`, which refuses a missing or non-runnable `TEST_CMD` (`""`, `none`, `true`) before any workspace is created.

If any error-level check fails, the preflight engine formats human-actionable remediation hints (e.g. `brew install jq`, `gh auth login`, `brew install python@3.12`) and the launcher halts with exit code 1.

### B. Stage 2: Post-Seating Readiness Verification Gate (`swarm_verify_seats`)
Immediately after panes are allocated, agents started, briefs delivered via nonces, and `.herdr-swarm/seats.json` written, [`lib/lifecycle.sh`](../../lib/lifecycle.sh) executes `swarm_verify_seats`:

1. **Ledger Resolution**: Reads `.herdr-swarm/seats.json` when that file's `workspace_id` matches the resolved workspace, or when no workspace was resolved. Otherwise it reads `herdr agent list` for that workspace.
2. **Roster Comparison**: Every enabled seat in `swarm.config.toml` must appear in that roster. `critical` defaults to true for `looper`, `pm`, `arch_1`, and `arch` when the field is absent. A missing critical seat fails verification in every mode. A missing non-critical seat is a warning.
3. **Agent Liveness Probe**: Confirms the agent exists in Herdr (`herdr agent get "$name"`). An agentless seat is checked with `herdr pane list`; a critical seat recorded agentless fails.
4. **State Settlement**: `seat_wait_ready` waits on the pane for the brief anchor `STANDING BRIEF:` when `pane wait-output` exists and the seat's kind is neither `opencode` nor `claude`. Otherwise it waits with:
   ```bash
   herdr agent wait "$name" --until idle --until done --until working --timeout "$timeout_ms"
   ```
   The default timeout is 30,000ms.
5. **Visual Reporting**: A passing agent seat prints `✓ <name> (<kind> in <pane>): brief-ready` or `interactive-ready`, naming which wait passed. A present agentless pane prints `pane present`. A miss prints `✖ <name>: not ready within <ms>ms` (or `agent not registered` / `pane not present`).
6. **Fail-Closed Policy** (the launcher, after `swarm_verify_seats` returns):
   - A missing critical seat aborts the launch in every mode.
   - When verification has already failed and no critical seat is missing, auto-queue mode (`a`) waits again on each seated critical seat for 2,000ms. Any failure aborts the launch. Non-critical failures do not.
   - In every other mode, unreadiness is reported and the launch continues.

The launcher also exposes this capability as an independent CLI subcommand:
```bash
./herdr-loop-swarm.sh verify [dir] [ms]
```

---

## 5. Consequences

### Positive
- **Zero Incomplete Swarm States**: No workspaces or panes are ever created on an unready system.
- **Elimination of Boot Race Conditions**: Agents are guaranteed to be booted, listening, and aware of their briefs before kickoff instructions arrive.
- **Deterministic Autonomous Reliability**: Automated pipelines fail fast with actionable diagnostics rather than hanging silently on unseated agents.
- **Clear Developer UX**: Color-coded CLI badges provide immediate visual feedback on dependency status and seat readiness.

### Negative / Trade-offs
- **Startup Latency**: The verification steps introduce a slight delay (~1–2 seconds for preflight; 5–20 seconds for agents to load LLM contexts and signal brief-ready, or `idle` / `done` / `working`). This latency is an intentional tradeoff for guaranteed correctness.

## 6. Amendment (2026-12-08): What `preflight_run` and `swarm_verify_seats` do

Section 4 named a 9-point matrix and an idle/done wait. `preflight_run` records eight checks: `timeout(1)` is one of them, GitHub CLI and `gh auth status` are one check, and agent CLIs and the git work tree are warnings. `test_cmd_is_runnable` runs in `ensure_profile`, which the launcher calls after preflight and before `herdr workspace create`.

`seat_wait_ready` waits for `STANDING BRIEF:` on the pane when that wait is available and the kind is not `opencode` or `claude`; otherwise `herdr agent wait` accepts `idle`, `done`, and `working`. The success label is that signal's name. When verification fails and no critical seat is missing, mode `a` waits again on each seated critical seat for 2,000ms and aborts if one is still not ready. A critical seat missing from the roster aborts every mode, not only auto-queue, and the default critical keys are `looper`, `pm`, `arch_1`, and `arch`. `verify` takes an optional timeout in milliseconds (default 30000).
