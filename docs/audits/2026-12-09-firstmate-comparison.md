# firstmate vs Stampede — 2026-12-09

**Date:** 2026-12-09 · **Author:** ZCode research-dispatch session · **Scope:** external comparison of
[kunchenguid/firstmate](https://github.com/kunchenguid/firstmate) ("Talk to one agent. Ship with a crew.")
against stampede at HEAD `cdd2d2b` (`v0.7.0-41-gcdd2d2b`, VERSION 0.7.0) · **Status:** report only; changes
nothing (research dispatch).

**Method:** primary sources only. firstmate read from a fresh shallow clone at `/tmp/firstmate-research.3iTPO0/firstmate`
(ephemeral; left in place), pinned at `b9f97fa549a25a293ad1339a3ca7db7fad57734b` (commit date 2026-12-08 23:40:07
-0800, "perf(bin): fast-path the cd and subagent PreToolUse guards (#6607)"). Nothing in the clone was executed;
every firstmate claim below cites `path:line` against that SHA. The stampede side was read in the working tree at
`cdd2d2b` (`git rev-parse HEAD` confirmed during the session; commit date 2026-12-08 23:53:10 -0800) — `CLAUDE.md`,
`README.md`, `CONTEXT.md`, `STATE.md`, `SECURITY.md`, the two top-level scripts, and spot-reads of `lib/`; per the
dispatch, load-bearing behaviours were re-verified against the tree rather than taken from `docs/lib-guide.md`, and
no stampede code or suite was run. Star, fork, contributor, and CI numbers are GitHub API snapshots taken 2026-12-09
(roughly 08:00 UTC). Every quote is verbatim from the cited file.

---

## The two one-liners

| | **Stampede** | **firstmate** |
|---|---|---|
| What it is | A Bash + Python swarm harness on the Herdr multiplexer: a supervisor daemon that re-executes the project's test suite on exact worker commits, an arbiter that tests the *combined* tree before a human promotes it to `main`. | An "agent distro — a portable directory of instructions, skills, tooling, policies, and state conventions that turns a general-purpose agent into a specialized one" (`README.md:37-38`). You chat with one LLM, the **first mate**; it spawns autonomous **crewmates**, each in its own terminal tab and clean git worktree, and hands you PRs, approved local merges, or investigation reports. |
| Maturity (2026-12-09) | v0.7.0 (3 published releases), 39 shell suites + 1 Python suite, CI green at `cdd2d2b`, Apache-2.0, ★10, 1 fork, 2 contributors, 787 commits on `main` | No releases at all (API `latestRelease` 404), 356 test files, 3 workflow files, MIT, ★9,426, 2,876 forks, 30 contributors, ~1,307 commits on `main`, 2,963 open issues |
| Who is the orchestrator | `loop-bot-herd.sh` — a pure-bash supervisor daemon (30 s poll) plus a bounded one-decision-per-turn `looper` seat; the LLM is a managed resource | The first mate itself — a normal harness session (Claude Code, Grok, Pi, Codex, …) loaded with `AGENTS.md`, kept on duty by hooks, woken by a zero-token bash watcher (`bin/fm-watch.sh`); the LLM is the supervisor and the scripts are its guardrails |

firstmate vocabulary used throughout, defined once here: the **captain** is the human user. The **first mate** is the
single LLM session you talk to. A **crewmate** is a spawned worker agent for one task. A **secondmate** is a persistent
second first mate with its own isolated firstmate home (own `FM_HOME`, state, backlog, session lock), local or on an
SSH-reachable host — it can itself spawn crewmates, so the org chart is recursive. A **treehouse** is a clean pooled git
worktree (from the separate [kunchenguid/treehouse](https://github.com/kunchenguid/treehouse) tool) that each task runs
in. A **ship task** delivers authorized changes; a **scout task** leaves an investigation report at `data/<id>/report.md`
and never pushes. **Project modes** are per-project delivery postures — `no-mistakes`, `direct-PR`, `local-only` — with
an optional `+yolo` merge-autonomy flag, `branch=<prefix>`, `forge=gerrit`, and `pr=manual` annotations.
**no-mistakes** is the author's separate validation product ([kunchenguid/no-mistakes](https://github.com/kunchenguid/no-mistakes),
pinned at v1.80.1 in firstmate's compliance workflow): a local git proxy that runs an AI review/test/lint pipeline in an
isolated worktree and forwards the push only when every check passes. **Relay** is an opt-in bridge that answers public
mentions of the `@myfirstmate` bot on X and Discord. Stampede terms follow `CONTEXT.md` (Suite Gate, Arbiter, seat,
looper, `owns:` partition, lease, verdict, promote).

## Bottom line

- **Different kinds of thing.** firstmate is a directory of instructions and scripts that turns whichever coding agent
  you launch inside it into the supervisor. stampede is a harness: its supervisor is a bash daemon and its agents are
  seats it manages.
- **Same problem, opposite verifier.** stampede re-runs the suite itself on the worker's exact commit and again on the
  combined tree. firstmate runs no tests itself: validation belongs to no-mistakes or the forge's CI, and its own code
  checks the forge's answer before it merges a PR (§4).
- **Concurrency.** stampede refuses overlapping work mechanically (`owns:` partitions and leases). firstmate has no
  equivalent; it dispatches and lets rebase or merge surface collisions. It offers only a capacity cap (§3).
- **Herdr.** firstmate does not use Herdr's agent registry. It opens a tab per task and types the harness command into
  the pane. stampede registers agents with Herdr and prompts them by file path (§2).
- **Supervision cost.** firstmate keeps an LLM session on duty and wakes it only for actionable events. stampede's
  polling supervisor spends no tokens, and prompts the looper once per decision (§6).
- **Maturity.** firstmate has ★9.4k, 356 test files and no releases. stampede has ★10, 39 shell suites plus one Python
  suite, 3 releases, and CI green at the pin (§12).

---

## 1. Layer and orchestrator: where the guarantees live

Sources: firstmate `README.md`, `VISION.md`, `AGENTS.md`, `docs/architecture.md`, `bin/fm-watch.sh`, `CONTRIBUTING.md`;
stampede `CLAUDE.md`, `loop-bot-herd.sh`, `lib/arbiter.sh`, `CONTEXT.md` (all at the pinned SHAs above).

firstmate is emphatically not an app. "There is no app to install: the cloned repo is the distro - `AGENTS.md`,
bundled firstmate skills, and helper scripts that any terminal coding agent can follow" (`README.md:39`). You `git
clone` it, launch your own harness inside the checkout, and `AGENTS.md` — 437 lines, 7,474 words, self-described as
"your entire job description" (`AGENTS.md:9`) — turns that session into the first mate. The README's own negations:
"not a model, not a harness, not a skill, not an MCP server, and not a CLI" (`README.md:36`).

The load-bearing split is stated in `VISION.md:33-39`: "Logic that can be exact lives in deterministic scripts; work
that requires understanding lives in an agent; the two never mix." In practice that means:

- **Judgment lives in prompts.** Intake (is this a ship or a scout? which project? which delivery mode?), dispatch
  (which harness, which model, which effort), supervision triage of ambiguous wakes, escalation wording, and every
  hard-rule boundary are instructions the first mate is asked to follow (`AGENTS.md` §4, §7, §8, §9). The always-loaded
  contract carries "a stated ceiling of 9,000 words" (`VISION.md:39`) — the current file is under it at 7,474.
- **Mechanics live in bash.** 268 scripts in `bin/` plus ten backend adapters in `bin/backends/` (and four helper files) own everything exact: spawning, worktree leasing, wake
  classification, merges, teardown, locks, recovery. Scripts "stop safely and report when the world surprises them"
  (`VISION.md:36`), and `AGENTS.md` is written to point at the owning script rather than restate its mechanics
  ("referenced scripts own exact commands, flags, and data mechanics", `AGENTS.md:167`).

So the orchestrator is an LLM session whose authority is bounded by a thick ring of scripts it is *told* to call — and
increasingly by hooks that structurally force it (see §6). stampede inverts this: the orchestrator is
`loop-bot-herd.sh`, a bash daemon with no model in it; the `looper` seat is prompted for bounded dispatch decisions
(`README.md:28`), and stampede's own epistemic line — never accept an agent's own claim (`CONTEXT.md` §5) — is enforced
by code at every gate. firstmate's comparable line, "Workers are supervised, not trusted" (`VISION.md:52`), is enforced
by delegation to no-mistakes/CI rather than by firstmate's own code (see §4).

Scale difference worth naming: the firstmate checkout is about 41 MB on disk at the pin (`tests/` 16 MB, `.git` 10 MB
of shallow history, `bin/` 7.8 MB); the API sizes the repo at 62,387 KB and attributes about 23.2 MB to shell.
`fm-spawn.sh` alone is 8,502 lines and `bin/backends/herdr.sh` is 4,262. stampede's whole production surface is two
top-level scripts plus `lib/` (`loop-bot-herd.sh` 1,562 lines, `herdr-loop-swarm.sh` 816).

## 2. Session backend: how each drives terminals, and the Herdr contrast

Sources: firstmate `bin/backends/herdr.sh`, `bin/fm-spawn.sh` (:5660-5680, :5742, :6272-6274, :3030-3112),
`bin/fm-backend.sh`, `docs/architecture.md` (:304-339); stampede `CLAUDE.md` (:90-100), `lib/providers.sh` (:285-291),
`lib/briefs.sh` (:156-170), `lib/layout_engine.sh` (:13).

firstmate abstracts ten-plus session backends behind one interface: `bin/fm-backend.sh` "centralizes backend
selection … and operation dispatch" (`docs/architecture.md:308`), with adapters in `bin/backends/` — tmux (the verified
reference), herdr ("P2", with its own required CI lane), and experimental zellij, Orca, cmux, Paseo, Rex, T3 Code,
tern, hc (`docs/architecture.md:308-309`). The backend owns "task endpoint creation, bounded capture, text/key sends,
… agent liveness probes where verified, and endpoint teardown" (`docs/architecture.md:307`). tmux is the default; a
missing `backend=` field is read as tmux (`docs/architecture.md:313`).

The Herdr adapter is the direct comparison, and it solves the same Herdr constraint stampede documents — but from the
other side. Where stampede seats a *registered agent* (`herdr agent start "$name" --kind "$kind" --pane "$pane"`,
`lib/providers.sh:285`; no `--cwd` exists, so the pane's cwd is fixed earlier at `herdr pane split --cwd`,
`lib/layout_engine.sh:13`), firstmate never uses Herdr's agent registry at all. Its container shape is "ONE herdr
workspace PER FIRSTMATE HOME …, ONE herdr TAB per task inside its home's workspace" (`bin/backends/herdr.sh:16-19`),
created with `workspace create --cwd` / `tab create --cwd` pointing at the treehouse worktree. The crewmate is then
launched by *typing shell lines into the pane*: `cd -- <worktree>` (`bin/fm-spawn.sh:5742`), environment exports
(`bin/fm-spawn.sh:8098-8102`), and finally the harness CLI itself, e.g. `codex … "$(fm-operational-input encode
launch-brief < brief)"` (`bin/fm-spawn.sh:3030`), `grok --always-approve …` (:3112), `agy … --dangerously-skip-permissions`
(:3086). The brief travels as an encoded argv prompt, not a file path.

Typing into a live pane is the hard part, and firstmate has built serious machinery for it. For a Claude pane on
Herdr, the adapter "types only into an empty composer and withholds Enter until that composer shows the typed payload,
and then uses native agent-state submit confirmation on idle baselines" (`docs/architecture.md:247`). A shared
classifier (`bin/fm-composer-lib.sh`) owns "every shape and the `empty`/`pending`/`pending-unproven`/`unknown` verdict"
while each backend "contribute[s] only … declarative styled, cursor, identity, and row capabilities"
(`docs/architecture.md:249`). Task identity after a restart uses label matching — `fm-<id>` tab labels — "never trusts
a stored pane id blindly" (`bin/backends/herdr.sh:53-56`); endpoints are addressed as `<session>:<pane-id>` (e.g.
`default:w1:p2`, `bin/backends/herdr.sh:44-46`). The adapter even versions Herdr's focus-preservation fixes
(upstream PRs #1877/#1912, floor 0.8.0 for its presentation projection, `bin/backends/herdr.sh:31-37`).

stampede's seat model gets isolation differently: worktree → pane split with cwd → `agent start` → seat ledger
(`CLAUDE.md:90-104`), workspace-prefixed IDs (`wM:p5`), and briefs delivered as a <200-byte file-path nonce because
piping brief text into `herdr agent prompt` saturates the PTY (`lib/briefs.sh:156-170`, `CONTEXT.md` §2). The two
projects discovered the same PTY physics and chose opposite answers: firstmate types a one-line launch command whose
payload is an encoded prompt reference; stampede registers the agent with Herdr and prompts it with a file-path
pointer. Notably, firstmate's Herdr busy semantics are used only as *positive* evidence: "a native `busy` is accepted
when the task has no record of its own, while a native `idle` is not, because `agent.get` … reads idle while a worker
blocks on its own long-running foreground tool call" (`docs/architecture.md:315`).

## 3. Concurrency and isolation

Sources: firstmate `docs/architecture.md` (:341-359, :479-484), `bin/fm-spawn.sh` (:5120), `AGENTS.md` (:204-206),
`docs/configuration.md` (:2240-2261), `bin/fm-lease-lib.sh`; stampede `CONTEXT.md` §9-10, `lib/partition.sh`,
ADR 0012.

Both sides isolate every worker in its own worktree and never let workers share a checkout. firstmate's worktrees come
from treehouse, which "pools clean worktrees for session-provider-only backends" (`docs/architecture.md:343`); the spawn
takes a durable lease — `treehouse get --lease --lease-holder "$ID"` (`bin/fm-spawn.sh:5120`) — so the slot survives
process death and is recycled only by teardown, which is "fail-closed for ship worktrees: dirty worktrees refuse, and
committed work must be landed before the worktree is returned" (`docs/architecture.md:479-480`). Ship branches are
`fm/<id>` by default, overridable per project (`branch=<prefix>`). For firstmate's own repo, ship briefs make the
worker verify `pwd -P` and `git rev-parse --show-toplevel` before branching, and "stop with a blocked status if it
landed in the primary checkout" (`docs/architecture.md:356`).

The divergence is what stops two workers editing the same files. stampede has a mechanical answer: single-line `owns:`
frontmatter per ticket, `partition_check` refusing co-dispatch of overlapping tickets, and leases in
`.herdr-swarm/leases.json` held until the ticket *integrates* — not until its verdict is green — so the next worker
cannot branch from a base missing queued work (`CONTEXT.md` §10, ADR 0012). firstmate has no mechanical equivalent.
Its contract says: "Treat file or subsystem overlap as a risk signal rather than an automatic reason to wait, and
dispatch isolated work immediately with no concurrency cap when each change can be independently implemented and
validated and the selected delivery path can reconcile ordinary rebases or conflicts. … Serialize only for a true
semantic dependency … same-file editing alone is insufficient" (`AGENTS.md:204-206`). What exists mechanically are
*capacity* bounds, not *ownership* bounds: an optional per-project `config/project-capacity` ("a spawn beyond it exits
75 without launching, and its item stays queued", `AGENTS.md:205`; schema at `docs/configuration.md:2240-2261`) and an
optional host-wide `config/lane-capacity` reported by `bin/fm-capacity.sh`. Collision costs are surfaced later, at
rebase/merge time, by the delivery path. The name "lease" also exists in firstmate (`bin/fm-lease-lib.sh`) but names
something else entirely: a per-task *actor* lease — "a small per-task file saying which actor is changing that task
right now" (`bin/fm-lease-lib.sh:12-14`) — that serializes the captain-facing main session against a supervision
branch, not file ownership between workers.

## 4. Verification and trust

Sources: firstmate `CONTRIBUTING.md` (:6-15), `.github/workflows/no-mistakes-required.yml`, `.no-mistakes.yaml`,
`docs/architecture.md` (:229-249, :361-367, :448-484), `bin/fm-pr-merge.sh` (via those docs); stampede `CONTEXT.md`
§5-8, `loop-bot-herd.sh` (:247-248, :987-1114), `lib/arbiter.sh` (:146), `SECURITY.md` (:89-94).

This is the sharpest divergence in the whole comparison. stampede's chain: the worker emits one anchored line
`ARCH DONE #<ticket> <sha>`; the supervisor harvests it with strict whole-line anchoring and `(ticket, sha)` dedup
(`loop-bot-herd.sh:247-248`, `:987`), verifies the sha exists, re-runs `TEST_CMD` itself in the worker's isolated
worktree, and records a JSONL verdict; a green verdict may then pass the reviewer loop; the arbiter merges the *gated
sha* onto the integration ref and "runs the suite on the *combined* result", advancing the ref by compare-and-swap
only if that gate passes (`CLAUDE.md:106-118`, CAS at `lib/arbiter.sh:146`). Nothing in stampede trusts an agent's own
claim, and the combined tree is re-tested before promotion (`SECURITY.md:89-94` states this as the property worth
defending).

firstmate never runs a test suite itself. Its verification story is: "validation belongs to no-mistakes, CI belongs to
the forge, and merge policy belongs to the configured authority" (`VISION.md:71`). Concretely:

- A `no-mistakes` task runs the external pipeline — "no-mistakes alone owns review, fixes, tests, documentation,
  push, PR, and CI" (`AGENTS.md:231`); the pipeline's fix rounds, `ask-user` findings, and CI monitor are observed by
  firstmate's watcher through run ledgers (`docs/architecture.md:150-170`). Gate agents are fenced off from adopting
  the fleet-captain identity via `.no-mistakes.yaml` `disable_project_settings: true`, "honored only from the
  default-branch copy of this file" (`.no-mistakes.yaml:5-13`) — a pushed branch cannot enable its own instructions
  during validation.
- A `direct-PR` task "open[s] PRs without that pipeline" (`AGENTS.md:238`) and relies on forge CI.
- A worker's own `done:` claim is checked for *where the commit is*, not for whether anything passed: the "named-head
  reachability gate that accepts a ship `done:` claim" (`bin/fm-dod-lib.sh:3`) returns 0, per its own contract, when the
  named head "is reachable from a ref that survives the disposable worktree" (`:1131`; the function is
  `fm_dod_named_head_reachable_outside_worktree`, `:1147`). This is firstmate's nearest analogue to stampede's harvest
  of `ARCH DONE #<ticket> <sha>`.
- What firstmate *does* enforce mechanically is the merge: `bin/fm-pr-merge.sh` merges "only after live reads confirm
  the pull request is open, not a draft, mergeable, conflict-free, every unwaived check is green at the current head,
  and every unwaived check the base branch requires has reported at that head, then `gh pr merge` binds that verified
  head with `--match-head-commit`" (`docs/architecture.md:450-451`). An unproved merge "is refused instead of reported
  as landed" (`AGENTS.md:247`). A required check that never reported counts against the merge, not for it
  (`docs/architecture.md:452-453`). The script matches its docs: the required-check rule and head binding are restated
  in its header (`bin/fm-pr-merge.sh:31-58`), the merge call passes `--match-head-commit "$FM_PR_MERGE_HEAD"`
  (`:1829-1831`), and a caller-supplied head is refused (`:583`).

So: firstmate verifies *at the forge, per PR head*; there is no local suite re-run and nothing that tests a combined
tree before merge — the base branch's own CI after landing is the backstop, the GitHub-merge-queue-shaped posture the
2026-11-12 Archon comparison already contrasted with stampede's bors-shaped one. Also notable: firstmate dogfoods its
trust chain hard — human PRs to its own `main` "must be raised through no-mistakes" (`CONTRIBUTING.md:6`), enforced
by a workflow that requires a structured attestation bound to the PR head from no-mistakes v1.46.0+
(`CONTRIBUTING.md:12-15`; pinned action `kunchenguid/no-mistakes/.github/actions/require-no-mistakes@… # v1.80.1`,
`.github/workflows/no-mistakes-required.yml:31`).

## 5. Integration and human authority

Sources: firstmate `AGENTS.md` (:26-43, :228-249, :423-430), `docs/architecture.md` (:422-484), `bin/fm-dod-lib.sh`
(via `docs/architecture.md:428-431`); stampede `CONTEXT.md` §8, §13, `README.md` (:53-68), ADR 0009/0014.

Both projects put merge authority at the centre and make autonomy an explicit grant rather than a default. firstmate's
hard rule 2: "Never merge a PR without the captain's explicit word. A project's captain-approved `yolo` posture is the
only standing relaxation" (`AGENTS.md:33-34`). The knobs: per-project mode (`no-mistakes` / `direct-PR` / `local-only`),
per-project `+yolo` ("with it on, firstmate merges green, in-scope work itself", `AGENTS.md:242`), and a per-instruction
override rule — "A current, explicit, concrete captain instruction overrides any conflicting standing rule written
above … Never infer an override, broaden its scope … or convert one request into standing authority" (`AGENTS.md:425-427`).
Landing paths: `bin/fm-pr-merge.sh` for PRs (forge-side merge, head-bound, green-checked), `bin/fm-merge-local.sh`
for local-only (guarded fast-forward of the recorded base branch). Even autonomous merges get reported: "After an
autonomous merge, give the captain a one-line full-URL or local-main outcome" (`AGENTS.md:248`). The away-mode
extension of authority is unusually careful: merge authority is read from the away record under a cross-subsystem
lock shared with the synchronous forge command, "deliberately confused-agent-grade … rather than fully atomic"
(`docs/architecture.md:458-460`), with named accepted residuals.

stampede's equivalent grant is the session-scoped promote grant (TTL default 4 h, pane-checked so "an agent seat can
never grant itself authorization", `CONTEXT.md` §13) and `stampede autopilot`, composing quiet intake, auto-drain, and
a TTL'd grant (`README.md:66-68`). The structural difference: stampede's autonomy operates on an integration ref that
has *already passed a combined-tree suite gate*, and `main` still moves only by human `promote --confirm` (or the
grant); firstmate's `yolo` merges forge PRs whose greenness is the forge's claim. Both treat destructive/irreversible
actions as never pre-authorizable (firstmate: `docs/architecture.md:223`; stampede: grant never pushes the base branch,
`CONTEXT.md` §13).

## 6. Supervision cost and continuity

Sources: firstmate `README.md` (:51), `docs/architecture.md` (:9-135, :198-218, :220-257), `bin/fm-watch.sh` (:2-55,
:363), `docs/turnend-guard.md`, `docs/supervision-host.md`; stampede `CLAUDE.md` (:47-54), `loop-bot-herd.sh` (:40,
:1486-1527), `CONTEXT.md` §12.

firstmate's headline supervision claim: "a bash watcher sleeps on the fleet and wakes the first mate only when
something needs you" (`README.md:51`). `bin/fm-watch.sh` (5,324 lines) polls every 15 s (`FM_POLL`, `bin/fm-watch.sh:363`),
classifies every wake in bash — absorbing benign no-verb signals only on positive evidence the crew is still working
(`bin/fm-watch.sh:2-9`) — and queues *actionable* wakes to a durable `state/.wake-queue` for the first mate's next
turn. The taxonomy is enormous: declared waits (`paused:`), captain holds, wedge-escalation ladders with
`demand-deep-inspection` markers and optional permanent-wedge ceilings, dead-record suppression keyed to agent
incarnations, worktree-write liveness deferrals (`docs/architecture.md:14-135`). The complementary half is
per-harness **turn-end backstops**: tracked Stop/StopFailure hooks (Claude), blocking `session_stop` (omp), stop-hook
parks (Cursor), so that "when work … needs supervision and no supervision owner provably holds this home with a fresh
beacon, blocking-capable Stop hooks block and nonblocking turn-end integrations force one bounded follow-up"
(`docs/architecture.md:217`). Away mode (`/afk`) moves supervision off the captain-facing session: on a Pi primary the
watcher hands eligible rows to "a persistent in-process supervision conversation" (`docs/architecture.md:179`); beside
other primaries (by default on Claude) the same branch contract runs in a supervision host
(`docs/architecture.md:183`, `docs/supervision-host.md`); on remaining harnesses a daemon handles wakes (`README.md:190`).

stampede's supervision keeps no LLM on duty at all: `loop-bot-herd.sh` is a bash poll loop (`POLL_S` 30 s,
`loop-bot-herd.sh:40`) doing health, verdict harvest, suite gate, quota probes, and reviewer dispatch, with control
flags (`gate-on/off`, `pause/resume`, `drain-on/off`) and a cron-able `once` (`loop-bot-herd.sh:1486-1527`). The
`looper` seat is prompted per bounded decision; AGY quota exhaustion is handled by deferral markers and a standby
orchestrator failover (STATE.md, QUOTA-2/FALLBACK-1). Unattended work is `bin/stampede headless`: batch dispatch →
gate → enqueue with no panes and the reviewer loop off (`lib/cli/stampede-headless.sh:82,94` sets `HEADLESS_MODE=1`,
`CONFIG_REVIEW_LOOP=0`), bounded by re-verdict ceilings, process timeouts, and a dead-letter ledger (`CONTEXT.md` §12).

Which side keeps an LLM session on duty, and for what: firstmate does, always while work is under way ("No turn ends
blind while work is under way", `AGENTS.md:271`) — its supervisor needs judgment because wakes are ambiguous and
workers are arbitrary CLIs. stampede does not — its supervisor needs no judgment because verdicts are anchored lines
and gates are deterministic. firstmate pays that LLM only for *actionable* wakes (routine polling "stay[s] silent",
`docs/architecture.md:134`); stampede pays nothing per poll but can only handle what bash can decide.

## 7. Restart, recovery, state

Sources: firstmate `docs/architecture.md` (:569-574, :67-135, :185-196), `VISION.md` (:41-46); stampede `CONTEXT.md`
§3, §9, §12, §17, `CLAUDE.md` (:102-104).

firstmate: "A restart is a non-event" (`VISION.md:41`). Durable state is `state/<id>.meta` (task metadata incl.
endpoint and worktree), append-only `state/<id>.status` wake-event logs, the wake queue, busy-state records bound to
incarnation tokens ("an event from a superseded incarnation is rejected rather than applied",
`docs/architecture.md:300`), the backlog (`data/backlog.md` via `tasks-axi`, `.tasks.toml` `backend = "markdown"`),
and per-secondmate homes. The subtle piece is that status lines are explicitly *not* current state: "`state/<id>.status`
line is a wake event, not current-state truth; `bin/fm-crew-state.sh` owns current-state reconciliation"
(`AGENTS.md:67`), with precedence rules deciding when a pipeline's run-step record outranks the worker's own last
words (`docs/architecture.md:129`). Recovery reconciles only recorded direct reports against backend inventory by
label, "never sweep[s] a shared endpoint namespace" (`AGENTS.md:124`).

stampede: `.herdr-swarm/` holds the seat ledger (`seats.json`), profile cache, verdict/integration/review ledgers,
leases, traces, snapshots; recovery is the worktree sweep ("seats die only on positive evidence — dead pid / absent
pane / merged branch — abandoned seats auto-commit into salvage", `CLAUDE.md:42-45`) plus `worktree_reconcile` and
the fail-closed integration-ref rule (`CONTEXT.md` §14). Both designs treat conversation memory as worthless and
disks as authoritative; the difference is firstmate has a much richer per-task liveness vocabulary (busy / idle /
unknown / dead, each with a named source, `docs/architecture.md:284-297`) where stampede has pane-aliveness plus the
verdict anchor.

## 8. Intake and routing

Sources: firstmate `AGENTS.md` §7 (:169-209), §10 (:369-388); stampede `CLAUDE.md` (:137-143), `lib/tickets.py`,
`lib/gh_sync.sh`, `briefs/*.in.md`.

firstmate's intake is natural-language chat resolved by the first mate's judgment: project matching, ship-vs-scout
classification ("**Scout** produces knowledge in `data/<id>/report.md`, never a PR", `AGENTS.md:187`), secondmate
scope routing ("Send in-scope work to the fitting secondmate", `AGENTS.md:177`), and dispatch-profile selection
across harnesses/models with quota reasoning (§4). Work items land in a backlog (`tasks-axi` / `data/backlog.md`);
a decision is "simply a task held for the captain" via `bin/fm-captain-hold.sh` (`AGENTS.md:374`). Task briefs are
scaffolded by `bin/fm-brief.sh` with fixed machine-readable contract lines (mode, branch prefix, base branch, forge)
that the spawn re-checks and refuses on mismatch (`bin/fm-spawn.sh:8-24`) — prompt and record cannot drift.

stampede's intake is structured from the start: tickets in `maps/tickets/*.md` with frontmatter (`id`, `status`,
`assignee`, `owns:`, `blocked_by:`) parsed by one shared parser; eligibility is "the single answer to 'may this
ticket be dispatched now'" computed by `lib/tickets.py` (ADR 0020); role seats (`looper`, `arch`, `pm`, `reviewer`,
docs, gh) get rendered briefs from `briefs/*.in.md` templates; GitHub issues sync both ways through `lib/gh_sync.sh`
(dry-run default). Rough mapping: ship task ≈ an `arch`-assigned implementation ticket; scout task ≈ the
research/findings mode (`RESEARCH DONE <topic> <path>`); secondmate has no stampede equivalent — the herd is flat,
one workspace, one slug namespace (`CONTEXT.md` §4), and nothing in stampede runs a second subordinate *swarm* with
its own state directory.

## 9. Review

Sources: firstmate `AGENTS.md` (:229-235), `CONTRIBUTING.md`; stampede `CONTEXT.md` §11, ADR 0018.

firstmate has no standing reviewer inside the fleet, deliberately: "When no-mistakes is selected, no-mistakes alone
owns review … otherwise follow the faster path without adding an independent reviewer. Never hold work outside
no-mistakes for a manual clean verdict, stack serial manual reviews, or infer authority for one from security,
architecture, or risk alone. … A separate review or audit is allowed only when the captain explicitly requests that
deliverable" (`AGENTS.md:231-233`). Review is a property of the delivery path, not a seat. (For its own repo, the
no-mistakes pipeline's review step plus the maintainer's fleet play that role — outside-PR full CI waits on a
`full-ci` label, `CONTRIBUTING.md:33-40`.)

stampede's Autonomous Reviewer Loop is a standing adversarial seat: green verdicts dispatch the commit SHA to the
`reviewer` seat under a durable `reviews.json` state machine, PASS/BLOCK with structured reports, max 2 critique
rounds, then `ALERT_BLOCKED` for a human (`CONTEXT.md` §11); single-reviewer is an accepted limit with quota failover
(ADR 0018). Note the convergent concern and opposite resolution: firstmate forbids stacking a manual review on an
automated pipeline; stampede's reviewer is precisely a manual (LLM) review stacked after an automated suite gate, and
docs-only commits skip it (REV-06).

## 10. Scope and safety boundaries

Sources: firstmate `AGENTS.md` (:26-52), `docs/architecture.md` (:361-367, :259-262), `README.md` (:49); stampede
`SECURITY.md`, `CONTEXT.md` §1/§15, `lib/common.sh` (:240-296).

firstmate's boundaries: five hard rules (never write to a project; never merge without the word; never tear down
unlanded work; crewmates never address the captain; report outcomes faithfully — `AGENTS.md:26-43`); a self-repo
boundary where publishing upstream "requires `config/firstmate-role`'s maintainer opt-in or a captain-approved
one-task consent … and is never granted by gh identity, forge permissions, remotes, repository ownership,
authentication state, environment, or CI" (`AGENTS.md:51`); a data/control plane split for worker steering
(`fm-send.sh` text vs `fm-control.sh` "allowlisted `interrupt`, `exit`, and transactional `relaunch` … no
arbitrary-text or raw-key entry point", `docs/architecture.md:261-262`); and the no-mistakes gate authority boundary
(§4 above). Relay (public X/Discord) is fenced to "normal reversible mention requests", with destructive asks
escalated to a trusted channel (`README.md:52`, `docs/architecture.md:488-491`).

stampede's boundaries: fail-closed profile/preflight (`CONTEXT.md` §1); the promote pane check and session grant
(`CONTEXT.md` §13) with the documented 2026-09-24 cross-pane-injection bypass and its mitigations (STATE.md
INCIDENT-1); gated command execution where the Suite Gate runs under an *allowlist* environment — "`env -u` could
only name what to remove … the ones it did name had pointed suites at the live swarm … five false REDs on 2026-11-07"
(`lib/common.sh:241-246`, the `env -i` allowlist at `:273-284`); grilling rules (`CONTEXT.md` §15); and a
`SECURITY.md` that states plainly "This is not a sandbox" while defending exactly one property: "the integrity of the
verdict" (`SECURITY.md:69-94`). firstmate has no equivalent single security-scope document that I found (looked:
repo root, `docs/` listing, `docs/configuration.md` headings); its safety posture is distributed through `AGENTS.md`
hard rules and per-script guards. One posture difference worth the owner's attention: firstmate launches workers
with blanket auto-approval flags (`--dangerously-skip-permissions` for agy, `bin/fm-spawn.sh:3086`; `--always-approve`
grok, `:3112; `--auto-approve` omp, `:3061) — worker permission prompting is deliberately out of the loop — while
stampede seats agents under Herdr without such flags and treats "agent could modify files" as the stated premise
(`SECURITY.md:94`).

