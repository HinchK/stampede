# Changelog

All notable changes to Stampede are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). The tree is
pre-1.0: the public surface is not frozen.

`make version-check` fails when the top entry below disagrees with
`VERSION`. Tagging is a human act — nothing in this repository pushes.

## [Unreleased]

### Added
- `stampede models` (MODELS-1): a wizard with one stage per enabled seat to choose its type (kind), model (listed
  live from `agy models`, `opencode models` or `pi --list-models`; the current Claude family for claude) and
  effort, then review a table and diff and write `swarm.config.toml` in place, keeping comments. `--seat
  SEAT=KIND:MODEL:EFFORT`, `--yes`, `--dry-run` and `--up` cover scripted use and go straight on to `stampede up`.
- Seat `effort` key: bound as `SEAT_EFFORT_<key>`, validated against the primary kind at parse time, and passed
  to the primary kind only as `--effort` (claude, agy) or `--thinking` (pi). opencode has no effort flag, so
  effort on an opencode-primary seat is a config error.

### Fixed
- A suite that dies before its summary exits 0 on the bash 3.2 floor (an unbound variable and a failed `source`
  both leave a pending status of 0), so `make test` called dead suites green. Every suite now adopts the abort
  sentinel `tests/helpers/suite-guard.sh`: a mid-run death is red and named unless the suite reaches its own
  summary. Deliberate guard exits are no longer mislabelled as aborts, prerequisite gaps (jq, a tomllib Python,
  `timeout(1)`) fail once with the remedy instead of printing SKIP and exiting 0, toothless `[[ … ]] && ok`
  assertions gained `|| bad`, and the killed-drain test ends the drain's whole process tree, gate child
  included (VERDICT-4).
