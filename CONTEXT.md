# System Vocabulary and Core Concepts (`CONTEXT.md`)

This document defines the foundational vocabulary, architectural invariants, and operational mechanics of the **Universal Herdr Swarm** (`herd-swarm`). 

All human operators, orchestrators (`looper`), implementation agents (`arch`), and review agents (`pm`, `reviewer`) must adhere to these definitions and strictly heed the associated **_Avoid_** warnings.

---

## Core System Vocabulary

### 1. Fail-Closed
The foundational security and correctness invariant requiring that any missing dependency, unconfigured Git remote, unverified test suite, unauthenticated CLI, or failed verification gate halts execution with a non-zero exit code (`1`) rather than making permissive assumptions or substituting synthetic mocks.
- **Implementation**: [`lib/profile.sh`](lib/profile.sh), [`lib/preflight.sh`](lib/preflight.sh), [ADR 0001](docs/adr/0001-fail-closed-profile-and-test-gating.md).
- **_Avoid_**: _Avoid_ falling back to default foreign repositories (such as `Standard-Pentest/kultivait`), synthetic test bypasses (`TEST_CMD="true"`), or silently caching empty/unrunnable test commands. Never allow autonomous modes to run without positive confirmation of a real test suite.

### 2. Nonce Delivery
The communication protocol where extensive agent instructions and standing briefs (3–10 KB) are compiled from templates into local files (`.herdr-swarm/briefs/<seat>.md`) on disk, and delivered to the agent's Herdr terminal as one ultra-compact (<200 bytes) reference prompt via `herdr agent prompt`.
- **Implementation**: [`lib/briefs.sh`](lib/briefs.sh), [ADR 0003](docs/adr/0003-dynamic-seating-and-nonce-brief-delivery.md).
- **_Avoid_**: _Avoid_ dumping raw markdown brief contents directly into the Herdr terminal or prompt command (e.g. `cat "$brief_file" | herdr agent prompt`), which saturates the PTY input buffer, truncates instructions, corrupts terminal escape sequences, and drops prompt submissions.

### 3. Seat Ledger
The durable, machine-readable JSON record stored at `.herdr-swarm/seats.json` capturing the active workspace ID and the exact mapping of every seated agent to its allocated pane ID and runtime engine kind.
- **Implementation**: `.herdr-swarm/seats.json` (runtime state, per target repo), [`lib/lifecycle.sh`](lib/lifecycle.sh), [ADR 0004](docs/adr/0004-safe-workspace-lifecycle-and-seat-ledger.md).
- **_Avoid_**: _Avoid_ relying on ambient environment variables (`$HERDR_WORKSPACE_ID`), terminal focus, or fuzzy workspace searches during teardown; _Avoid_ closing panes indiscriminately, which kills active human shells, dev servers, and unrecorded operator tabs.

### 4. Slug Namespacing
The deterministic identifier transformation (`seat-<slug>`, e.g. `arch-kultivait`, `looper-stampede`) ensuring that all seated agents are unique in Herdr's server-global agent registry while strictly satisfying the name grammar `^[a-z][a-z0-9_-]*$`.

A project has exactly **one project slug**, taken from `[swarm] name` in `swarm.config.toml`. The same slug names the agents (`arch-1-stampede`), the seat branches (`swarm/stampede/arch-1-stampede`) and the integration line (`swarm/stampede/integration`). Decided in the 2026-11-07 post-mortem after the slug split behind ARB-SLUG-1, closed #66 and #166.
- **Implementation**: `slugify()` in [`lib/common.sh`](lib/common.sh), [`lib/config.sh`](lib/config.sh), [ADR 0003](docs/adr/0003-dynamic-seating-and-nonce-brief-delivery.md).
- **_Avoid_**: _Avoid_ bare seat names (`arch`, `pm`, `looper`) which collide across projects in Herdr; _Avoid_ illegal separator characters such as unicode middle dots (`·`), spaces, dots, colons, or uppercase characters that trigger Herdr agent registration errors; _Avoid_ deriving a second slug from the GitHub repo name or the directory name when `[swarm] name` is set: two slugs for one project is the defect, whichever one wins.