## 11. Portability and floor

Sources: firstmate `README.md` (:58-67), `docs/configuration.md`, `bin/fm-bootstrap.sh` (:1560), `CONTRIBUTING.md`
(:79-96); stampede `CLAUDE.md` (:17-31), `README.md` (:9-13), `lib/pyenv.sh`.

stampede's floor: `/bin/bash` 3.2 on macOS (suites run under `/bin/bash`, STATE.md BASH32-FLOOR), Python with
`tomllib` resolved by `lib/pyenv.sh`, `jq`, `timeout(1)` (or its Python fallback), an authenticated `gh`, Herdr, and
the harnesses; no package manifest, no build (`CLAUDE.md:7-10`). firstmate's floor: macOS or Linux (README badge,
`README.md:4`), a verified primary harness from a list of ten (Claude Code, Grok, Pi, `pi-signed`, omp, Codex,
OpenCode, Cursor Agent CLI, agy; `README.md:62`), git + `gh auth`, the backend's CLI (tmux default), `jq`, and — for
the no-mistakes path — the external no-mistakes/`axi` toolchain, which bootstrap version-checks ("OUTDATED:
no-mistakes (installed: …; requires $NO_MISTAKES_MIN…)", `bin/fm-bootstrap.sh:1560`). Its bash is modern-flavoured
(extensive use of features tested by a "Stock macOS Bash snapshot compatibility" CI job, `CONTRIBUTING.md:56`, and
local `/bin/bash -n` checks), with pinned shellcheck/actionlint versions refused otherwise (`CONTRIBUTING.md:88-90`).
At clone time firstmate does nothing executable — the distro activates when a harness loads `AGENTS.md`; per-harness
hooks/extensions are tracked files (`.claude/settings.json`, `.pi/extensions/*.ts`, `.omp/extensions/*.ts`, `.cursor/hooks.json`)
that need a one-time trust approval (`README.md:81,124-125`). Stampede likewise has no install step, but its entry is a
script (`stampede setup` / `herdr-loop-swarm.sh up`) rather than a prompt.

## 12. Maturity and community

Sources: GitHub API snapshots 2026-12-09; `CONTRIBUTING.md`; firstmate `.github/workflows/`; stampede
`.github/workflows/ci.yml`, `STATE.md`; test directories in both clones (read, not run).

firstmate: created 2026-06-12; ★9,426 and 2,876 forks (snapshot; will be stale on read); 30 contributors, of whom the
top five are kunchenguid (630 commits), tiago-peixoto (78), karotkriss (45), Azd325 (31), WTF-Am-ID (26); ~1,307
commits on `main` (API Link-header count); pushed 2026-12-09T07:40:07Z, i.e. hours before this snapshot; MIT; 2,963
open issues. Tests: 356 `tests/*.test.*` files, self-contained bash scripts driven by `bin/fm-test-run.sh`, which is
"single owner of behavior-suite selection, portable CI lane composition, bounded concurrency admission, per-script
timing markers, family totals, the coverage guard" (`CONTRIBUTING.md:141`) — CI includes a `--check-coverage` job
proving the shards equal the full inventory, four lint partitions (`ci.yml:66`), 19 serial shards (`ci.yml:253`), a
required real-Herdr lane with a pinned Herdr install (`ci.yml:314-319`), plus a stock-macOS-bash compatibility job.
Three workflow files exist at the pin (`ci.yml`, `no-mistakes-required.yml`, `windows-herdr-spike.yml`). The Actions
API still registers eleven workflows under the repo: the other seven (Fork CI, Voice guard, Merge check, native-core,
Canonical PR verification, Security, SF Overlay Check) have no file on `main` at the pin, plus one dynamic Copilot
reviewer, and where those definitions live was not determined. No GitHub releases; versioning is implicit in commits.
Docs: 51 entries in `docs/` (top-level `docs/*.md` alone total ~16.7k lines) plus 30 agent-only skills in `.agents/skills/`.

stampede: created 2026-09-19; ★10, 1 fork; 2 contributors (HinchK 761, cursoragent 25 — the Cursor docs stack
that human landed as VERDICT-1, "Land the Cursor docs stack",
`maps/tickets/verdict-1-land-the-cursor-docs-stack.md`); 787 commits on `main`; Apache-2.0 (`LICENSE`); CI green on `main`
at `cdd2d2b` (run "docs: claim VERDICT-4 (in progress)", 2026-12-09T07:53:14Z); one workflow (`ci.yml`, macOS +
Ubuntu); 3 published releases through v0.7.0; 39 shell suites + `tests/test_attention.py` (`ls tests | wc -l` = 43
including helper dirs); 21 ADRs; a documented ADR/wayfinder/STATE discipline. Per its own roadmap, P0 execution
containment and per-seat cost provenance are open (`STATE.md` 2026-12-08 entry).

## 13. Cost and observability

Sources: firstmate `docs/fleet-ledger.md`, `bin/fm-pipeline-spend.sh`, `docs/configuration.md` (:1085-1097),
`bin/fm-bearings-*.sh`; stampede `lib/telemetry.py`, `CLAUDE.md` (:133-135), STATE.md TRUST-1.

firstmate's accounting is opt-in and mostly external: `config/pipeline-spend` turns on per-task no-mistakes spend
attribution to a private `data/pipeline-spend.jsonl`, "at most once per task incarnation" (`bin/fm-pipeline-spend.sh:6-15`);
`config/fleet-ledger` turns on an append-only `state/fleet-ledger.jsonl` that outside tools can read
(`docs/fleet-ledger.md:1-9`); quota/model choices route through the external `quota-axi` with a documented
TOON/spendPriority selection procedure (`AGENTS.md:99-109`); `/bearings` renders a fleet digest from bounded state.
stampede's `lib/telemetry.py` writes structured JSONL events to `.herdr-swarm/traces/` and streams them as ANSI
badges into the Logs tab (`CLAUDE.md:133-135`), plus `.herdr-swarm/looper-usage.jsonl` for looper decisions; per-seat
worker cost is an explicit open roadmap item (P1 "per-seat cost provenance"). Convergent detail: both probe vendor
quota walls — firstmate via `quota-axi` and per-harness account probes (`bin/fm-claude-account-quota.sh`,
`fm-codex-account-quota.sh`), stampede via `lib/quota.sh`'s agy probe with deferral and reviewer failover (QUOTA-2,
REV-FAILOVER-1).

