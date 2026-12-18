# The `lib/` guide — what every module is for

One canonical answer to "how is `lib/<module>` supposed to be used?": what each of the 37
files under `lib/` is for, who consumes it, its contract (sourced vs executed, subcommands
when it is an entry point), and its public surface. Written for any seat, contributor, or
curious human; documents the tree **as it is** at commit `e6fc188` (2026-11-08, LIBDOC-1),
plus what landed after: `lib/tickets.py` (ELIG-1), `lib/gate_timeout.py` (GATE-HERM-2), and
the startup-resilience arc's additions — `lib/seating.sh` (SEATMOD-1), `worktree_salvage`
(SALV-1), the console helpers (SEATMOD-2) and `lock_reap_stale` (HYG-1), and the layout mirror
(MIRROR-1): `lib/mirror.sh`, `lib/mirror_plan.py`, `lib/cli/stampede-mirror.sh`.

Truth bar: every function named below greps in its cited module, every consumer list was
re-derived from `grep` over the tree, and the coverage table matches `ls lib/*.sh lib/*.py
lib/cli/*.sh` exactly (the ticket's verification diff). Underscore-prefixed helpers are
summarized as a count — they are not surface. Source material: the helper seat's inventory
(`.herdr-swarm/research/2026-11-08-lib-modules-inventory.md`, session state), corrected
against the tree where it had drifted.

## How it composes

**Config → environment → launcher.** `swarm.config.toml` is the single source of seat truth.
`lib/pyenv.sh` resolves a tomllib-capable Python interpreter; `lib/config.sh` parses the TOML
through it and emits `shlex.quote`d `export SEAT_*` / `CONFIG_*` lines that
`herdr-loop-swarm.sh` evals. Slug and paths travel as `sys.argv`, never interpolated into
Python source. Adding or removing a seat is a TOML edit — seat names are never hardcoded in
shell.

**Profile is fail-closed.** Before any workspace mutation, `lib/profile.sh` detects the
target repo's `REPO`, `ECOSYSTEM`, `TEST_CMD` and `DOCS_DIR` and caches them in
`<target>/.herdr-swarm/profile.env`. The launcher calls `ensure_profile` with the
interactive flag on. On a terminal, a missing GitHub remote prompts for `owner/repo` or
local-only (`REPO=""` and `REPO_LOCAL_ONLY=1`), and a missing suite prompts for a command.
A stored `REPO="none"` is rejected, and `test_cmd_is_runnable` rejects `""`, `none` and
`true`. Off a terminal, or when those facts stay unresolved, it returns non-zero and the
launcher aborts before any workspace mutation. A synthetic gate would green-light
everything. A suite sees `PATH`, `HOME`, `CI=true`, its `TMPDIR` and nothing else of the
pane's environment; a project that needs more (a `GOPATH`, a `VIRTUAL_ENV`) lists the
names in `TOOLCHAIN_VARS` in that file.

**Seating order is a rule, not a preference.** `herdr agent start` has no `--cwd`, so an
isolated seat must be provisioned before its pane exists: `lib/worktree.sh`
`worktree_provision` → `lib/layout_engine.sh` `split_pane` (with the worktree as cwd) →
`lib/providers.sh` `providers_start_agent` → seat ledger entry. `lib/seating.sh` `seat_boot`
walks that order once per configured seat, after one registration query decides whether the
seat needs it or is carried forward. `bin/stampede` reaches every
`lib/cli/stampede-<cmd>.sh` by convention dispatch — new commands land as new files, and the
dispatcher never needs to know the list.

**Two run modes, one spine (ADR 0015).** The interactive pane mode (launcher +
`loop-bot-herd.sh watch`) and the headless batch mode (`lib/cli/stampede-headless.sh` +
`lib/headless.sh`) share the same modules — config, profile, common, worktree, partition,
arbiter, attention, telemetry. The only designed difference is the seam where seat output is
read from: Herdr panes in one mode, subprocess logs in the other (HEADLESS-4). Everything
downstream of that seam — verdict harvest, the suite gate (`lib/common.sh` `gate_exec`,
hermetic), the review loop (`lib/lifecycle.sh`), the arbiter queue — is identical code.

**The integration line.** Green gates enqueue through `lib/arbiter.sh`. Drain merges each
gated sha onto `swarm/<slug>/integration`: when `TEST_CMD` is runnable it runs the suite on
the combined result and advances the ref only if that gate passes; with `TEST_CMD` unset,
`none`, or `true`, the ref advances with no suite (ADR 0019: one slug names seats, branches
and the integration ref). Reaching the base branch is a human act — `arbiter_promote`
with or without `--pr`, or the time-boxed grant that `lib/cli/stampede-autopilot.sh` can mint.
`lib/partition.sh` keeps concurrent seats disjoint (ticket `owns:` lines plus leases);
`lib/attention.py` decides what the looper looks at next and throttles alerts;
`lib/telemetry.py` records the whole story as local JSONL (zero network).

## Coverage table (40 files)

| `arbiter.sh` | core | CAS merge queue: gate, integrate, promote |
| `attention.py` | exec | looper attention policy: blockers, throttle, next ticket |
| `briefs.sh` | core | render seat briefs from templates, nonce delivery |
| `cli/stampede-arbiter.sh` | cli | `stampede arbiter` — human wrapper on the arbiter |
| `cli/stampede-attention.sh` | cli | `stampede attention` — read/manage attention state |
| `cli/stampede-autopilot.sh` | cli | `stampede autopilot` — fast-mode switch composition |
| `cli/stampede-doctor.sh` | cli | `stampede doctor` — diagnostics with remedies |
| `cli/stampede-headless.sh` | cli | `stampede headless` — unattended batch runner |
| `cli/stampede-init.sh` | cli | `stampede init` — generate swarm.config.toml |
| `cli/stampede-models.sh` | cli | `stampede models` — per-seat kind/model/effort wizard |
| `cli/stampede-mirror.sh` | cli | `stampede mirror` — copy a herdr workspace layout into Herdr.app |
| `cli/stampede-quota.sh` | cli | `stampede quota` — provider headroom readout |
| `cli/stampede-setup.sh` | cli | `stampede setup` — guided config wizard |
| `cli/stampede-status.sh` | cli | `stampede status --rich` — trust dashboard |
| `cli/stampede-version.sh` | cli | `stampede version` — print VERSION and git describe |
| `cli/stampede-worktree.sh` | cli | `stampede worktree` — audit/sweep worktrees |
| `common.sh` | core | shared helpers: slugify, console output, gate_exec, timeouts, evidence, lock reaping |
| `config.sh` | core | TOML → safely-quoted environment exports |
| `gate_timeout.py` | exec | timeout(1) for the suite gate where coreutils is absent |
| `gh_sync.sh` | exec | tickets ↔ GitHub issues reconciliation |
| `headless.sh` | exec | batch subprocess harness, reaping, dead-letters |
| `layout_engine.sh` | core | herdr tabs and 2×2 pane layout |
| `lifecycle.sh` | core | workspace discovery, review loop, verify, teardown |
| `mirror.sh` | core | `stampede mirror` policy: read herdr, plan, build in Herdr.app, verify |
| `mirror_plan.py` | exec | the layout-mirror planner: a herdr tab's splits become a replay plan |
| `partition.sh` | core | owns: parsing, overlap checks, leases, drift |
| `preflight.sh` | core | dependency verification before launch, startup hygiene, and Suite Gate ↔ CI parity |
| `profile.sh` | core | target-repo detection, fail-closed profile cache |
| `providers.sh` | core | provider kinds → binaries, chains, launches |
| `pyenv.sh` | core | resolve a tomllib-capable python3 |
| `quota.sh` | exec | quota probing and the dispatch gate |
| `roles.py` | core | canonical seat-role mapping (current + legacy) |
| `seat_models.py` | exec | read and edit seat kind/model/effort in `swarm.config.toml`, in place |
| `seating.sh` | core | the seat boot: one registration query decides provision, recycle or carry forward |
| `setup.py` | exec | interactive guided config authoring |
| `standby.sh` | core | standby orchestrator for quota failover |
| `telemetry.py` | exec | local JSONL event log + ANSI live stream |
| `tickets.py` | exec | one Ticket Eligibility module: record, eligible, claims |
| `wizard.sh` | core | vendored wizard UX library: stages, progress, prompts, confirm |
| `worktree.sh` | core | worktree provision/lock/prune/reconcile, and the shared salvage core |

## Core orchestration & integration

### `lib/arbiter.sh`

Transactional merge queue and integration engine. Integrates suite-verified commits onto
`swarm/<slug>/integration` without touching the base branch; promote to base is human-gated.
Touch it when integration ordering, the queue's JSONL records, or the promote gate change.

- **Consumers:** `herdr-loop-swarm.sh`, `loop-bot-herd.sh` (drain/promote/grant paths),
  `lib/cli/stampede-arbiter.sh`, `lib/cli/stampede-autopilot.sh`, `lib/headless.sh`,
  `lib/standby.sh`; briefs reference its path via `ARBITER_BIN` (`lib/briefs.sh:87`).
  Tests: `test_arbiter.sh`, `test_async_gate.sh`, `test_autopilot.sh`.
- **Contract:** sourced for its functions; directly executable —
  `lib/arbiter.sh enqueue <ticket> <seat> <sha> | enqueue-and-drain <ticket> <seat> <sha> | drain | promote [--pr] [--confirm] | grant-session [--ttl s] | revoke-session | init-ref [base] | pr-body <file>`.
  16 underscore-prefixed helpers (not surface). The integration gate reads `PROFILE_ENV`
  (default `<REPO_DIR>/.herdr-swarm/profile.env`), so it sees the same toolchain variables
  as the worker gate (GATE-HERM-2).
- **Public functions:**
  - `arbiter_lock` / `arbiter_unlock` — guarded lock over state mutations. Stale-holder
    reaping and release both go through `lock_reap_stale` (`lib/common.sh`), by way of the
    `_arb_reap_lock` wrapper.
  - `arbiter_enqueue` — append a `(ticket, seat, sha)` queued record; refuses a sha another ticket holds (ARB-DUP-1).
  - `arbiter_enqueue_and_drain` — enqueue then drain in one call.
  - `arbiter_queued_count` — number of queued records.
  - `arbiter_drain` — when `TEST_CMD` is runnable, gate the combined tree (the queued sha when it already contains the integration tip, otherwise the `--no-ff` merge commit), then advance the integration ref with `update-ref <ref> <new> <expected-old>` and record outcomes; with `TEST_CMD` unset, `none`, or `true`, that same compare-and-swap runs with no suite. A record left `conflict` or `integration_red` is resolved and the pass continues; any other failure stops it (#172).
  - `arbiter_pr_body` — render the PR body file from queue history.
  - `arbiter_grant_session` / `arbiter_revoke_session` — time-boxed promote grant and its revocation.
  - `arbiter_promote` — fast-forward the base branch inside the root checkout (human gate; `--pr` pushes the integration branch and opens a PR).
  - `arbiter_init_ref` — create the integration ref at the base commit; refuses if the ref already exists.

### `lib/worktree.sh`

Lifecycle manager for git worktrees: isolated seat provisioning on `swarm/<slug>/<seat>`,
lock tracking, and prune that runs `worktree_salvage` (`git add -A` of the complete final
state) before removal. Touch it when seat isolation or teardown safety changes.

- **Consumers:** `herdr-loop-swarm.sh`, `lib/headless.sh`, `lib/lifecycle.sh` (teardown),
  `lib/cli/stampede-headless.sh`, `scripts/worktree-sweep.sh` (the startup sweep's salvage).
  Tests: `test_worktree.sh`, `test_partition.sh`, `test_async_gate.sh`.
- **Contract:** sourced; directly executable — `lib/worktree.sh provision <seat> <slug>
  [base] [dir] | prune <seat> <slug> [force] [dir] | reconcile [dir]`. Three underscore
  helpers (not surface).
- **Public functions:**
  - `worktree_provision` — create/adopt a seat worktree on its branch; `WORKTREE_ADOPT_BRANCHES=1` adopts a stale branch.
  - `worktree_is_locked` / `worktree_is_dirty` — cheap predicates for callers deciding teardown safety.
  - `worktree_salvage WT_PATH SEAT [REASON] [TARGET_DIR]` — the one no-work-loss core (SALV-1),
    shared by the startup sweep and by `worktree_prune`: refuse while git-ignored files are
    present, copy the untracked files to `.herdr-swarm/salvage/<seat>-<timestamp>/`,
    auto-commit the complete final state (`add -A`), write `AUDIT.txt`. Prints the salvage
    directory and the salvage commit sha. rc 1 keeps the worktree. Renaming the branch is
    the caller's policy: the sweep renames into `salvage/`, teardown keeps the name.
  - `worktree_prune` — unlock, run `worktree_salvage` (`add -A` of the complete final state), mark `<branch>-checkpoint-<ts>` when that commit exists, then remove; the seat branch always survives. `force` is accepted and no longer skips salvage.
  - `worktree_reconcile` — report and clean prunable metadata for vanished directories.

### `lib/partition.sh`

Keeps concurrent seats off each other's files: overlap checks on `owns:` lines, the
lease layer that makes dispatch exclusive, post-GREEN drift checking, and the
`suggest` helper that drafts an `owns:` line from a diff. Ticket frontmatter is read by
`lib/tickets.py` (ELIG-1); this file keeps the overlap maths and the leases. Touch it when
dispatch blocking, leases, or owns semantics change.

- **Consumers:** `loop-bot-herd.sh` (dispatch guard, release pass), `lib/cli/stampede-headless.sh`
  (`partition_check`, `lease_acquire`, `lease_release`).
  Tests: `test_partition.sh`, `test_setup.sh`, `test_standby.sh`.
- **Contract:** sourced; directly executable — `lib/partition.sh check | can-dispatch |
  lease acquire|release|list|reconcile | suggest | drift-check | overlaps …`. Nine
  underscore helpers (not surface).
- **Public functions:**
  - `owns_normalize` / `owns_parse_line` — normalize one owns entry, and parse a comma-separated owns line. Ticket files are read by `lib/tickets.py record`.
  - `owns_entry_overlaps` / `owns_overlaps` — path-overlap predicates (entries and whole lines).
  - `partition_check` — block a candidate ticket against live leases and active ticket `owns:` claims.
  - `ticket_blockers_open` — shell shim: `blocked_by:` / `depends_on:` ids whose category is not terminal. Headless asks `lib/tickets.py eligible`, which also keeps a terminal blocker open (other than `superseded`) while the integration ledger's last row for it is neither `integrated` nor `promoted`.
  - `lease_acquire` / `lease_release` / `lease_list` / `lease_reconcile` — the exclusive-dispatch lease layer over `leases.json`.
  - `partition_drift_check` — after GREEN, record files touched outside the ticket's owns.
  - `partition_suggest` — propose an owns line from a ticket's diff.

### `lib/lifecycle.sh`

Workspace discovery, the review-loop state machine, seat readiness verification, and
selective teardown. Touch it when review rounds, workspace resolution, or `down` flows
change.

- **Consumers:** `herdr-loop-swarm.sh` (status/down/verify), `loop-bot-herd.sh` (review
  directives). Tests: `test_review_loop.sh`, `test_cli.sh`, `test_seat_missing.sh`.
- **Contract:** sourced; directly executable — `lib/lifecycle.sh status | down [flags]
  [dir]`. Eight underscore helpers (not surface).
- **Public functions:**
  - `find_workspace_by_cwd` — resolve the herdr workspace for a directory (never label-based).
  - `review_loop_init` / `review_loop_enabled` / `review_loop_max_rounds` / `review_loop_status` — review-loop configuration and state.
  - `review_loop_findings_path` — where a review round's findings file lives.
  - `review_loop_on_gate_green` — state transition on a green gate; prints machine directives.
  - `review_canonical_sha` — canonicalise a verdict sha once, at the boundary.
  - `review_loop_assign_reviewer` / `review_loop_on_review_verdict` — reviewer routing and verdict processing.
  - `swarm_status` — workspace/seat/profile readout.
  - `lifecycle_confirm` — destructive-step confirmation prompt.
  - `swarm_down` — selective teardown (checkpoint+salvage via worktree.sh; `--keep-workspace`).
  - `seat_wait_ready` / `swarm_verify_seats` — readiness checks the launcher's `verify` runs.

### `lib/layout_engine.sh`

Herdr terminal layout: tab lookup/creation (`herd`, `ops`, `logs`) and 2×2 split-pane
positioning for seats. Touch it only when pane layout changes.

- **Consumers:** `herdr-loop-swarm.sh`. Tests: `test_layout_engine.sh`.
- **Contract:** sourced only.
- **Public functions:**
  - `split_pane` — split a pane (direction, ratio, cwd).
  - `tab_by_label` — find or create a labeled tab in a workspace.
  - `check_and_relocate_geometry` — no-op (`return 0`). A rescue tab per cramped pane left an empty shell, so the check no longer moves panes.
  - `enforce_tab_pane_limit WS_ID [MAX_PANES]` — count live panes per tab; name every tab over the cap (default 4) on stderr and return 1. Read-only: it never moves or closes panes.

### `lib/mirror.sh`

The policy of `stampede mirror` (MIRROR-1, ADR 0021): copy one `herdr` workspace's layout into
Herdr.app as idle shells — read the workspace, check it against itself, plan each tab, build,
verify. Touch it only when the mirror's contract changes, and together with `CONTEXT.md` §17.

- **Consumers:** `lib/cli/stampede-mirror.sh`. Tests: `test_mirror.sh`.
- **Contract:** sourced only. `mirror_run WS DRY` (DRY 1 prints the plan and creates nothing).
  Exit 0 built and verified, 1 any refusal or failure, 2 usage from the wrapper; a refusal or
  failure ends the process from inside, so the mirror is a command and not a library other
  code composes. Two underscore helpers, `_mirror_close_hint` and `_mirror_on_exit`, are not
  surface.
- **Public functions:**
  - `mirror_run` — the whole command, in the spec's order of work.
  - `mirror_check_tools` — `jq`, `herdr`, `herdr-app`, `hc` and a Python interpreter, or a refusal.
  - `mirror_herdr` — one read-only herdr call, or a refusal naming the call.
  - `mirror_read` — the three herdr lists, checked against each other, then every folder.
  - `mirror_plan_tabs` — one layout read per multi-pane tab, then `lib/mirror_plan.py`.
  - `mirror_check_app` — Herdr.app is there, and no mirror of this workspace is.
  - `mirror_print_plan` — the plan, always before anything is created.
  - `mirror_do` — one creating herdr-app command; an error object fails the run.
  - `mirror_copy` — the map from a source pane to its Herdr.app pane and terminal, plus one entry.
  - `mirror_label` — the two labels on one terminal, written at once.
  - `mirror_build_fail` — the exit after the first write: count, close command, exit 1.
  - `mirror_build` — space, tabs, splits and labels, in that order.
  - `mirror_verify` — one live labelled terminal per source pane, and no more.
  - `mirror_refuse` — the exit before the first write.

### `lib/seating.sh`

The seat boot (SEATMOD-1): the per-seat state machine the launcher walks for every
configured seat (SEAT-1, design §4.C). One registration query decides a seat's state —
carried forward, recycled and relaunched, or provisioned from nothing. A seat branch that
still carries unmerged commits is the one provisioning failure that is never retried
(SEAT-STALE-1): on an interactive terminal the operator is asked to adopt it, rename it
into `salvage/<slug>/<seat>-<ts>`, or delete it; off one the boot fails closed with the
captured error and its fix. A seat still dead after its retries fails the boot closed,
tearing down what this boot created. Touch it when seat recovery, the retry budget, the
launch deadline or the stale-branch prompt changes.

- **Consumers:** `herdr-loop-swarm.sh`, which sources it right before the seat loop and
  calls `seat_boot`, `anchor_has_agent`, `recorded_pane` and `pane_present`. Tests:
  `test_seating.sh` at the module seam; `test_console_helpers.sh` for one helper's name
  resolving to the shared vocabulary.
- **Contract:** sourced for its functions; not an entry point. A seat is read by indirection
  from the `SEAT_NAME_<key>` … `SEAT_WORKTREE_<key>` exports (`lib/config.sh`), against the
  boot bindings `PROJECT_SLUG`, `SESSION_ID`, `TRACE_DIR_PATH`, `PYTHON_BIN`, `LIB_DIR`,
  `SCRIPT_DIR` and `WS_ID`, with `PWD` the target repo. It sets `SEAT_BOOT_PANE`,
  `SEAT_BOOT_KIND` and `SEAT_BOOT_SPLIT`, and appends to `SEAT_LEDGER` and
  `SEAT_PANES_THIS_BOOT` (both start empty). Knobs: `SEAT_LAUNCH_PENDING_GRACE_MS`
  (default 30000), `SEAT_START_RETRIES` (default 2), and `SEAT_INTERACTIVE`, which gates
  the stale-branch prompt (the answer is read from stdin) — unset asks only when stdin is
  a terminal, `0` never asks, `1` always asks.
- **Public functions:**
  - `seat_boot SEAT_KEY TAB_ANCHOR SEAT_IDX [PREV_PANE]` — seat one seat. rc 0 = seated or
    carried forward (ledger line appended); rc 1 = the seated state carries no pane; the
    fatal paths exit 1.
  - `agent_registration_state NAME` — `present`, `absent` or `query-failed`. A failed query
    is inconclusive evidence and never respawns anything.
  - `pane_of_agent NAME` — the pane an agent is registered on.
  - `agent_launch_pending NAME` — rc 0 while the registration is still `launch_pending`.
  - `recorded_pane NAME` — this workspace's ledger pane for an agentless seat.
  - `pane_present PANE` — rc 0 when `herdr pane list` still names the pane.
  - `anchor_has_agent PANE` — rc 0 when an agent is registered on that pane; an anchor
    hosting one is never recycled as an idle shell.
  - `recycle_seat_pane NAME PANE CWD ANCHOR SEAT_IDX [PREV_PANE]` — close and re-split a
    non-anchor pane at CWD, or reset the anchor in place; prints the pane to launch into.
  - `abort_skipped_seat SEAT REASON [PANE] [LOGFILE]` — fail the boot: the reason and what
    the pane is showing (the first lines of LOGFILE when no pane is given), a fix line when
    the excerpt names a known remedy, a teardown of the panes this boot created (snapshot
    first), exit 1. LOGFILE is removed.

### `lib/standby.sh`

The standby orchestrator seat (`looper-standby`) for quota failover: seats a replacement
orchestrator under a mechanics brief and an explicit lock while the primary account is
walled. Touch it when failover behavior changes.

- **Consumers:** `loop-bot-herd.sh`. Tests: `test_standby.sh`.
- **Contract:** sourced; directly executable — `lib/standby.sh status | up [--force] |
  down`. Seven underscore helpers (not surface).
- **Public functions:**
  - `standby_status` — is the standby seated, and who holds the lock.
  - `standby_up` — split pane, start agent, render+deliver brief, take the lock.
  - `standby_down` — close the pane and release the lock.

## Configuration & system foundations

### `lib/config.sh`

Parses `swarm.config.toml` via Python `tomllib` and turns it into safely-quoted shell
exports — the one boundary where config becomes environment. Touch it when config keys or
their validation change.

- **Consumers:** `herdr-loop-swarm.sh`, `loop-bot-herd.sh`, `lib/briefs.sh`,
  `lib/lifecycle.sh`, `lib/providers.sh`, `lib/quota.sh`, `lib/standby.sh`, the
  `lib/cli/stampede-*` wrappers. Tests: `test_config.sh`, `test_cli_init.sh`, `test_quota.sh`.
- **Contract:** sourced; directly executable — `lib/config.sh [get <path>|seats|dump|--dump-env
  [slug]|plan|--plan [slug]|markdown [slug]] [config.toml]` (default: dump). One underscore helper.
- **Public functions:**
  - `config_get` — read one config value by dotted key (bools render as `true`/`false`).
  - `config_get_seats` — the seat roster with per-seat properties.
  - `config_get_seat_prop` — one property of one seat.
  - `config_project_slug` — the `[swarm] name` slug (ADR 0019).
  - `config_dump_env` — emit the shlex-quoted export block the launcher evals.
  - `config_plan_preview` / `config_plan_markdown` — render the parsed plan for humans (markdown is an alias).

### `lib/profile.sh`

Fail-closed profiling of the target repo: detects `REPO`, `ECOSYSTEM`, `TEST_CMD`,
`DOCS_DIR`, caches them in `profile.env`, and refuses to hand out a non-runnable gate.
Touch it when target-repo detection or gate runnability rules change.

- **Consumers:** `herdr-loop-swarm.sh`, `loop-bot-herd.sh`, `lib/briefs.sh`,
  `lib/pyenv.sh` resolution consumers, `lib/standby.sh`, `lib/gh_sync.sh` (repo slug).
  Tests: `test_profile.sh`.
- **Contract:** sourced; directly executable — `lib/profile.sh detect-repo | detect-test |
  detect-ecosystem | is-runnable | ensure | dump`.
- **Public functions:**
  - `save_profile_var` / `read_profile_var` — profile.env read/write.
  - `detect_repo` / `detect_ecosystem` / `detect_test_cmd` / `detect_docs_dir` — one detection each.
  - `test_cmd_is_runnable` — rejects `""`, `none`, `true` (the synthetic-gate guard).
  - `prompt_test_cmd` — ask for a suite command when detection finds none; `""`, `none`, and `true` are refused.
  - `ensure_profile` — the fail-closed entry: on a terminal, prompt when the repo or suite is missing; otherwise return non-zero.

### `lib/providers.sh`

Provider abstraction: agent kinds (`claude`, `opencode`, `agy`, `pi`) mapped to binaries,
health probes, fallback chains, model pinning, and the actual agent-start invocations.
Touch it when a provider CLI changes or a kind is added.

- **Consumers:** `herdr-loop-swarm.sh`, `lib/config.sh`, `lib/cli/stampede-doctor.sh`, `lib/cli/stampede-models.sh`,
  `lib/cli/stampede-init.sh`, `lib/cli/stampede-quota.sh`, `lib/cli/stampede-status.sh`.
  Tests: `test_providers.sh`, `test_cli_status.sh`, `test_setup.sh`.
- **Contract:** **sourced only** (no CLI dispatch — the doctor/init/quota CLIs are the entry points).
- **Public functions:**
  - `providers_list_kinds` / `providers_kind_binary` / `providers_kind_remediation` — enumerate and explain kinds.
  - `providers_kind_probe` — is a kind installed and healthy.
  - `providers_resolve_chain` / `providers_healthy_chain` — ordered fallback chains.
  - `providers_check_opencode_models` / `providers_opencode_model_matches` / `providers_opencode_tracked` / `providers_write_opencode_model` — opencode model listing and pinning. `providers_write_opencode_model_file` sets `model` in one config file. `providers_pin_untracked_model` writes that file and calls `providers_exclude_runtime`, which hides the path in `info/exclude`. A tracked `opencode.jsonc` whose model differs is left untouched and the pin is refused. A tracked `opencode.json` whose model differs is left untouched and the pin is written to an untracked `opencode.jsonc`.
  - `providers_start_agent NAME KIND PANE MODEL [CWD] [EFFORT]` — launch one agent in its pane; a
    non-empty EFFORT is forwarded as the kind's effort flag.
  - `providers_effort_table` / `providers_effort_flag` / `providers_effort_levels` — which kinds take an
    effort flag (claude and agy `--effort`, pi `--thinking`) and its levels; opencode has none.
    `lib/config.sh` validates seat `effort` against this table.
  - `providers_list_models` — live model ids from `agy models`, `opencode models` or `pi --list-models`;
    for claude, the current model family.
  - `providers_seats_from_config` — seat roster with kinds, for planners.

### `lib/setup.py`

The interactive setup assistant behind `stampede setup`: probes local provider
installations, coaches role assignment, writes a clean `swarm.config.toml`. Touch it when
onboarding flow or config authoring changes.

- **Consumers:** `lib/cli/stampede-setup.sh`; compiled by `make lint` (`py_compile`).
  Tests: `test_setup.sh` (via suite), `test_seat_missing.sh`.
- **Contract:** executed — `python3 lib/setup.py <root> <repo> [--non-interactive] [--force]
  [--launcher PATH] [--attention quiet|medium|loud] [--provider ROLE=KIND …]
  [--model ROLE=MODEL …] [--pm-count N] [--architect-count N]`. `stampede setup` passes the
  orchestrator root as the first argument; the parser reads the rest (`sys.argv[2:]`).
- **Public functions:** `ask`, `parse_assignments`, `probe`, `listed_models`,
  `append_table`, `cost_tier`, `best_listed_model`, `render_config`, `stage`, `main` —
  the wizard's prompt/parse/probe/render pipeline.

### `lib/seat_models.py`

Line-based reader and editor for a seat's kind, model and effort. It changes only the lines it must, so
comments, ordering and other seats stay byte-identical, and an edit that changes nothing writes the same bytes.

- **Consumers:** `lib/cli/stampede-models.sh`. Tests: `test_models_wizard.sh`.
- **Contract:** executed — `show TOML` (one `key|name|kinds|model|effort|role` line per enabled seat),
  `tiers MODEL…` (one cost tier per line, from `setup.cost_tier`), `edit TOML OUT SPEC…` where each SPEC is
  `key<TAB>kind<TAB>model<TAB>effort`. A kind change reorders `kinds` (and `default_kind`) so the choice is
  first; a model change rewrites `cost_tier`; an empty effort removes the key.
- **Public functions:** `show`, `edit`, `put`, `drop`, `chain`, `main`.

### `lib/wizard.sh`

The library section of the `mattpocock-skills:wizard` `template.sh`, vendored verbatim (everything above its
STAGES marker). Do not hand-edit it; stages live in the sourcing command.

- **Consumers:** `lib/cli/stampede-models.sh`.
- **Contract:** **sourced only**. The caller sets `TOTAL_STAGES` before its first `stage`.
- **Public functions:** `stage`, `say`, `step`, `note`, `warn`, `pause`, `confirm`, `ask`, `ask_secret`,
  `finish`, `banner`, `open_url`, `write_env`, `set_secret`, `set_var`.

### `lib/roles.py`

Canonical seat-role vocabulary (`pm`, `architect`, `looper`, `docs`, `gh`,
`helper`), normalizing legacy names. A reviewer whose role equals its key stays
custom. Touch it only when roles are added or renamed.

- **Consumers:** `lib/setup.py` (`from roles import seat_role, seat_roles`); compiled by
  `make lint`. Tests: `test_attention.py` (role normalization cases).
- **Contract:** imported (`lib` is on setup.py's path); not a CLI.
- **Public functions:**
  - `seat_role(seat_key, seat_dict)` — one seat's canonical role.
  - `seat_roles(existing_seats)` — `{seat_key: role}` for a whole roster.

### `lib/pyenv.sh`

Resolves a Python 3.11+ interpreter with native `tomllib` — the DOG-1 rule that every
python invocation goes through one resolver with one remedy message. Touch it only when
interpreter floors change.

- **Consumers:** `Makefile`, `herdr-loop-swarm.sh`, `loop-bot-herd.sh`, `lib/common.sh`,
  `lib/config.sh`, `lib/preflight.sh`, the `lib/cli/stampede-*` wrappers. Tests:
  `test_cli.sh`, `test_briefs.sh`, `test_attention.sh`.
- **Contract:** sourced (exports the resolution helpers); directly executable — bare
  `lib/pyenv.sh` prints the resolved interpreter path. Three underscore helpers.
- **Public functions:**
  - `resolve_python` — absolute path to a tomllib-capable python3, or exit 1 with the remedy.

### `lib/preflight.sh`

The dependency matrix run before launch: herdr daemon, jq, git, python3 with
tomllib, timeout(1), gh auth, provider runtimes (advisory), and whether the directory is a
git work tree (advisory). It also holds startup hygiene (HYG-1), the clearances
the launcher applies once those checks pass. Touch it when dependencies, remedies, or what a
boot clears change.

- **Consumers:** `herdr-loop-swarm.sh` (`preflight_run`, then `gate_parity_check` after
  `ensure_profile`) and `lib/cli/stampede-doctor.sh` (`preflight_run`, then
  `pf_check_gate_parity`). Tests: the doctor suites for the checks;
  `test_gate_parity.sh` for the CI comparison; `test_preflight_hygiene.sh` for hygiene.
- **Contract:** sourced for its `pf_*` primitives; directly executable —
  `lib/preflight.sh [--quiet] [--json]`. Five underscore helpers (not surface).
- **Public functions:**
  - `pf_record` — record one check result (+remedy).
  - `pf_check_herdr` / `pf_check_bin` / `pf_check_python` / `pf_check_timeout` / `pf_check_gh` / `pf_check_agents` / `pf_check_git_repo` — the checks.
  - `gate_parity_check DIR TEST_CMD` — one `STATUS|DETAIL` line (`ok` or `warn`) comparing CI `run:` steps to the Suite Gate (CI-PARITY-2). Not part of `preflight_run`. `herdr-loop-swarm.sh` calls it right after `ensure_profile` and prints a warning only.
  - `pf_check_gate_parity DIR TEST_CMD` — records that line as an advisory `gate-parity` row. `stampede doctor` calls it after `preflight_run`. It never records `error`, so it cannot change `preflight_exit_code`.
  - `preflight_run` — run them all for a target dir. Read-only: it clears nothing. It does not call the gate-parity check.
  - `preflight_hygiene [DIR]` — startup clearance (HYG-1). An action, not a check, so only
    the launcher calls it, right after `preflight_run` passes — `stampede doctor` diagnoses
    a repository and must not mutate it. `DIR` is `$STATE_DIR`, else
    `${REPO_DIR:-$PWD}/.herdr-swarm`. It reports, and never fails a boot.
    - `pf_hygiene_lock LOCK_DIR LABEL` — break a lock whose holder pid is dead, through
      `lock_reap_stale` (`lib/common.sh`), with the warning the point-of-use breaks print.
      A live holder, an unreadable pid and a lock that changed hands are each left in place.
    - `pf_hygiene_gate_tmp STATE_DIR` — `rmdir` the empty directories under `gate-tmp/`,
      then `gate-tmp/` itself, and only while no supervisor, gate job or arbiter lock is
      live. Nothing with content is touched, and `gate-logs/`, `session-verdicts.jsonl`,
      `integration.jsonl`, `traces/` and `salvage/` never are.
  - `preflight_exit_code` / `preflight_report_text` / `preflight_report_json` — verdict and reports.

### `lib/common.sh`

Shared utilities everything sources: slugify, session ids, the hermetic gate executor and
its bound, timeout resolution, evidence hashing. Touch it rarely and carefully — everything
depends on it.

- **Consumers:** sourced by 17 shell entry points (`herdr-loop-swarm.sh`,
  `loop-bot-herd.sh`, `scripts/worktree-sweep.sh`, and the lib modules). Tests:
  `test_gate_hermetic.sh` for the gate itself; `test_console_helpers.sh` for the console
  helpers; `test_preflight_hygiene.sh` for `lock_reap_stale`; `test_async_gate.sh`,
  `test_arbiter.sh`, `test_headless.sh`, `test_cli.sh` through its consumers.
- **Contract:** sourced for its functions; directly executable —
  `bash lib/common.sh gate DIR TMPDIR SECONDS CMD [PROFILE]`, the gate from the command
  line with the function's argument positions. Three underscore helpers.
- **Public functions:**
  - `slugify` — safe identifier from any string.
  - `say` / `step` / `note` / `warn` / `good` / `bad` — the console vocabulary: plain line,
    step bullet, dim note, warning, success, failure (`bad` writes to stderr). Each is
    defined only when the caller has not already defined it (SEATMOD-2): a sourced file
    replaces same-named functions, and `bad` is the failure counter in the shell test suites that define it.
  - `telemetry_session_id` — stable per-project session id.
  - `herdr_has_wait_output` — capability probe for herdr read flags.
  - `gate_exec DIR TMPDIR SECONDS CMD [PROFILE]` — run `sh -c CMD` in DIR under an explicit
    allowlist: `PATH`, `HOME`, `CI=true`, the `TMPDIR` passed, and the toolchain variables
    the profile approves (ARB-HERM-1, GATE-HERM-2, #164). Exit 124 expired, 125 no runner
    or runner failed, 126/127 cannot execute or not found, 128+N died by signal, and 127
    when DIR is missing. The line naming the profile is written after the suite, so it
    comes last.
  - `resolve_gate_timeout` — the gate's bound, in order: `TIMEOUT_BIN` (strict), `timeout`,
    `gtimeout`, then `lib/gate_timeout.py`. Or the remedy and rc 1, which callers must
    treat as "this gate cannot run" and never as a verdict.
  - `gate_tree_matches` — HEAD == sha and tree pristine (untracked counts as drift).
  - `resolve_timeout` — find a runnable timeout(1) or say the remedy (DOG-15). Binary-only
    on purpose: `lib/headless.sh`, `lib/providers.sh` and `lib/preflight.sh` run
    `$TIMEOUT_BIN` themselves.
  - `evidence_host` / `evidence_sha256` — receipt material for verdict records.
  - `lock_reap_stale LOCK_DIR [release]` — remove a pid-stamped mkdir lock when its holder
    pid is dead, deciding that again under an exclusive `flock` on `LOCK_DIR.reap`, right
    before the removal, so a stale observer cannot remove a new live owner (HYG-1). With
    `release`, remove it only when the shell that calls it is the holder. An unreadable pid
    or a holder this user cannot signal keeps the lock. Needs `$PYTHON_BIN`. Silent, and
    exit 0 for a kept lock: callers re-inspect the lock path to learn what happened.

### `lib/gate_timeout.py`

`timeout(1)` for the suite gate on a host with no coreutils (GATE-HERM-2, #164). Touch it
only where the gate's exit codes or signal behaviour must change, and keep it matching GNU
timeout wherever the callers observe it.

- **Consumers:** `lib/common.sh` — `resolve_gate_timeout` picks it and `gate_exec` runs it.
  Compiled by `make lint`. Tests: `test_gate_hermetic.sh` for its contract, with both
  timeout binaries hidden; `test_async_gate.sh` and `test_arbiter.sh` through the gates.
- **Contract:** executed as `python3 lib/gate_timeout.py SECONDS COMMAND [ARG...]`, where
  COMMAND is `env -i … sh -c "$TEST_CMD"`. The command starts in a session of its own, so
  it is in a process group of its own and a signal aimed at the gate does not reach it.
  - Expiry: TERM to that group, then KILL 5 s later. Exit 124.
  - Otherwise: the command's own exit status, or 128+N when it died by signal N.
  - TERM, INT or HUP received by the runner go to the group first; then the runner dies by
    the same signal, so a shell waiting on it sees 128+N.
  - Anything wrong with the runner itself is 125, never 0 and never the suite's status.

### `lib/tickets.py`

The one Ticket Eligibility module (ELIG-1, ADR 0020): the ticket-frontmatter parser.
Headless asks `eligible`; partition asks `record` and `claims`. Touch it only when the status
vocabulary or the eligibility rules change, and together with `CONTEXT.md` §16.

- **Consumers:** `lib/partition.sh`, `lib/cli/stampede-headless.sh`. Tests:
  `test_tickets.sh`, `test_partition.sh`.
- **Contract:** executed. `record ID_OR_FILE --repo DIR` prints the parsed frontmatter as
  one JSON object (rc 0 found, 1 not). `eligible ID_OR_FILE --mode MODE --seat NAME --repo
  DIR` prints `eligible` or `ineligible: REASON` (rc 0, 1, and 2 for no such ticket).
  `claims --repo DIR` lists every ticket holding its `owns:` paths. `eligible` keeps a
  `blocked_by:` or `depends_on:` id open when that ticket is missing, not terminal, or
  terminal (other than `superseded`) with an integration-ledger last row that is neither
  `integrated` nor `promoted`.

### `lib/mirror_plan.py`

The layout-mirror planner (MIRROR-1): one herdr tab's split records become the plan that
rebuilds the same arrangement with `pane.split`. Touch it only when herdr's `split_rect`
changes; the rounding rule is herdr 0.9.5's.

- **Consumers:** `lib/mirror.sh` (`mirror_plan_tabs`). Tests: `test_mirror.sh`.
- **Contract:** executed, pure, standard library only. One JSON object on stdin —
  `{"layout": <a tab's layout from herdr pane layout>, "folders": {pane_id: folder}}` — and one
  on stdout: `{"root": {pane, folder}, "splits": [{base, direction, pane, folder}]}`. Exit 1
  with one line on stderr for a malformed layout. Six underscore helpers are not surface.
- **Public names:**
  - `plan` — the plan for one tab, or `Malformed`.
  - `first_size` — the first child's cells along the split axis, by herdr's rule.
  - `f32` — the nearest 32-bit float, the arithmetic herdr does.
  - `Malformed` — the refusal for a layout the planner will not replay.
  - `main` — the command line.

## Execution, headless & telemetry

### `lib/attention.py`

The looper's attention policy as a durable state machine: which ticket is ready next, which
seats are free, alert throttling, pause/resume, quiet/medium/loud modes. Touch it when
dispatch selection or alert policy changes.

- **Consumers:** `herdr-loop-swarm.sh`, `loop-bot-herd.sh` (frontier drain, next-ticket),
  `lib/cli/stampede-attention.sh`, `lib/cli/stampede-autopilot.sh`. Tests:
  `test_attention.py`, `test_attention.sh`, `test_autopilot.sh`.
- **Contract:** executed — `python3 lib/attention.py mode|event|resume|next <repo> [values…]`
  (`next` accepts only `auto`). State lives in `<repo>/.herdr-swarm/attention.json`.
  Twelve private methods, plus `_agy_failure_message` (not surface).
- **Public surface:** class `Attention(repo)` — `mode`, `set_mode`, `is_paused`, `resume`,
  `seat_ready`, `seat_has_outstanding_work`, `profile_value`, `github_repo`, `gate_ready`,
  `issue`, `issue_ready`, `list_issues`, `map_body`, `map_tickets`, `local_ticket_path`,
  `local_ticket_status`, `local_ticket_ready`, `next_ready_ticket`, `dispatch`, `repair`,
  `ask`, `event`.

### `lib/headless.sh`

Subprocess harness for unattended batches: spawn workers with timeouts, reap exits, count
attempts, dead-letter with reasons, drain-and-release on completion (ADR 0015/0016).
Touch it when batch execution or dead-letter policy changes.

- **Consumers:** `loop-bot-herd.sh` (headless-mode seams), `lib/cli/stampede-headless.sh`.
  Tests: `test_headless.sh`, `test_async_gate.sh`, `test_cli.sh`.
- **Contract:** sourced (its functions drive the batch loop); directly executable —
  `lib/headless.sh spawn <worker> <brief> <worktree> [kind] | status <worker> | kill <worker> [sig] | reap | deadletter-check <session> [state-dir] [since-index]`.
  The batch users run is `stampede headless`. One underscore helper.
- **Public functions:**
  - `headless_spawn` — spawn a worker subprocess for a ticket (pidfile + log).
  - `headless_status` / `headless_kill` / `headless_reap` — lifecycle of one worker.
  - `headless_attempt_count` — a ticket's conclusive-failure count from the session log.
  - `headless_deadletter_due` / `dead_letter_record` / `headless_deadletter_count` — the dead-letter queue.
  - `headless_drain_and_release` — drain records already queued, then release leases whose tickets integrated.

### `lib/briefs.sh`

Renders `briefs/*.in.md` templates into `.herdr-swarm/briefs/` with per-project variables,
and delivers briefs by file path with a nonce acknowledgement. Touch it when briefs or
their delivery protocol change.

- **Consumers:** `herdr-loop-swarm.sh` (at `up`), `lib/standby.sh` (failover brief).
  Tests: `test_briefs.sh`.
- **Contract:** sourced; directly executable — `lib/briefs.sh render <dir> <slug> | deliver
  <seat> <brief>`. Exports `ARBITER_BIN` so templates name the governing arbiter (DOG-13).
  One underscore helper.
- **Public functions:**
  - `substitute_template` — argv-safe template substitution (values never become Python source).
  - `render_all_briefs` — render the full set for a target dir + slug.
  - `deliver_brief_nonce` — one `herdr agent prompt` with the brief path (`--wait` when that flag exists). No Enter follow-up; failures return 1.

### `lib/telemetry.py`

Local-only event log: structured JSONL under `.herdr-swarm/traces/` plus the live ANSI
stream. A bounded launch shows it in the Logs tab `telemetry-stream` pane; a legacy
unbounded install shows it in the Ops anchor. Zero network — nothing leaves the machine.
Touch it when event shapes or the stream display change.

- **Consumers:** `herdr-loop-swarm.sh`, `loop-bot-herd.sh`, `lib/arbiter.sh`,
  `lib/cli/stampede-quota.sh`; compiled by `make lint`. Tests: `test_telemetry.sh`.
- **Contract:** executed — `python3 lib/telemetry.py log <session> <event> <agent>
  <ticket> '<json>' --trace-dir <dir> | stream <session> <trace-dir>`. Four private
  helpers (not surface).
- **Public functions:**
  - `resolve_trace_dir` — pin the trace directory for a session.
  - `log_event` — append one JSONL event.
  - `badge_for` / `format_event` — stream display formatting.
  - `stream` — the live follow loop.

### `lib/quota.sh`

Point-in-time quota probing for shared provider accounts and the dispatch gate that defers
work while a wall is observably up (positive signals only — no signal never pauses
anything). Touch it when quota semantics change.

- **Consumers:** `loop-bot-herd.sh`, `lib/standby.sh`, `lib/cli/stampede-quota.sh`.
  Tests: `test_quota.sh`, `test_standby.sh`.
- **Contract:** sourced; directly executable — `lib/quota.sh gate <kind> <seat>
  [target_dir] | wait <seat> <pane> [timeout_ms]`. Two underscore helpers.
- **Public functions:**
  - `quota_probe_kind` — probe one seat's kind (`ok:<n>s`, `unknown`, errors).
  - `quota_probe_openrouter` — credits probe through the optional proxy credentials.
  - `quota_wait_banner` — block until a banner's countdown passes.
  - `quota_gate` — the dispatch gate with first-sight registration of banners.

### `lib/gh_sync.sh`

Two-way reconciler between local Wayfinder tickets (`maps/tickets/*.md`) and GitHub issues:
plans creates/closes/updates, applies only under `--apply`. Touch it when ticket↔issue
sync rules change.

- **Consumers:** human-run directly (no runtime consumer); sources `lib/profile.sh` for
  the repo slug. Tests: `test_gh_sync.sh` (fake `gh`), `test_repo_state.sh`.
- **Contract:** executed — `lib/gh_sync.sh [--dry-run] [--apply|--sync] [--repo OWNER/REPO]
  [--target-dir DIR] [--direction push|pull|both] [--ticket ID_OR_FILE] [--json] [--quiet]`
  (default: dry-run).
- **Public surface:** `show_help`; the reconciliation engine is the script's `main` flow
  (not function surface).

## CLI command modules (`lib/cli/`)

All thirteen are convention-dispatched by `bin/stampede`: the file sources, the function
`stampede_cmd_<command>` (dashes folded to underscores) runs with the remaining
arguments. Each wrapper is deliberately thin — policy lives in the module beneath it.

### `lib/cli/stampede-arbiter.sh`
- **Command:** `stampede arbiter [dir] <subcommand> [args…]`
- **Purpose:** human wrapper on `lib/arbiter.sh` — `init-ref`, `drain`, `promote`,
  `enqueue`, `enqueue-and-drain`, `grant-session`, `revoke-session`, `pr-body`,
  enforcing execution against the right target repo.
- **Public function:** `stampede_cmd_arbiter`.

### `lib/cli/stampede-attention.sh`
- **Command:** `stampede attention [dir] [quiet|medium|loud|resume TICKET|next [auto]]`
- **Purpose:** front-end for reading and steering the attention policy state.
- **Public function:** `stampede_cmd_attention`.

### `lib/cli/stampede-autopilot.sh`
- **Command:** `stampede autopilot [dir] on|off|status [--ttl SECONDS]`
- **Purpose:** compose existing switches into fast local integration — quiet attention,
  deterministic intake, per-pass drains, a TTL'd promote grant; `off` restores.
- **Public function:** `stampede_cmd_autopilot`.

### `lib/cli/stampede-doctor.sh`
- **Command:** `stampede doctor [dir]`
- **Purpose:** run preflight + provider checks + herdr daemon inspection and print
  actionable remedies.
- **Public function:** `stampede_cmd_doctor`.

### `lib/cli/stampede-headless.sh`
- **Command:** `stampede headless [dir] [--max-tickets N] [--timeout M]`
- **Purpose:** the unattended batch: dispatch→gate→enqueue per backlog or queued ticket, then drain
  records already queued and release integrated leases; no panes; dead-letters failures and exits
  non-zero on them.
- **Public function:** `stampede_cmd_headless`.

### `lib/cli/stampede-init.sh`
- **Command:** `stampede init [dir] [--non-interactive] [--preset minimal|standard] [--kinds kind1,kind2] [--force]`
- **Purpose:** generate a valid project-local `swarm.config.toml` from detected runtimes
  and presets.
- **Public function:** `stampede_cmd_init`.

### `lib/cli/stampede-models.sh`
- **Command:** `stampede models [dir] [--seat SEAT=KIND:MODEL:EFFORT]… [--yes] [--dry-run] [--up]`
- **Purpose:** one stage per enabled seat — type (installed kinds the seat allows), model (listed live, with
  cost tier; any typed id is taken) and effort (only for kinds with a flag) — then a review table and diff.
  The proposed file must pass `config_dump_env` and `providers_check_opencode_models` before it replaces
  `<dir>/swarm.config.toml`. Enter keeps every current value. `--up` (or yes at the last prompt) runs
  `stampede up` next. `--seat`/`--yes` skip the stages.
- **Public function:** `stampede_cmd_models`.

### `lib/cli/stampede-mirror.sh`
- **Command:** `stampede mirror <herdr-workspace-id> [--dry-run]`
- **Purpose:** arguments and help for the layout mirror. `_mirror_usage` is not surface.
- **Public function:** `stampede_cmd_mirror`.

### `lib/cli/stampede-quota.sh`
- **Command:** `stampede quota`
- **Purpose:** print provider account headroom across configured backends. One underscore
  helper.
- **Public function:** `stampede_cmd_quota`.

### `lib/cli/stampede-setup.sh`
- **Command:** `stampede setup [dir] [args…]`
- **Purpose:** run `lib/setup.py`'s guided wizard against a target repo.
- **Public function:** `stampede_cmd_setup`.

### `lib/cli/stampede-status.sh`
- **Command:** `stampede status --rich [--json] [--window DAYS] [dir]`
- **Purpose:** the session trust dashboard — activity, event counters, worker states,
  trust-tax — read from traces. Five underscore helpers.
- **Public function:** `stampede_cmd_status`.

### `lib/cli/stampede-version.sh`
- **Command:** `stampede version`
- **Purpose:** print the semver from `VERSION`, plus `git describe --tags --always
  --dirty` when the checkout is a git repository. Changelog alignment is `make version-check`.
- **Public function:** `stampede_cmd_version`.

### `lib/cli/stampede-worktree.sh`
- **Command:** `stampede worktree [dir] [--apply] [--force] [--swarm-only] [--slug <slug>] [--base <ref>]`
- **Purpose:** audit and safely prune registered worktrees; dispatches to
  `scripts/worktree-sweep.sh`.
- **Public function:** `stampede_cmd_worktree`.