### 5. Suite Gate
The automated execution of the target repository's verified test suite command (`TEST_CMD`), initiated by the supervisor daemon upon detecting an agent completion signal, serving as the mandatory quality boundary for all code changes before a ticket can be retired.
- **Implementation**: [`loop-bot-herd.sh`](loop-bot-herd.sh), [`lib/profile.sh`](lib/profile.sh), [ADR 0001](docs/adr/0001-fail-closed-profile-and-test-gating.md).
- **_Avoid_**: _Avoid_ accepting an agent's conversational claim of completion ("I ran the tests and they pass!") without an independent supervisor suite gate run; _Avoid_ synthetic, unrunnable, or no-op test commands (`true`, `none`, empty string).

### 6. Wayfinder Map
The living, human- and agent-readable markdown artifact (`maps/universal-herdr-swarm.md` and associated `maps/tickets/*.md`) that serves as the single architectural compass, recording project destinations, immutable invariants, accepted decisions, and discrete task tickets with mandatory 3-line preambles.
- **Implementation**: [`maps/universal-herdr-swarm.md`](maps/universal-herdr-swarm.md), [`maps/tickets/`](maps/tickets).
- **_Avoid_**: _Avoid_ undocumented architectural drift, tribal knowledge, untracked changes, or executing tasks that lack explicit Intended Outcome, Done-Criteria, and Verification Step definitions.

### 7. Supervisor Gate
The autonomous supervisor daemon (`loop-bot-herd.sh`) that harvests worker verdict emissions (`ARCH DONE #<ticket> <sha>`), applies exact-match `(ticket, sha)` deduplication via `jq`, triggers the Suite Gate, records structured JSONL verdicts, and alerts the orchestrator.
- **Implementation**: [`loop-bot-herd.sh`](loop-bot-herd.sh), [ADR 0002](docs/adr/0002-exact-sha-supervisor-deduplication.md).
- **_Avoid_**: _Avoid_ naive substring grepping over verdict logs (which mistakenly treats `#23` as `#230`); _Avoid_ permanent ticket lockout on `RED` (failed) verdicts, which prevents agents from submitting new commit SHAs under the fix-and-reverdict protocol.

### 8. Arbiter Integration & CAS Merge
The off-branch integration pipeline serializes and pre-gates passing commits from isolated worker branches onto a dedicated staging ref (`refs/heads/swarm/<slug>/integration`) via Compare-and-Swap (CAS) fast-forward updates before promotion to the base branch (`main`). Green commits enqueue to `.herdr-swarm/integration.jsonl` and wait for a human to run `stampede arbiter <repo> drain`. That command tests the combined tree in a detached worktree and records integration evidence. Promotion to `main` requires a separate human `promote --confirm` command or an active session grant.
- **Implementation**: [`lib/arbiter.sh`](lib/arbiter.sh) (`arbiter_enqueue`, `arbiter_drain`, `arbiter_promote`), [`loop-bot-herd.sh`](loop-bot-herd.sh) (GREEN enqueue), [ADR 0009](docs/adr/0009-arbiter-branch-integration-and-cas-merge.md). [ADR 0014](docs/adr/0014-arbiter-drain-automation.md) records the previous automatic policy.
- **_Avoid_**: _Avoid_ merging worker branches directly into `main`; _Avoid_ startup-triggered arbiter drains; _Avoid_ autonomous promote without human confirmation or a valid session grant; _Avoid_ `git push` of the base branch or release tags under that grant; _Avoid_ fuzzy or automatic merge conflict resolution during drain (conflicts must fail closed and return to the worker).

### 9. Worktree Isolation
The bounded setup gives the project manager, GitHub, docs, architect, and helper seats an isolated worktree under `.herdr-swarm/worktrees/<name>-<slug>`, where `<name>` is the seat's configured name and `<name>-<slug>` is the namespaced agent from §4. The bounded looper is a non-isolated root agent seat (not an isolated worktree, not an agentless worklog pane); worklog/troubleshooting/handoff panes remain agentless. Bounded AGY decisions run from durable state while that agent seat is up. Legacy unbounded configurations may still use a root coordinator looper — that is not the first-run path. Worker branches (`swarm/<slug>/<name>-<slug>`) share the underlying Git object database. Worktrees are tracked in `.herdr-swarm/seats.json` (v2 schema) with porcelain locking (`git worktree lock`), pre/post-run drift validation, tracked checkpoint branches on dirty teardown, and non-destructive untracked file salvage (`.herdr-swarm/salvage/<name>-<slug>-<timestamp>/`). Legacy configurations can retain their original root coordinator seats.
- **Implementation**: [`lib/worktree.sh`](lib/worktree.sh) (`worktree_provision`, `worktree_prune`, `worktree_reconcile`), [`lib/lifecycle.sh`](lib/lifecycle.sh), [`loop-bot-herd.sh`](loop-bot-herd.sh) (`resolve_seat_gate`), [ADR 0006](docs/adr/0006-git-worktree-worker-isolation.md), [ADR 0007](docs/adr/0007-split-pane-cwd-order-and-ledger-v2.md), [ADR 0008](docs/adr/0008-supervisor-worktree-suite-gating-and-drift.md), [ADR 0010](docs/adr/0010-worktree-teardown-lifecycle-and-salvage.md).
- **_Avoid_**: _Avoid_ running multiple concurrent implementation agents in a shared repository checkout; _Avoid_ falling back to the root checkout when an isolated worktree is missing or mismatched (which causes false-green suite gates); _Avoid_ deleting unmerged worker branches or dirty worktrees during teardown without salvage checkpoints; _Avoid_ auto-enqueuing commits from root-checkout workers (only isolated worktree seats auto-enqueue).