---

## Side-by-side mechanism coverage

| Mechanism | Stampede | firstmate |
|---|---|---|
| Worktree isolation per worker | ✅ `.herdr-swarm/worktrees/<name>-<slug>`, shared object store (ADR 0006) | ✅ treehouse pool, durable lease per task (`fm-spawn.sh:5120`) |
| Parallel fleet geometry | disjoint targets: `owns:` + leases held to integration (§10) | no ownership bound; overlap = "risk signal", conflicts at rebase/merge (`AGENTS.md:204-206`) |
| Concurrency cap | implicit (roster size; partition exclusives) | optional `config/project-capacity` (spawn exits 75), `lane-capacity` (`AGENTS.md:205`) |
| Tests re-executed by harness on exact commit | ✅ Suite Gate, fail-closed, env-allowlist (`common.sh:262-296`) | — delegated: no-mistakes pipeline or forge CI (`VISION.md:71`); not found in `bin/` (grep for local test execution) |
| Combined-tree re-test before landing | ✅ arbiter drain, suite on merged result, CAS advance (`arbiter.sh:146`) | — merge binds verified green PR head (`architecture.md:450-451`); post-merge base CI is the backstop |
| Adversarial review before integration | ✅ reviewer seat, PASS/BLOCK, max 2 rounds (§11) | — by policy: no stacked manual review (`AGENTS.md:231-233`); no-mistakes review step when that mode is chosen |
| Serialized integration | ✅ one-lock drain onto integration ref | ✅ effectively: forge-side, head-bound one-PR merges; local-only ff via `fm-merge-local.sh` |
| Human promotion gate | ✅ `promote --confirm` or TTL session grant; agent can't self-grant (§13) | ✅ default captain's word per merge; `+yolo` per-project opt-in (`AGENTS.md:33-34,242`) |
| Unattended mode | ✅ headless batch, reviewer off, dead-letter ledger (§12) | ✅ `/afk` away posture: supervision branch/host/daemon + away-record authority (`architecture.md:220-257`) |
| Supervision daemon w/o LLM | ✅ whole supervisor is bash (`loop-bot-herd.sh`) | ✅ bash watcher triage; but an LLM session is always kept on duty for actionable wakes (`AGENTS.md:271`) |
| Usage/cost accounting | ⚠️ looper usage + telemetry traces; worker cost open (P1) | ⚠️ opt-in pipeline-spend + fleet ledger + external quota-axi |
| Restart-proof state | ✅ `.herdr-swarm/` ledgers, sweep, salvage | ✅ `state/`+`data/` records, label-based reconcile (`architecture.md:569-574`) |
| Multi-backend terminals | — Herdr only (by design) | ✅ 10 backends behind `fm-backend.sh` (`architecture.md:304-339`) |
| Hierarchical fleets | — one swarm, flat slug namespace | ✅ secondmates: recursive first mates, own homes, local or SSH (`architecture.md:385-420`) |
| External chat surface | — (terminal only) | ✅ Relay on X/Discord, opt-in token (`architecture.md:486-529`) |
| License / language | Apache-2.0; Bash + Python (bash 3.2 floor) | MIT; Bash (+TS/Python adapter bits) |