- Config values never run code (CFG-INJ-1, #241). A seat key in `swarm.config.toml` became part of a variable name
  the launcher `eval`s, so `[seats."a;touch FILE;x"]` ran `touch`. `config_get` and `render_all_briefs` pasted the key
  path and slug into Python source. Keys and names are now validated and the rest travel as argv. Brief rendering
  and `standby` now stop on an invalid config instead of carrying on with defaults.
- `down` closes only a workspace the swarm created, and targets the ledger's workspace rather than the caller's
  (DOWN-SWEEP-1, #243). `up` run from another pane in the repo re-attaches to the swarm's own workspace.
- The worktree sweep no longer deletes gitignored files (a `.env`, local data): a tree holding them is dirty, never
  `[SAFE]`.
- A stale or unresolvable `ARCH DONE` anchor that stays visible in a pane is recorded once per (ticket, sha, kind)
  once its nudge has been delivered, instead of once per supervisor pass (DRIFT-DEDUP-1); one live ledger had held
  109 rows for 2 tickets. A nudge that is lost is retried on the next pass, and each row says whether it was
  delivered. A cleaned-up tree at the same sha is still gated, and headless batches keep one row per attempt.

### Changed
- Stale model defaults replaced: `gemini-3.8-*` and `gemini-2.5-flash` become `gemini-4-neon-*`, and
  `claude-5-5-sonnet` and the `sonnet`/`haiku` aliases in `stampede setup` become `claude-sonnet-5-5` and
  `claude-haiku-5-5`. `cost_tier` reads `-low`/`-medium`/`-high` suffixes. The plan table shows `kinds[0]` as the
  engine kind (it showed `agy` for seats with a `kinds` list).

- Verdict rows and `integration.jsonl` rows carry the project's telemetry `session_id`, and each
  `loop-bot-herd.sh dispatch` logs a `dispatch.prompt` event with its measured size in bytes (SESSION-1), so the
  traces, verdicts and queue written under one state directory can be joined on one key. A failed session-id mint
  never blocks a ledger write; the field is simply left out.
- Seat keys must match `[A-Za-z_][A-Za-z0-9_]*` and seat names `[a-z][a-z0-9_-]*`; anything else is a launch-time
  `config error`. `stampede setup` output already complies.
- Seat ledgers written before this release have no `workspace_created`, so `down` keeps their workspace open. Close
  it once by hand; the next `up` records the flag.
- Merged seat worktrees holding ignored build output (`node_modules`, caches) are no longer auto-pruned by the
  sweep. Remove them by hand.

## [0.7.0] — 2026-12-08 (self-healing startup, hermetic gates, one eligibility module, layout mirror)

**Upgrade note.** Suite gates now run under an environment allowlist (GATE-HERM-2, see *Changed*). A project
whose suite passed only because an unlisted ambient variable leaked through (`LANG`, `PYTHON_BIN`, `GIT_*`, …)
goes RED until its `profile.env` lists that variable in `TOOLCHAIN_VARS`.

### Added
- **One ticket eligibility module** (ELIG-1, ADR 0020): `lib/tickets.py` (`record` / `eligible` / `claims`) is
  the single authority for reading tickets and deciding dispatch. Partition and the headless picker ask it. A
  `queued` ticket is intake and no longer holds its `owns:` paths; a missing or unknown status fails closed; a
  terminal ticket holds its paths only while its work is still queued for the arbiter.
- **Self-healing seat seating** (SEAT-1): a seat that dies, hangs or fails to start no longer aborts the boot.
  The pane is recycled and the provider chain retried (`SEAT_LAUNCH_PENDING_GRACE_MS`, `SEAT_START_RETRIES`);
  only a seat still dead after the retries fails closed, tearing down what this boot created.
- **`stampede mirror <herdr-workspace-id> [--dry-run]`** (MIRROR-1, ADR 0021): copy one `herdr` workspace's layout
  into Herdr.app as idle shells — a space named after the workspace, the same tabs in the same order, the same panes
  in the same places, one login shell per pane in that pane's folder. The arrangement is replayed from
  `herdr pane layout` with `do pane.split`. The `herdr` workspace is only read; nothing runs, moves, is typed or is
  closed. Every created terminal carries `stampede.mirror.ws` and `stampede.mirror.pane` labels, written at once:
  they are the record, and a second mirror of the same workspace is refused while they are live. A failed build
  prints the command that closes its space and never runs it. Exit 0 built and verified, 1 refused or failed, 2 usage.
- **`stampede up` reconciles the worktree pool before seating** (SWEEP-1, design §4.A). Before the seating loop,
  the launcher runs `scripts/worktree-sweep.sh --apply --force --swarm-only --slug <slug>` behind a step banner;
  a nonzero sweep exit fails the boot closed. A crashed or interrupted swarm boots clean on the next start with no
  operator surgery.
- `--swarm-only` (with `--slug`, `$PROJECT_SLUG`, or the slugified repo name) on `scripts/worktree-sweep.sh`: the
  sweep acts only on paths under `.herdr-swarm/worktrees/` on branches `swarm/<slug>/*`. Foreign worktrees,
  personal branches and detached trees (the arbiter's integration worktree) survive even under
  `--apply --force`.
- Fail-closed liveness under `--swarm-only`: a `seats.json` entry is abandoned only on positive death evidence —
  holder pid dead (`kill -0`), pane absent per `herdr pane list`, or branch merged into the base. A failed pane
  query keeps the worktree with a warning naming the seat and the probe, so a booting swarm never prunes a live
  sibling on a transient failure. A worktree in scope but absent from the ledger is only removed when merged and
  clean — never on dirty or unmerged state.
- Auto-commit salvage: an abandoned seat worktree is committed with `git add -A` and its branch renamed to
  `salvage/<slug>/<seat>-<timestamp>`, so the salvage branch is the worktree's complete final state (tracked
  modifications and untracked files both). The untracked `cp -R` into `.herdr-swarm/salvage/` stays, now with an
  `AUDIT.txt` recording seat, branch and timestamp.

- `lib/gate_timeout.py`: `timeout(1)` for a suite gate on a host with no coreutils (GATE-HERM-2, #164). A gate's
  bound now resolves in order `TIMEOUT_BIN` (strict), `timeout`, `gtimeout`, then this runner. Expiry sends TERM
  to the suite's whole process group and KILL five seconds later, so nothing the suite spawned outlives the gate.
  This covers the arbiter, both supervisor gate paths and the command line. The launcher's preflight still
  requires `timeout(1)`, because headless workers are bounded with `timeout -k`.
- `bash lib/common.sh gate DIR TMPDIR SECONDS CMD [PROFILE]`: the gate from the command line, with the function's
  argument positions.
- `TOOLCHAIN_VARS` in a project's `profile.env`: the space-separated names, or `NAME=value` literals, of the
  toolchain variables its suite may see. `PATH`, `HOME`, `TMPDIR`, `CI`, `REPO_DIR`, `STATE_DIR`,
  `PROJECT_SLUG*`, `SWARM_CONFIG_NAME*`, `STAMPEDE_CONFIG*` and `HERDR_*` are never passed.
- `tests/helpers/timeout-fixture.sh`: a PATH with `timeout` and `gtimeout` really hidden, so the gate suites
  exercise the Python runner.

- **Startup hygiene: every boot starts from a clean transient state** (HYG-1, design §4.D.1–D.2). Right after the
  preflight checks pass, `stampede up` breaks `provision.lock` and `arbiter.lock` whose holder pid is dead, and
  removes the empty directories under `.herdr-swarm/gate-tmp/`, then `gate-tmp/` itself. Each lock goes through
  the flock-guarded reaper (`lock_reap_stale`, now in `lib/common.sh`), which reads the holder again under the
  reap guard — so a lock that changed hands is left alone. A live holder is left with a note; a lock whose pid
  cannot be read is left with a warning that names the path to remove by hand.
- Gate scratch is cleared only while the swarm is provably quiet — no live supervisor, no unfinished gate job,
  no held `arbiter.lock` — because a gate creates its directory before its suite writes anything, and a signal
  that cannot be read counts as live. `rmdir` is the whole removal: a directory that still holds files is never
  touched, and `gate-logs/`, `session-verdicts.jsonl`, `integration.jsonl`, `traces/` and `salvage/` never are.
  Hygiene reports and never fails a boot. `stampede doctor` does not run it: a diagnosis must not mutate the
  repository it is pointed at.
- The user guide covers the whole startup sequence — the sweep, the salvage policy, seat recovery, hygiene and
  a recovery runbook — in *Startup self-healing and worktree management* (DOC-1, design §4.E).

### Changed
- The per-seat boot state machine lives in `lib/seating.sh` (`seat_boot`) (SEATMOD-1); the console helpers
  (`say`/`step`/`note`/`warn`/`good`/`bad`) move to `lib/common.sh`.
- One salvage core, `worktree_salvage` in `lib/worktree.sh`, serves the sweep and teardown (SALV-1). It refuses
  root checkouts and ignored files, and auto-commits the complete final state. `worktree_prune` with `FORCE=1`
  no longer skips preservation; that was the last silent data-loss path.
- The four seat and layout suites share one fake `herdr` (`tests/lib/fake_herdr.py`) instead of four drifting
  copies (FAKE-1).
- **A suite gate runs under an allowlist.** `gate_exec` passes a suite exactly `PATH`, `HOME`, `CI=true` and the
  `TMPDIR` its caller chose, plus the profile's approved toolchain variables (GATE-HERM-2, #164). `env -u` could
  only name what to remove, and everything it missed (`LANG`, `PYTHON_BIN`, `GIT_*`, `TERM`) reached the suite.
  **A suite that passed only on an unlisted ambient variable goes RED until the profile lists it.** One suite in
  this repo did: `tests/test_queue_writes.sh` handed its gated command two FIFO paths through the environment,
  and now writes them into the command.
- The worker gate and the integration gate read the same profile: the supervisor hands `PROFILE_ENV` to the
  arbiter, and a standalone `bash lib/arbiter.sh drain` defaults to `<REPO_DIR>/.herdr-swarm/profile.env`. Every
  gate log ends with one line naming the profile and what it passed.
- A gate that cannot be bounded still records no verdict (DOG-15). The reason now reads "no runnable timeout(1)
  and no Python for lib/gate_timeout.py". A missing runner file counts as "cannot run" rather than exit 2, which
  the arbiter reads as a failing suite, and a fault inside the runner exits 125.
- `tests/test_async_gate.sh` and `tests/test_arbiter.sh` no longer stop on a host with no timeout binary.

### Fixed
- A ticket's `blocked_by:` no longer releases it while a resolved blocker's work is still queued for the arbiter
  and not yet integrated. Dependents waited only for the blocker's status, so they could branch from a base
  missing that work. Blockers now use the same integration-ledger evidence as path claims (ADR 0012, ADR 0020
  decision 4). The ledger's last row per ticket decides: a ticket that conflicted at one sha and integrated at
  a later one is released, where it used to hold its paths forever.
- `lib/common.sh` no longer replaces a caller's console helpers (SEATMOD-2). Twelve suites define their own
  `bad()` to count failures; since SEATMOD-1 a failed assertion in them printed ✖ and the suite still exited 0.
- Under `--swarm-only` the sweep salvages a dirty in-scope worktree only on death evidence (SWEEP-2). An
  unledgered dirty worktree (a sibling swarm's live seat) is preserved with a warning.
- An inconclusive integration gate (timeout, missing executable, harness failure) is recorded as UNDETERMINED
  and left queued with the integration ref unchanged. An assertion failure, or a tree that is not the
  candidate before or after the suite, is `integration_red`.
- Claude seats wait for readiness through `agent wait` (interactive-ready); the TUI's alternate screen scrolled
  the brief anchor away and `pane wait-output` timed out. Unready critical seats are reported at startup.
- `scripts/ci-local.sh --gnu-sim` never ran the gate. It started `make check` in a stock `ubuntu:24.04`, which
  has no `make`, `shellcheck`, `git`, `python3` or `jq`, so every default run ended in the runtime's
  `exec: "make": executable file not found in $PATH` (CI-PARITY-1, audit D25). The image is now built on
  first use from what CI's ubuntu leg gives the gate, the pinned shellcheck among it, and reused after that;
  `CI_GNU_SIM_IMAGE` still names a ready image and is used as it is. A toolchain check runs ahead of
  `make check` in either image, so one without the tools is refused by name. With the built image,
  `--strict` judges parity by the pin it carries; the host's shellcheck no longer decides it. A build that
  fails exits 1 and says the gate did not run: no local run stands in for it. CI builds the image on its Ubuntu
  leg (`tests/test_ci_local.sh` with its real-runtime section on), so the Dockerfile cannot rot unnoticed.
- CI pins shellcheck at v0.12.0, and the 62 `cmd | grep -q PAT` sites under `pipefail` in `lib/`, `loop-bot-herd.sh`
  and `tests/` now read from a process substitution or a here-string, so grep's own exit status decides (CI-PIN-2).
  Under 0.12's SC2337, `grep -q` exits at the first hit, the producer can take SIGPIPE, and the pipeline returns
  the producer's 141: a pattern that matched could be reported as no-match.

## [0.6.1] — 2026-11-08 (public readiness, quad-pane floor, lib guide, and test hermeticity)

### Added
- Tab pane ceiling of <= 4 panes with dedicated 2x2 'logs' tab for model-free views (telemetry-stream, supervisor, worklog, handoff), preventing UI crushing and enforcing ADR 0011 floor geometry (#T-LAYOUT-4PANE).
- Comprehensive lib/ usage guide at `docs/lib-guide.md` documenting all 31 library modules, purpose, consumers, contracts, and public API surface (#LIBDOC-1).
- Whole-repository ponytail audit report committed at `docs/audits/2026-11-08-ponytail-audit.md` triaging 20 numbered findings and 33 deferred items (#AUDIT-1).
- Architectural Decision Record ADR 0020 (`docs/adr/0020-ticket-eligibility-and-status-categories.md`) establishing unified status categories and non-blocking terminal ticket claim rules (#ELIG-1).
- `stampede worktree [dir] [--apply] [--force] [--base <ref>]` (PR #183):
  single-command Git worktree audit and safe sweep. Audits registered git
  worktrees, categorizing them against a base reference (`origin/main`,
  `main`, or custom). Safely prunes clean merged worktrees under `--apply`,
  preserves live Herdr seats and locked registrations, preserves dirty
  trees unless `--force` checkpoints tracked modifications and salvages
  untracked files to `.herdr-swarm/salvage/`, and operates safely when invoked
  from inside linked seat worktrees without pruning the root checkout.
- `stampede autopilot <repo> on|off|status` (#AUTOPILOT-1): one command that
  composes the existing switches into a fast mode — quiet attention,
  deterministic intake, a per-pass arbiter drain, and a TTL'd promote grant
  so greens integrate and promote locally without the manual ceremony. The
  suite gate, the state locks, the agent-pane promote block, and pushing
  stay enforced; `off` restores the previous attention mode. `promote` is
  now a silent no-op when the base branch is already at the integration tip.

- Four borrows from the 2026-11-07 prior-art survey:
  - A GREEN gate records files outside the ticket's `owns:` line in
    `owns-violations.jsonl` (the existing `partition_drift_check`, now
    called). Never blocking.
  - A RED gate first runs the suite once at the worker's merge-base; when
    the base fails too the verdict is `base_red`, the human is notified,
    and the worker is not sent into a repair loop (a headless batch
    dead-letters it with that reason). A base that cannot run the suite at
    all (exit 126/127) attributes nothing and stays an ordinary RED.
    A base timeout (exit 124) or signal termination (exit 128+) is treated
    as environmental load rather than a broken base: it attributes nothing,
    is not cached in `base-gates/`, and allows subsequent passes to re-measure.
  - A ticket whose `blocked_by:` / `depends_on:` names an unresolved (or
    unknown) ticket is not dispatched, interactively or headless.
  - A failed `herdr agent prompt` warns instead of vanishing behind
    `|| true` at the six kickoff/notice/feedback sites.

### Fixed
- Autopilot test hermeticity (#TEST-ISO-1): `tests/test_autopilot.sh` re-executes
  scrubbed of ambient `HERDR_*` context, pins the agent-pane grant refusal tooth,
  and captures assertion diagnostics on non-zero returns, restoring green test
  parity across all seated agent panes, CI, and plain shells.
- `stampede worktree [dir] [--apply] [--force] [--base <ref>]` (PR #183):
  single-command Git worktree audit and safe sweep. Audits registered git
  worktrees, categorizing them against a base reference (`origin/main`,
  `main`, or custom). Safely prunes clean merged worktrees under `--apply`,
  preserves live Herdr seats and locked registrations, preserves dirty
  trees unless `--force` checkpoints tracked modifications and salvages
  untracked files to `.herdr-swarm/salvage/`, and operates safely when invoked
  from inside linked seat worktrees without pruning the root checkout.
- `stampede autopilot <repo> on|off|status` (#AUTOPILOT-1): one command that
  composes the existing switches into a fast mode — quiet attention,
  deterministic intake, a per-pass arbiter drain, and a TTL'd promote grant
  so greens integrate and promote locally without the manual ceremony. The
  suite gate, the state locks, the agent-pane promote block, and pushing
  stay enforced; `off` restores the previous attention mode. `promote` is
  now a silent no-op when the base branch is already at the integration tip.

- Four borrows from the 2026-11-07 prior-art survey:
  - A GREEN gate records files outside the ticket's `owns:` line in
    `owns-violations.jsonl` (the existing `partition_drift_check`, now
    called). Never blocking.
  - A RED gate first runs the suite once at the worker's merge-base; when
    the base fails too the verdict is `base_red`, the human is notified,
    and the worker is not sent into a repair loop (a headless batch
    dead-letters it with that reason). A base that cannot run the suite at
    all (exit 126/127) attributes nothing and stays an ordinary RED.
    A base timeout (exit 124) or signal termination (exit 128+) is treated
    as environmental load rather than a broken base: it attributes nothing,
    is not cached in `base-gates/`, and allows subsequent passes to re-measure.
  - A ticket whose `blocked_by:` / `depends_on:` names an unresolved (or
    unknown) ticket is not dispatched, interactively or headless.
  - A failed `herdr agent prompt` warns instead of vanishing behind
    `|| true` at the six kickoff/notice/feedback sites.

### Fixed
- `test_async_gate.sh` [1e] polls for the slow seat's verdict (15s bound)
  instead of a fixed 4s window, which flaked [1e]/[1f]/[6] on a stalled
  host; `expect()` failure text no longer swaps wanted and got.
- One project slug (#166, ADR 0019): the launcher, supervisor, standby,
  verify roster, `stampede arbiter` and `stampede autopilot` all take the
  slug from `[swarm] name` via `config_project_slug`, falling back to the
  profile `REPO` or directory name only when no name is set. Agent names,
  seat branches and the integration ref can no longer split across
  `swarm/<repo-slug>/…` and `swarm/<name>/…`.
- Gate suites run hermetically (#164): the arbiter's integration gate and
  the supervisor's sync, async and base gates run `TEST_CMD` through
  `gate_exec`, which strips `REPO_DIR`, `STATE_DIR`, the slug,
  `STAMPEDE_CONFIG*` and `HERDR_*` with `env -u` (an `unset` inside a
  function only peels a `VAR=x fn` prefix binding) so a suite cannot read
  the live swarm's state instead of its fixtures. `test_frontier_launch.sh` matches arbiter invocations, not the
  substring "arbiter" in the gate's own checkout path.
- `arbiter drain` no longer halts on the first conflict or
  `integration_red` (#172): independent work queued behind it integrates
  in the same drain. A record left `queued` (gate harness unavailable) or
  `superseded` (the queue changed under the gate) still stops the pass.
- A rejected review verdict anchor is harvested exactly once (#REV-ALERT-1,
  audit Must-fix #1): pane scrollback persists across supervisor passes, and
  a rejected anchor that was never recorded in the seen-file re-alerted —
  and in non-bounded mode re-prompted the looper agent — every 30 seconds
  forever, appending fail-closed history to reviews.json on each pass.
  Rejections are now marked seen, except the one repairable case (awaiting
  review with no reviewer assigned yet), which stays re-harvestable for the
  legacy redispatch path.
- Legacy numeric ticket rows can leave the integration queue again (#ARB-NUM):
  pre-ARB-STR enqueues wrote numeric ids, and the queue's own type-strict
  comparisons never matched them — status writes silently no-opped and every
  drain re-processed the record, adding an empty merge commit per pass. All
  queue-write comparisons now compare ticket ids as strings.

## [0.6.0] — 2026-11-05 (orchestration safety and bounded looper)

### Fixed
- Review verdicts require the assigned independent sender; self-reviewing
  quota failover stays deferred, and legacy pending reviews are redispatched.
- Queue writes are serialized, preserve compact JSONL, and keep arrivals and
  superseded candidates safe during an integration gate. Promotion bookkeeping
  covers only commits included in the promoted tip.
- Integration gates reject HEAD or visible file drift even after a passing test.
- Setup and attention share legacy/renamed architect role interpretation.
- Inline gates continue through the same review and enqueue policy as background gates.

### Changed
- **Bounded looper is a critical seated agent** (LOOPER-1): setup's default
  `attention.bounded_looper = true` launches the configured looper kind
  (AGY this release) like every other seat, or fails closed. A stale
  agentless/shell looper ledger fails `verify`. Worklog, troubleshooting,
  and handoff panes stay model-free.
- **Profile placeholders rejected:** cached `REPO="none"` is invalid;
  local-only uses `REPO_LOCAL_ONLY=1`. `TEST_CMD` of `""`, `none`, or
  `true` is not runnable. `up` and `status` warn when the suite gate is
  unavailable.

## [0.5.0] — 2026-10-05 (multi-provider UX, review loop, and headless batch drain)

### Added
- **Headless Batch Drain Mode** (`bin/stampede headless`): unattended queue
  drainer running worker CLIs as direct background subprocesses in isolated
  worktrees without opening Herdr panes or requiring display servers (HEADLESS-1..7,
  ADR 0015).
- **Headless Mode Safety & Hardening**: deterministic queue discovery over
  backlog tickets, in-batch critique loop on first RED, wall-clock timeout
  wrapping with SIGKILL escalation (rc 124), non-zero exit (rc 1) on dead
  letters, structured `.herdr-swarm/dead-letter.jsonl` with explicit worker log
  pointers, environment variable precedence (`emit_env_wins`), and worktree rc
  verification (HL-WT-1, HL-CFG-1, HL-RED-1, HL-TMO-1, HL-DOCS-1, PROVE-HEADLESS-1).
- **Headless Live-Seat Isolation**: headless workers are namespaced (`headless-<seat>`) so their ledger entry can never collide with a live interactive seat's record in `.herdr-swarm/seats.json` (HL-LEDGER-1).
- **Headless Dead-Letter Batch Scoping**: dead-letter counting is scoped to the active batch run (a since-index on the append-only log) rather than the stable per-project session, so historical dead letters no longer fail later all-green batches (HL-DL-1).
- **Headless Live Proof**: `stampede headless` proven end-to-end on this repository's own real backlog with full receipts, including two live-only defects found and fixed -- a stale nested worktree correctly refused, and a stale provider-model id in the project's `.opencode/opencode.json` (HORIZON-2, `docs/findings/headless-live-proof.md`).
- **`stampede quota`'s Antigravity/Gemini (agy) kind probe**, read-only, via pane-output scanning (QUOTA-1).
- **User-facing documentation for `stampede headless`** -- user guide section and README run-mode entry (HORIZON-4).
- **Autonomous Reviewer Loop**: multi-turn critique cycles (`[reviewer] loop = true`),
  structured `REVIEW VERDICT #<ticket> <sha> <PASS|BLOCK>` anchors, durable
  findings artifacts in `.herdr-swarm/reviews/<ticket>-<sha>.md`, and
  `ALERT_BLOCKED` budget ceilings (REV-1..5, PROVE-2, PROVE-3).
- **Session-Scoped Promote Authorization**: time-bounded human delegation
  (`bash lib/arbiter.sh grant-session [--ttl SECONDS]`) with
  `.herdr-swarm/promote-grant.json`, reusing `_arb_promote_pane_check()` to
  ensure agent seats cannot self-authorize (GRANT-1, DECISION-1).
- **Automated Arbiter Drain Pipeline**: `arbiter_enqueue_and_drain` background
  drain automation in supervisor, child process PID logging, and crash-and-evict
  stale lock recovery (PROVE-4, PROVE-5, PROVE-7, ADR 0014).
- **Partition & Ref Integrity**: fail-closed integration ref verification
  (`arbiter_init_ref [BASE]`) and canonical slug resolution (ARB-SLUG-1),
  active-ticket conflict rejection in `lease_acquire()` (PART-2), and superseded
  ticket handling (PART-1, SYNC-2).
- **Developer Tooling & Sync**: `scripts/repo-state.sh` repository summary (DOG-17),
  `scripts/ci-local.sh` with pinned ShellCheck version verification (DOG-18),
  `stampede quota` provider quota probing (PUB-9), two-way GitHub issue
  synchronization (SYNC-1, SYNC-2), and empirical trust-tax telemetry
  measurements (TRUST-1).
- `bin/stampede` unified entrypoint; lifecycle commands delegate to
  `herdr-loop-swarm.sh` unchanged, other commands dispatch by convention
  to `lib/cli/stampede-<cmd>.sh` (PUB-1).
- Provider registry (`lib/providers.sh`) and `stampede doctor`: per-seat
  OK/MISSING/SKIP provider health plus the 9-point preflight; enabled
  seats decide the exit code (PUB-2).
- `examples/demo-repo`: real test suite and a one-verified-verdict
  walkthrough (PUB-4).
- `VERSION`, this changelog, and `stampede version` (PUB-5).
- Rich status inspection (`stampede status`) with review loop aggregation (PUB-11).
- Provider fallback chains and cross-provider reviewer seating (PUB-6, PUB-8).

### Changed
- Promotes and session grants enforce `_arb_promote_pane_check()`, refusing
  execution from agent-occupied panes (GATE-1, GATE-2, ADR 0009).
- Standing worker briefs explicitly prohibit cross-pane injection via
  `herdr pane run`, `send-text`, or `send-keys` (BRIEF-1).
- `CONTEXT.md` expanded with vocabulary and `_Avoid_` entries for all
  seven post-Phase 1 architectural concepts (CONTEXT-1).
- Ledger boolean normalization across launcher and supervisor (SUPER-1).
- **Headless batch review boundary formalized as an accepted limit**: batch quality is the suite gate plus mechanical safety ceilings only, never a reviewer pass -- review stays an interactive-herd-only feature (ADR 0016, HORIZON-3).

## [0.4.0] — public readiness (dogfood waves 1–5)

### Changed
- Zero-trust README lede; token-claim relabelled as modelled, not
  measured (DOG-4, DOG-5).
- kultivait/pi local engine fully optional and disabled by default;
  proxy and credentials are config data, never launcher hardcode
  (DOG-7, PROXY-GATE).
- 48 tracked markdown files swept to repo-relative links (DOG-9).

### Added
- Apache-2.0 `LICENSE` (DOG-2); `CONTRIBUTING.md` and `SECURITY.md`
  (DOG-6); CI on macOS and Ubuntu running `make check` on every push and
  PR with pinned shellcheck (DOG-3, DOG-14).
- Centralized tomllib-capable interpreter resolution (`lib/pyenv.sh`)
  and timeout(1) resolution with actionable remediation (DOG-1, DOG-15).
- Hermetic `lib/gh_sync.sh` test suite (DOG-8); fresh-clone partition
  deadlock fix (DOG-11); looper promote guardrail (`--confirm` /
  `PROMOTE_CONFIRM=1`) and arbiter anchored to the orchestrator root
  (DOG-12, DOG-13).

## [0.3.0] — concurrent fan-out (Phase 3)

### Added
- Multi-worker seating from `swarm.config.toml` (heterogeneous kinds,
  worktree isolation per implementation seat).
- `lib/partition.sh`: single-line `owns:` grammar, overlap refusal, and
  path leases held until integration (P3-2, ADR 0012).
- Asynchronous supervisor suite gating with durable job records,
  `(ticket, sha)` dedupe, concurrency cap, mid-gate invalidation
  (P3-3, ADR 0013).
- String ticket ids end-to-end in the arbiter queue (ARB-STR).
- Live ANSI telemetry streaming in the Ops pane (`lib/telemetry.py`).

## [0.2.0] — worktree isolation (Phase 2)

### Added
- `lib/worktree.sh` provisioning with porcelain locking, dirty tracked
  checkpoints, salvage-preserving teardown, stale-branch gating
  (P2-1, P2-H, ADR 0006/0010).
- Supervisor gates seats in their own worktrees with pre/post drift
  detection (P3-3 specs, ADR 0008).
- `lib/arbiter.sh`: gated-sha merges onto `swarm/<slug>/integration`
  with compare-and-swap ref updates and human-only promote (P2-4,
  ADR 0009).
- Dynamic TOML seating, slug namespacing, nonce brief delivery, durable
  seat ledger v2 (T-INT wave, ADR 0003/0007).

## [0.1.0] — sequential swarm (Milestone 1)

### Added
- Fail-closed project profiling and test gating; synthetic gates
  (`true`, `none`, empty) rejected (ADR 0001).
- Supervisor verdict harvesting with exact-sha dedupe and fix-and-
  re-verdict on new commits (ADR 0002).
- 9-point preflight matrix and post-seating readiness verification
  (ADR 0005); safe workspace lifecycle resolved by physical pane cwd
  (ADR 0004).
- Aggregate `make test` / `make lint` / `make check` gates; bash 3.2
  platform floor enforced (#TEST-AGG, #BASH32-FLOOR).