### 10. Partition & Lease
The static task partitioning and dynamic concurrency-control protocol that guarantees disjoint file access among concurrent workers. Tickets declare target paths using single-line `owns:` YAML frontmatter in `maps/tickets/*.md`. Prior to dispatch, `partition_check` evaluates candidate ownership against active ticket assignments, returning clear (`0`), exclusive-clear (`2`, runs alone for unowned tickets), or blocked (`1`). Upon dispatch, `lease_acquire` records the active reservation in `.herdr-swarm/leases.json`. Crucially, leases are tied to *integration evidence*, not verdict emission: `lease_release_integrated` holds leases until the commit reaches `integrated` or `promoted` status in `integration.jsonl`, preventing downstream workers from mutating files that are still queued for arbiter merging.
- **Implementation**: [`lib/partition.sh`](lib/partition.sh) (`owns_normalize`, `partition_check`, `lease_acquire`, `lease_release`), [`loop-bot-herd.sh`](loop-bot-herd.sh) (`lease_release_integrated`), [ADR 0012](docs/adr/0012-task-partitioning-and-disjoint-dispatches.md).
- **_Avoid_**: _Avoid_ releasing path leases upon green test verdict (`ARCH DONE`) before changes have integrated to the integration branch; _Avoid_ dispatching tickets with overlapping `owns:` boundaries to concurrent workers; _Avoid_ omitting `owns:` frontmatter on scoped tickets (which forces exclusive single-ticket execution).

### 11. Autonomous Reviewer Loop
The dual-phase adversarial audit protocol that gates verified commits before they can enqueue to the Arbiter. When enabled in `swarm.config.toml` (`[reviewer] loop = true`), passing the Suite Gate does not immediately enqueue; it dispatches the commit SHA to `reviewer` under a durable state machine (`.herdr-swarm/reviews.json`). The reviewer audits the git diff against standing security, robustness, and architectural standards, emitting either `REVIEW VERDICT #<ticket> <sha> PASS` (triggering arbiter enqueue) or `BLOCK` accompanied by a structured markdown report in `.herdr-swarm/reviews/<ticket>-<sha>.md`. Critique turns return to the worker's worktree for refinement up to a strict budget ceiling (`max_rounds = 2`). If critique rounds are exhausted without approval, the loop halts with an `ALERT_BLOCKED` directive, blocking arbiter enqueue until human intervention.
- **Implementation**: [`lib/lifecycle.sh`](lib/lifecycle.sh) (`review_loop_on_gate_green`, `review_loop_on_review_verdict`, `review_loop_status`), [`loop-bot-herd.sh`](loop-bot-herd.sh) (`_review_directives`, `worker_feedback`), [`tests/test_review_loop.sh`](tests/test_review_loop.sh). *(Note: Shipped in REV-1–5 and proven in PROVE-3; no standalone ADR exists yet).*
- **_Avoid_**: _Avoid_ bypassing adversarial review when `reviewer.loop = true` is configured; _Avoid_ unbounded critique cycles between worker and reviewer by strictly capping turns at `max_rounds`; _Avoid_ inlining multi-kilobyte critique text directly into terminal input (always pass pointer references to `.herdr-swarm/reviews/<ticket>-<sha>.md`).