✅ shipped and core · ⚠️ partial/adjacent · — absent (where absent, the text says where I looked).

---

## Load-bearing design divergences

1. **Who verifies.** stampede owns verification: the harness re-runs the suite on the exact sha and again on the
   combined tree before any ref advance (`CONTEXT.md` §5, §8). firstmate delegates it: "validation belongs to
   no-mistakes, CI belongs to the forge" (`VISION.md:71`), and its own merge script's job is to *check the forge's
   claims live* and bind the merge to a verified head (`docs/architecture.md:450-460`). Each treats the other's locus
   as out of scope: firstmate's `VISION.md:71` puts validation outside "the command layer"; stampede's `SECURITY.md`
   puts forge trust nowhere at all — it distrusts everything except what it ran itself.
2. **The orchestrator's substrate.** stampede's supervisor is deterministic bash with an LLM prompted per bounded
   decision; firstmate's supervisor is an LLM session with deterministic bash as guardrails ("Scripts own the
   mechanics, agents own the judgment", `VISION.md:33`). Both projects state a version of this split; they draw the
   line at different depths. Consequence: firstmate can absorb arbitrary, ambiguous wakes (a confused worker, a
   dialog on screen) because judgment is on duty; stampede can guarantee that no wake handling ever costs a token
   and that gate behaviour is reproducible.