### 12. Headless Batch Drain
The unattended batch execution mode (`bin/stampede headless [--max-tickets N] [--timeout M]`) that drains backlog and queued tickets without opening Herdr panes, creating multiplexer sessions, or requiring a graphical display. Implemented via direct background subprocess management (`lib/headless.sh`), it invokes vendor CLIs (`claude -p`, `opencode run`, `agy -p`) directly inside provisioned worktrees with output redirected to `.herdr-swarm/logs/headless-<seat>.log` (the worker name is the roster seat with a `headless-` prefix). Sourcing supervisor gate mechanics under `HEADLESS_MODE=1` with the reviewer loop disabled (`CONFIG_REVIEW_LOOP=0`), it enforces three unattended safety closures: (1) a re-verdict ceiling (`[headless] max_verdict_attempts`, default 2) moving stuck tickets to `DEAD_LETTER` and releasing leases, (2) hard process timeouts (default 600 seconds, `[headless] worker_timeout_s`, bounded by `resolve_timeout`) with stale pidfile eviction (`headless_reap`), and (3) structured `.herdr-swarm/dead-letter.jsonl` failure logging. The batch exits `0` when this run wrote no dead-letter record and every dispatched ticket concluded green, including when nothing was dispatched; `1` on a usage or configuration error, a dead-letter record from this run, or a dispatched ticket whose latest record is not green; and `3` when the batch wall clock stops the run before another dispatch and every ticket already dispatched concluded green. Headless mode is strictly **additive**: interactive pane mode (`stampede up`) remains permanently preserved.
- **Implementation**: [`lib/headless.sh`](lib/headless.sh) (`headless_spawn`, `headless_status`, `headless_kill`, `headless_reap`), [`lib/cli/stampede-headless.sh`](lib/cli/stampede-headless.sh), [`loop-bot-herd.sh`](loop-bot-herd.sh) (`_headless_seat_output`, `worker_feedback`, `_headless_deadletter`), [ADR 0015](docs/adr/0015-headless-batch-drain-mode.md).
- **_Avoid_**: _Avoid_ treating headless mode as a replacement for interactive multi-agent collaboration; _Avoid_ running headless workers on the root checkout; _Avoid_ unconstrained batch execution without `--max-tickets` or `--timeout` boundaries; _Avoid_ swallowing unattended failures (CI pipelines must observe non-zero exit codes on dead letters).

### 13. Session-Scoped Promote Grant
The time-bounded, human-authorized delegation mechanism (`bash lib/arbiter.sh grant-session [--ttl SECONDS]`) that permits autonomous promote for the duration of an active session without requiring `--confirm` or human intervention on every individual promote call. `promote --pr` is the path that pushes, and it pushes the integration branch; the grant does not run `git push` of the base branch or tags. Creation and revocation of the grant file (`.herdr-swarm/promote-grant.json`) enforce the same non-agent pane check (`_arb_promote_pane_check()`) as `arbiter_promote` itself: an agent seat can never grant itself authorization. Every session starts ungranted; grants expire automatically after their TTL (default: 4 hours) or upon explicit revocation (`arbiter_revoke_session`), immediately restoring the requirement for sovereign human promote execution.
- **Implementation**: [`lib/arbiter.sh`](lib/arbiter.sh) (`arbiter_grant_session`, `arbiter_revoke_session`), [`maps/tickets/grant-1-session-promote-authorization.md`](maps/tickets/grant-1-session-promote-authorization.md), [`briefs/looper.in.md`](briefs/looper.in.md). *(Note: Shipped in GRANT-1; no standalone ADR exists yet).*
- **_Avoid_**: _Avoid_ permanent or standing configuration toggles for promote authorization; _Avoid_ agents attempting to generate or modify `.herdr-swarm/promote-grant.json` directly or via cross-pane injection; _Avoid_ assuming a grant is active without verifying that `_arb_grant_valid` evaluates to true and is unexpired.

### 14. Fail-Closed Ref Resolution
The architectural invariant requiring that any Git reference resolution operation for critical integration or base branches must verify that the ref already exists, and must immediately refuse execution if it is absent, rather than silently falling back to a default branch or synthesizing a new ref from a fallback base commit. Discovered during the `ARB-SLUG-1` incident—where a slug naming divergence caused `arbiter_drain` to silently create a phantom integration branch `swarm/hinchk-stampede/integration` rooted at `main`, forking history—this invariant establishes that integration branches (`swarm/<slug>/integration`) must be initialized explicitly and once via `arbiter_init_ref [base]`. If the integration ref is missing, `arbiter_drain` refuses and names `init-ref` as the remedy. `arbiter_promote`, once its human gate is satisfied, refuses because the integration branch is absent. `arbiter_enqueue` does not read the ref and still appends a queued record.
- **Implementation**: [`lib/arbiter.sh`](lib/arbiter.sh) (`arbiter_init_ref`, `arbiter_drain`, `arbiter_promote`), [`loop-bot-herd.sh`](loop-bot-herd.sh) (`PROJECT_SLUG="${SWARM_CONFIG_NAME:-$PROJECT_SLUG}"`), [`maps/tickets/arb-slug-1-fail-closed-integration-ref.md`](maps/tickets/arb-slug-1-fail-closed-integration-ref.md). *(Note: Shipped in ARB-SLUG-1; no standalone ADR exists yet).*
- **_Avoid_**: _Avoid_ permissive "create-if-missing" ref updates on integration or base branches; _Avoid_ implicit branch creation rooted at `HEAD` or `main` during background automated passes; _Avoid_ deriving canonical ref slugs from volatile or seat-namespaced environment variables instead of the authoritative project configuration (`[swarm] name`).