3. **Concurrency by partition vs by reconciliation.** stampede refuses overlapping dispatch mechanically and holds
   leases until integration (`CONTEXT.md` §10); firstmate dispatches immediately and lets the delivery path reconcile
   rebase/conflict fallout (`AGENTS.md:204-206`). firstmate's stance assumes per-PR forge workflows absorb the
   collision cost; stampede's assumes a shared local integration line that must never see conflicts it didn't cause.
4. **Worker identity: registered agent vs typed CLI.** stampede seats Herdr-registered agents and prompts them by
   pointer (`herdr agent start --kind`, nonce briefs); firstmate types auto-approved harness CLIs into fresh tabs
   (`fm-spawn.sh:3030-3112`). firstmate's choice is what makes it harness-agnostic (any CLI works) and what forces
   its composer-classification machinery to exist; stampede's choice binds it to Herdr's agent semantics and keeps
   prompt delivery a solved, one-line problem.
5. **Review as seat vs review as mode.** See §9 — stampede's reviewer loop is standing infrastructure; firstmate
   forbids inventing manual review outside the chosen delivery path, treating stacked review as process noise
   (`AGENTS.md:232`).
6. **Solo-operator leverage vs single-repo pipeline.** firstmate is explicitly for one captain across *all* their
   projects ("It empowers exactly one individual", `VISION.md:7`), with remote secondmates extending one person's
   reach across machines. stampede is a per-repo swarm harness whose scope is one target repository's
   dispatch→gate→integrate pipeline. They are different shapes of ambition that happen to share most mechanics.