---
### 15. Grilling
An interview in which an agent puts design decisions to the human, one round of numbered questions at a time, and records the human's answers. Only the human answers a grilling. An agent that sees a grilling question in another pane escalates it to the human, even when told to "answer any panel asking for input" or to "go with recommendations": blanket answering covers routine prompts (permissions, y/n continues), never design decisions.
- **Origin**: the 2026-11-07 post-mortem. `looper` answered the PM's EHS-10 Q1–Q7 grilling under a blanket instruction, and the result was recorded as the human's decision.
- **_Avoid_**: _Avoid_ treating an agent's answer to a grilling question as an accepted decision; _Avoid_ reading a blanket "answer the panels" instruction as authority over design.

### 16. Ticket Eligibility
The single answer to "may this ticket be dispatched now, to this role or seat, under this dispatch mode — and if not, why". A ticket is identified by its frontmatter `id:` (never its filename) and read from its frontmatter only. Eligibility combines the ticket's **status category**, its open `blocked_by:` tickets (`depends_on:` is read into the same list), its `assignee:`, and the mode's intake set; partition overlap and leases are checked separately against the tickets that hold a claim. `lib/tickets.py eligible` (what headless asks) keeps a blocker id open when that ticket is missing or not terminal, and when it is terminal (other than `superseded`) and the integration ledger's last row for it exists and is neither `integrated` nor `promoted`. The supervisor's dispatch guard calls the shell shim `ticket_blockers_open`, which prints ids whose category is not terminal.
- **Status category**: every ticket status belongs to exactly one category. **Intake** (`backlog`, `queued`, `ready`) may be dispatched; **claimed** (`in_progress`, `review`, …) is work in flight and holds its `owns:` paths; **parked** (`blocked`, `paused`) waits; **terminal** (`resolved`, `closed`, `done`, `superseded`, `integrated`, `promoted`) is finished, and holds its `owns:` paths only while its work is queued for the arbiter but not yet integrated. A missing or unrecognised status is ineligible and still holds its `owns:` paths (Fail-Closed).
- **Intake set**: the intake statuses a dispatch mode accepts. Headless Batch Drain takes `backlog` and `queued`.
- **Assignee**: `human` is never dispatchable; a role is dispatchable only to a seat with that role; a seat is dispatchable only to that seat. Choosing *which* eligible seat gets the ticket is the dispatcher's job, not part of eligibility. `arch` is the canonical ticket spelling of the architect role (likewise `agy-docs` for docs and `agy-gh` for gh); an assignee that names neither a role nor a seat is ineligible.
- **_Avoid_**: _Avoid_ treating an intake status (e.g. `queued`) as a claim on paths; _Avoid_ reading ticket fields from the ticket body; _Avoid_ deriving a ticket's id from its filename; _Avoid_ a dispatch path that applies its own eligibility rule.