## Commonalities / convergent design

- Worktree-per-worker with a pooled/shared object store, dirty-teardown refusal, and salvage/landed-work proofs
  (stampede §9 + ADR 0010; firstmate `docs/architecture.md:479-484`).
- Append-only worker status as *events, not truth*, with an independent reconciliation read (stampede's anchored
  `ARCH DONE` harvest vs firstmate's status-log fold + `fm-crew-state.sh`; both explicitly distrust the worker's
  last words — firstmate's "A state sourced from the pipeline's own RUN STEP is authoritative" `architecture.md:129`
  is the same epistemic move as stampede's "Never accept an agent's own claim that tests passed" (`CLAUDE.md:110`),
  aimed at a
  different verifier).
- Autonomy as explicit, bounded, never-inferred grant (session grant §13 vs `yolo` + instruction-precedence rules,
  `AGENTS.md:423-430`); both escalate destructive/irreversible/security-sensitive acts to the human by construction.
- On-disk restart-proof state with ledger-driven reconciliation and positive-evidence teardown.
- PTY/prompt delivery discipline born of the same physics (nonce pointer vs encoded-argv single line; both refuse
  multi-KB text into a prompt path).
- Vendor quota probing with deferral (QUOTA-2 vs quota-axi/account probes); both also arrived at "fail closed on
  missing verification, refuse synthetic greens" (profile `test_cmd_is_runnable` vs required-check-must-have-reported
  merge rule).
- Bash-first implementation with pinned lint tooling in CI and no runtime dependencies beyond the CLI floor.

## Cheapest borrows, ranked

From firstmate, for stampede:

1. **Merge head-binding with live green verification** for `promote --pr`: `gh pr merge --match-head-commit` after
   live reads of open/not-draft/mergeable/checks-green-at-head, and refusing a required check that never reported
   (`docs/architecture.md:450-453`; owner script `bin/fm-pr-merge.sh`). Cheap: one function beside `arbiter_promote`,
   and it closes the "recorded metadata is never the authority" gap for the PR path.
2. **Semantic busy-state verdicts with named source.** A per-seat record returning `busy|idle|unknown|dead` *plus
   the source that produced it*, with "unknown is never promoted to busy [or] idle" (`docs/architecture.md:284-297`,
   `bin/fm-busy-lib.sh`). stampede's `resolve_seat_gate` and verify paths re-derive liveness ad hoc; one shared
   verdict vocabulary would sharpen drift/invalidation handling (VERDICT-2's drift-nudge retry is adjacent).
3. **Per-project capacity cap as a dispatch guard**: spawn beyond cap exits a distinct code and the item stays
   queued (`AGENTS.md:205`, `bin/fm-project-capacity-lib.sh`). Complements `owns:` partitions for machine-local
   resources (heavy suites) at near-zero cost.
4. **Herdr native event wait instead of pure sleep**: on capable backends the watcher "replaces its terminal sleep
   with a bounded native event wait" (`docs/architecture.md:321`; `bin/backends/herdr-eventwait.py`). stampede's
   30 s poll could become event-driven without changing any gate semantics.
5. **Wedge escalation ladder with demand-inspection markers and ceilings** (`docs/architecture.md:58-75`): the
   escalation-count + `PERMANENTLY-WEDGED` cap design is a ready pattern if stampede's nudge/drift-retry machinery
   (DRIFT-DEDUP-1) ever needs bounded persistence.

From stampede, for firstmate: the `owns:` partition + lease-held-to-integration discipline (`lib/partition.sh`,
ADR 0012) for projects where same-file collisions are expensive; the harness-run exact-sha suite gate and
combined-tree arbiter re-test (`lib/arbiter.sh`) for local-only projects that have no forge CI to trust; and
`gate_exec`'s allowlist-environment suite execution (`lib/common.sh:262-296`) for anyone whose test suites must not
see the supervisor's ambient variables.

## Method notes and limits

- firstmate pin: `b9f97fa549a25a293ad1339a3ca7db7fad57734b` (2026-12-08 23:40:07 -0800); clone left at
  `/tmp/firstmate-research.3iTPO0/firstmate`. stampede pin: `cdd2d2b9e82b1b14085077d4b698a69d3384d1fb`
  (2026-12-08 23:53:10 -0800), confirmed with `git rev-parse HEAD` during the session; HEAD had not moved when last
  checked mid-session (other agents share this checkout; only this one output file was written).
- What I did not read on the firstmate side: `docs/configuration.md` in full (4,068 lines — used targeted greps);
  `bin/fm-watch.sh` beyond its header and poll constant; the supervision-protocol renderings; Relay/voice client
  code; the extension/hook TypeScript; most of the 356 test files (counted and sampled, not read).
  `bin/fm-pr-merge.sh` and `bin/fm-dod-lib.sh` were first cited via `docs/architecture.md`'s own pointers; a second
  pass then read the merge script's header and merge call (`:31-58`, `:1829-1831`) and the done-claim gate
  (`bin/fm-dod-lib.sh:2-3`, `:1131`, `:1147`), which §4 now cites directly. The rest of those two scripts is still
  per-docs.
- Not executed anywhere: no firstmate script, hook, installer, or test; no stampede suite. firstmate behaviour-vs-doc
  drift is therefore unverified in the places noted; its AGENTS.md/docs are unusually explicit about owning contracts
  per file, which reduces but does not remove that risk.
- GitHub snapshot (2026-12-09, ~08:00 UTC): firstmate ★9,426 / 2,876 forks / 30 contributors / ~1,307 commits /
  2,963 open issues / pushed 07:40:07Z / no releases; stampede ★10 / 1 fork / 2 contributors / 787 commits / CI
  `success` at `cdd2d2b` (07:53:14Z) / releases through v0.7.0. Counts are a dated snapshot, nothing more.
- Stampede's Verdict Trust map at `cdd2d2b`: **active, not suspended** — `maps/verdict-trust.md` is in the tree with
  16 tickets (VERDICT-1 and VERDICT-2 resolved; VERDICT-3 `backlog`, VERDICT-4 `in_progress` per their frontmatter and
  the HEAD commit message). PR #228 ("docs: suspend the Verdict Trust map") is **OPEN and unmerged** (checked via the
  API during the session; its body says "Do not merge without the human"), so nothing in it — including the paused
  statuses it proposes — describes the tree at this pin. Unmerged VERDICT-3/VERDICT-4 branches exist per that PR's
  body; not inspected.
- `docs/lib-guide.md` was not used as evidence for live behaviour anywhere above; every stampede mechanism claim was
  checked against `loop-bot-herd.sh`, `herdr-loop-swarm.sh`, `bin/`, or `lib/` at the pin.
- Second-pass cite check: after the first draft, about ninety `path:line` cites were re-read against the clone and the
  stampede tree. That corrected nine line-level cites (in `bin/backends/herdr.sh`, `bin/fm-lease-lib.sh`, the
  no-mistakes workflow, `README.md`, `docs/architecture.md`, and two stampede cites), two counts (backend adapters,
  workflow files), and the `bin/` size figure. The remaining cites were not individually re-read.