### 17. Layout Mirror
The one command that copies a `herdr` workspace's layout into Herdr.app as idle shells (`stampede mirror <herdr-workspace-id> [--dry-run]`, ADR 0021). It reads the workspace with four read-only `herdr` calls, rebuilds each tab's split tree, and creates a space, the same tabs in the same order and the same panes in the same places: one login shell per pane, in that pane's folder. Every created terminal carries the labels `stampede.mirror.ws` and `stampede.mirror.pane`, written at once. They are the record, the "already mirrored" check and the verification. Nothing runs, moves, is typed or is closed, and no file is written.
- **Implementation**: [`lib/cli/stampede-mirror.sh`](lib/cli/stampede-mirror.sh), [`lib/mirror.sh`](lib/mirror.sh), [`lib/mirror_plan.py`](lib/mirror_plan.py), [ADR 0021](docs/adr/0021-layout-mirror-create-label-replay.md).
- **_Avoid_**: _Avoid_ moving or re-launching a process between `herdr` and Herdr.app — a terminal cannot cross, so create a new one; _Avoid_ closing a space, tab or terminal from the mirror (print the close command and leave it to the operator); _Avoid_ a receipt file or a write to `seats.json` for a mirror (the labels are the record); _Avoid_ typing a folder into a fresh shell (the folder travels in the program's own start-up arguments).

## Architectural Interaction Matrix

```
                      ┌────────────────────────┐
                      │  swarm.config.toml     │
                      │  (Registry of Seats)   │
                      └───────────┬────────────┘
                                  │
                                  ▼
┌──────────────────┐    ┌────────────────────┐    ┌──────────────────────┐
│  Preflight Gate  ├───>│  Dynamic Seating   ├───>│ Nonce Brief Delivery │
│(Preflight Matrix)│    │ (Slug Namespacing) │    │  (<200b Pointer)     │
└──────────────────┘    └─────────┬──────────┘    └──────────────────────┘
                                  │
                                  ▼
                        ┌───────────────────┐
                        │    Seat Ledger    │
                        │   (seats.json)    │
                        └─────────┬─────────┘
                                  │
                                  ▼
                        ┌───────────────────┐
                        │ Seat Verification │
                        │  (Readiness Gate) │
                        └─────────┬─────────┘
                                  │
                                  ▼
┌──────────────────┐    ┌───────────────────┐    ┌──────────────────────┐
│  Wayfinder Map   │<───│  Worker Execution │───>│   Supervisor Gate    │
│ (Local Tickets)  │    │ (Worktree Seats)  │    │ (Exact-SHA Dedupe)   │
└──────────────────┘    └───────────────────┘    └──────────┬───────────┘
                                                            │
                                                            ▼
                                                 ┌──────────────────────┐
                                                 │      Suite Gate      │
                                                 │ (Fail-Closed Test)   │
                                                 └──────────┬───────────┘
                                                            │ (green)
                                                            ▼
                                                 ┌──────────────────────┐
                                                 │ Reviewer Loop Gate   │
                                                 │ (PASS / BLOCK Rounds)│
                                                 └──────────┬───────────┘
                                                            │ (PASS)
                                                            ▼
                                                 ┌──────────────────────┐
                                                 │ Arbiter CAS Pipeline │
                                                 │ (swarm/.../integ)    │
                                                 └──────────┬───────────┘
                                                            │
                                                            ▼
                                                 ┌──────────────────────┐
                                                 │ Sovereign Human Gate │
                                                 │ (promote --confirm / │
                                                 │  session grant)      │
                                                 └──────────────────────┘
```

---

## Key Invariants & Safety Protocols

1. **Role Separation**: `looper` orchestrates and verifies; implementation code is authored exclusively by `arch`.
2. **Git Remote Safety**: Pushing the base branch and release tags requires explicit human driver approval. A session grant authorizes `arbiter_promote` without `--confirm`; `promote --pr` pushes the integration branch and opens a pull request.
3. **Workspace Discipline**: Pane routing must always address explicit workspace-prefixed IDs (`wX:pY`) obtained from tab anchors; scripts must **never** use `--current`.
4. **Prompt Maturity**: All task assignments and kickoff directives must explicitly state **Intended Outcome**, **Explicit Done-Criteria**, and **Verification Step**.
5. **Sovereign Human Promotion**: Advancing the base branch (`main`) is reserved exclusively for the human driver via `promote --confirm` or an explicit `grant-session` authorization. Agents must never pass `--confirm` or self-authorize.
6. **Partition Disjointness & Lease Integrity**: Concurrent workers must operate on disjoint path sets defined by `owns:`; path leases remain held until changes are integrated into `swarm/<slug>/integration`.
7. **Zero Cross-Pane Evasion**: Agents must never use cross-pane or inter-process injection (`herdr pane run`, `send-text`, `send-keys`) to route around gates or execute forbidden actions in other panes.

## Superseded vocabulary

The evolving-harness-swarm terms (Improvement gate, Supervision grant, Traffic-control agent and the rest) were removed from this glossary on 2026-11-07: the design they describe was superseded by the [swarm post-mortem](docs/audits/2026-11-07-swarm-postmortem.md). They are kept, as a record only, in [`maps/evolving-harness-swarm/vocabulary.md`](maps/evolving-harness-swarm/vocabulary.md).
