# Wayfinder Map: Verdict Trust

> **Status: suspended 2026-12-09.** The driver (HinchK) suspended this map after VERDICT-2 landed. The destination below is unchanged and still wanted; no further ticket is dispatched until the map is resumed. See [Suspended](#suspended) for what is paused, where the unmerged work sits and how to resume.

**Destination**: A green from `make check` and a `green` or `promoted` ledger row mean what they say on both platforms. Ticket eligibility is decided once, on every dispatch path. `down` never tears down unasked. And no pull request from the 2026-12-08 repository report is left open.

**Origin**: the 2026-12-08 repository report (kept outside this repository as `stampede-CODEX-repo-report-2026-12-08.md` next to the repository root; each ticket repeats the evidence it needs), followed by three rounds of grilling with HinchK on 2026-12-08. Every recommendation was accepted.

This map carries execution, which a decisions-only map does not: the audit had already specified most of the work. The decisions that were still open were settled at charting and are written into the tickets that depend on them.

## Suspended

Decided 2026-12-09 by the driver. A suspension is a pause, not a verdict: nothing here is withdrawn or superseded.

**What is paused.** All 14 open tickets (VERDICT-3 to VERDICT-14, ELIG-2, ELIG-3) carry `status: paused`. That is a *parked* status under [ADR 0020](../docs/adr/0020-ticket-eligibility-and-status-categories.md): no dispatch path takes it (headless, interactive and the bounded looper take only `backlog`, `ready` and `queued`), and it holds no `owns:` paths. Without that change VERDICT-3 and VERDICT-4 were dispatchable, because their blockers had resolved. Every other ticket stays blocked behind a paused ticket, since `paused` is not terminal.

**What stays done.** VERDICT-1 (`96b2dd7`) and VERDICT-2 (`114a8ee`) are on `main` and stay resolved. They fixed the supervisor drift and ledger rows, and the documentation stack now matches the code.

**What was not landed.**

- VERDICT-3: pushed as `f1dfc6d` on branch `claudio/done-criteria-preamble-5365c3`, a cherry-pick of `c80e3e4` onto `main` at `4d93758`. It has no pull request and is not on `main`. `make check` passed on it (lint clean on 77 shell files, 39 suites, 1499 assertions, 0 failing); CI has not run, because it runs only on pushes to `main` and on pull requests. Review findings that should be settled before it is merged are in the [VERDICT-3 ticket](tickets/verdict-3-seat-brief-policy.md#state-at-suspension).
- VERDICT-4: in progress when the map was suspended. Four commits are pushed on `verdict-4/aborted-suite-is-red` (tip `1e5b01c`), with no pull request and nothing merged. The full `make check` was not run on it; the [VERDICT-4 ticket](tickets/verdict-4-aborted-suite-is-red.md#state-at-suspension) says what was verified.
- VERDICT-5 to VERDICT-14, ELIG-2 and ELIG-3: not started.

**Consequences while suspended.** The gaps the map names stay open. In particular a suite that aborts can still read as green (VERDICT-4), a refused enqueue can still read as green (VERDICT-8), and `down` can still retire worktrees without asking (VERDICT-7). Nothing in the claim-check roadmap that relies on a trustworthy verifier (the containment pilot, the benchmark) should be treated as unblocked; see the note in the [roadmap](../docs/roadmaps/2026-12-07-claim-check-and-priority-roadmap.md). VERDICT-13 (CI required on `main`) is the driver's act and is not done.

**To resume.**

1. Decide the order again. The *Order* paragraph below still describes the intended sequence.
2. Set `status: backlog` on the tickets being released, and nothing else, starting with VERDICT-3 and VERDICT-4. Re-pin each `assignee:` at dispatch.
3. Re-grep the line numbers the tickets cite. They were taken from `main` at `5d13d85`, and `main` has moved since (`4d93758` when suspended).
4. Run `bash lib/arbiter.sh init-ref` and start the `herdr` daemon first, as the note under Notes says.
5. For VERDICT-3, rebase `claudio/done-criteria-preamble-5365c3` onto `main` and open its pull request; do not redo the cherry-pick.

## Active Frontier

> Frozen at suspension. Read the lists as the state to resume from, not as work available now.

Resolved:

- [x] [VERDICT-1](tickets/verdict-1-land-the-cursor-docs-stack.md) — land the Cursor docs stack (resolved 2026-12-08: landed through #225, merge `96b2dd7`)
- [x] [VERDICT-2](tickets/verdict-2-land-recovered-drift-dedup-and-session.md) — land the recovered DRIFT-DEDUP-1 and SESSION-1 (resolved 2026-12-09: PR #227, merge `114a8ee`)

Takeable on resume:

- [ ] [VERDICT-3](tickets/verdict-3-seat-brief-policy.md) — the seat-brief policy from the same stash, as its own pull request (was blocked by VERDICT-1)
- [ ] [VERDICT-4](tickets/verdict-4-aborted-suite-is-red.md) — an aborted suite is red; assertions that can fail; `timeout(1)` as a declared prerequisite (was blocked by VERDICT-2)

Blocked, in the order they open up:
- [ ] [VERDICT-5](tickets/verdict-5-unverified-ci-leg-is-not-green.md) — a CI leg that never got a runner is unverified (after VERDICT-4)
- [ ] [VERDICT-7](tickets/verdict-7-review-range-and-teardown-consent.md) — the review fast path judges the whole change; `down` asks first (after VERDICT-4)
- [ ] [VERDICT-8](tickets/verdict-8-refused-enqueue-is-not-green.md) — a refused enqueue is not green (after VERDICT-4)
- [ ] [ELIG-3](tickets/elig-3-gh-sync-onto-ticket-parser.md) — gh_sync reads tickets through the shared parser (after VERDICT-4)
- [ ] [VERDICT-6](tickets/verdict-6-eligibility-cycles-and-whole-repo-rule.md) — dependency cycles, synonyms on record, the whole-repository claim, the shim's deletion, ADR 0020 (after ELIG-2)
- [ ] [VERDICT-9](tickets/verdict-9-bound-base-branch-and-cas-retry.md) — the base branch is bound; a CAS loser comes home (after VERDICT-8)
- [ ] [ELIG-2](tickets/elig-2-supervisor-and-attention-onto-eligibility.md) — the supervisor guard and attention ask the eligibility module (after VERDICT-2, VERDICT-4, VERDICT-8)
- [ ] [VERDICT-11](tickets/verdict-11-fail-closed-branches-get-teeth.md) — teeth for the supervisor's fail-closed branches; the unlocked-worktree rule (after VERDICT-8)
- [ ] [VERDICT-10](tickets/verdict-10-locks-through-the-reaper-key-off-argv.md) — every lock through the guarded reaper; the key off the command line (after VERDICT-6, VERDICT-7, ELIG-2)
- [ ] [VERDICT-12](tickets/verdict-12-docs-remainder.md) — the documentation remainder (after VERDICT-1, VERDICT-4, VERDICT-6, VERDICT-9)
- [ ] [VERDICT-14](tickets/verdict-14-mechanical-gate-for-automation-prs.md) — a machine checks automation pull requests for shell changes that are not comments or usage text (after VERDICT-4)
- [ ] [VERDICT-13](tickets/verdict-13-ci-required-on-main.md) — human: CI required on `main`; close the map (after every other ticket)

16 tickets: 2 resolved, 14 paused (2 of them takeable on resume, 12 blocked). Two are the driver's (VERDICT-1, resolved; VERDICT-13, last). ELIG-2 and ELIG-3 were re-parented here from [Ticket Eligibility](ticket-eligibility.md), ids stable.

Order: the Cursor stack and the recovered work go first, because both edit `loop-bot-herd.sh`, which four later tickets also need. Then VERDICT-4, because it owns `tests/` and every later ticket's seeded-regression pair depends on the sentinel it installs; nothing that edits a suite starts before it integrates. After that the chain runs through the files: VERDICT-8 then ELIG-2 then VERDICT-11 on `loop-bot-herd.sh` and `tests/test_async_gate.sh`; ELIG-2 then VERDICT-6 then VERDICT-10 on `lib/partition.sh`; VERDICT-8 then VERDICT-9 on `tests/test_arbiter.sh`. VERDICT-3, VERDICT-5, VERDICT-7 and ELIG-3 have no further dependency and fill the gaps. The destination is reached when VERDICT-13 resolves.

## Notes

- **Domain and invariant.** Bash 3.2 and Python-stdlib orchestration of LLM agent seats; the supervisor verifies what workers claim. `looper` orchestrates, `arch` implements (`CONTEXT.md` §1, §5, §7).
- **Skills each working session should consult**: the seeded-regression discipline (`tests/helpers/seed.sh`, SEEDED-1, `CONTRIBUTING.md`); Fail-Closed (`CONTEXT.md` §1); "claims need receipts" (`CLAUDE.md`). For any decision the ticket did not settle, stop and report it; do not settle it in the seat.
- **Standing preferences for this effort**
  - Every fix ships with a seeded-regression pair: a test that goes red when the fix is reverted, built with `with_seeded_defect`.
  - Gate first. VERDICT-4 owns `tests/`. No ticket that edits a suite is dispatched before VERDICT-4 integrates.
  - Line numbers in the tickets cite `main` at `5d13d85`. Re-grep after VERDICT-1 lands; the Cursor stack moves some of them.
  - `CHANGELOG.md` is edited by every code ticket and owned by none. Each appends one `[Unreleased]` bullet in its pull request. On a textual conflict, rebase and re-verdict. The precedent is the last wave, where seven of nine tickets left the changelog to the release pull request and one shipped unlisted; VERDICT-12 checks nothing is missing. A ticket that adds, renames or removes a public function in `lib/` also adds `docs/lib-guide.md` to its `owns:` and updates that file itself.
  - Human-only acts: merging, pushing, branch rules, pausing the Cursor automation (VERDICT-1, VERDICT-13).
  - Automation pull requests: one stack at a time; documentation and usage text only; a behaviour change closes the pull request. VERDICT-12 writes this into `CONTRIBUTING.md`; [VERDICT-14](tickets/verdict-14-mechanical-gate-for-automation-prs.md) gives it a mechanical check.
  - Automation pull requests chain branch to branch: each one's base is the previous one's branch, so merging the top one merges nothing into `main`. Read `baseRefName` before merging. To land a chain, retarget its top pull request to `main` and merge that; close the others by hand once their heads are in `main`. Learned on VERDICT-1, the hard way.
  - A CI leg cancelled as "not acquired by Runner of type hosted" is *unverified*. Re-run it before merging; do not read it as green or as a code failure.
  - A human task in progress without `owns:` holds the whole repository once VERDICT-6 lands, as ADR 0012 §E says. That is intended.
- **Before the first dispatch on the driver's machine** (state on 2026-12-08, not code): run `bash lib/arbiter.sh init-ref`, because the local integration ref `swarm/stampede/integration` was deleted that day and `arbiter_drain` refuses without it (`lib/arbiter.sh:368-378`); start the `herdr` daemon; expect `stampede doctor` to report the stale 2026-11-08 `seats.json`.
- **Issue sync**: `bash lib/gh_sync.sh --dry-run` will propose issues for the thirteen new tickets. `--apply` only on the driver's word.
- **Terms used on this map**, in the glossary once VERDICT-12 lands them: **False Green**, a green Suite Gate result or a `green` or `promoted` ledger row that no real run produced; **Unattended Teardown**, a `down` that retires worktrees without the operator's confirmation.

## Decisions so far

<!-- the index: one line per closed ticket, enough to judge relevance, then the ticket for the detail -->

- [Land the Cursor docs stack](tickets/verdict-1-land-the-cursor-docs-stack.md): twenty chained documentation pull requests (#206, #208 to #226) landed on `main` as one merge through #225 (`96b2dd7`), after two reviews and a local full gate on the exact merged tree. One progress-message hunk was waived, and four documentation statements the stack narrowed to match unchanged code were accepted as true, with the teeth scheduled on [VERDICT-9](tickets/verdict-9-bound-base-branch-and-cas-retry.md) and one question left in the fog.
- [Land the recovered supervisor work](tickets/verdict-2-land-recovered-drift-dedup-and-session.md): DRIFT-DEDUP-1 and SESSION-1 landed through #227 (`114a8ee`). Review found two edges the recovered code had wrong, and both were fixed before the merge: a failed session-id mint could stop the drain recording a RED outcome, and a lost nudge was never retried. A drift is now skipped only once its nudge was delivered, and telemetry metadata never gates a ledger write. The regression pairs are in the suites.

## Not yet specified

In scope, not yet sharp enough to ticket. Each names what has to happen first.

- **Headless conclusion ignores the arbiter.** `lib/headless.sh:296-308` runs the drain with `|| true` and never reads the outcome, so a drain that ends in conflict, RED or refusal still prints "concluded green" and exits 0 with the lease held. `lib/headless.sh:104-110` also refuses a critique turn while the worker's pid lives, so a first stale verdict can dead-letter with attempts unused. Revisit after VERDICT-9 settles hand-back semantics, and after VERDICT-2 lands.
- **An ungated integration at the library level.** `arbiter_drain` advances the integration ref with no suite when `TEST_CMD` is unset, `none` or `true` (`lib/arbiter.sh:59-62`, `:436`; pinned by `tests/test_arbiter.sh` case 215). `stampede arbiter` refuses that case (`lib/cli/stampede-arbiter.sh:49-52`), and so does the profile. The Cursor stack made the documentation say this; the code did not change. Decide whether the library keeps its ungated path or refuses like the command does. Revisit with VERDICT-9, which owns `lib/arbiter.sh`.
- **A pinned macOS runner label.** `macos-latest` resolved to `macos-26-arm64`, the image in GitHub's capacity notice. Whether a pinned label is assigned runners more reliably needs a week of run data. Revisit at VERDICT-13.
- **Undetermined gates have no retry cap under autopilot.** A deterministic exit 124 re-runs the suite on every pass and blocks the head of the queue (`lib/arbiter.sh:313-323`). Revisit after VERDICT-9.
- **Headless worktrees are listed by `down` and never retired.** The ledger records `headless-<seat>` (`lib/cli/stampede-headless.sh:118`) while the worktree lives at `worktrees/<seat>` (`:133`), and `worktree_prune` recomputes the path from the name (`lib/worktree.sh:275`). Revisit after VERDICT-7.
- **The session id can split mid-run.** `telemetry_session_id` (`lib/common.sh`) re-mints `<state>/telemetry-session` when the file is empty, and two processes can race the mint. The supervisor holds `$SESSION_ID` from startup while the arbiter re-reads the file, so a re-mint mid-run gives the arbiter's rows a different join key from the supervisor's. Pre-existing; SESSION-1 made it matter (found in the review of VERDICT-2). Revisit after VERDICT-2: one mint per run, or a mtime check.
- **An undelivered drift nudge is unbounded.** Since VERDICT-2 the supervisor retries a stale or unresolvable nudge on every pass until it is delivered, so a seat whose prompts keep failing gets one row and one attempt per pass. That is what `main` did for every anchor before the fix, narrowed to a broken channel, and every pass warns. The reviewer of VERDICT-2 would still bound it: retry at most once per `DRIFT_RETRY_S` (read `.ts` in the predicate), because the ticket exists to stop ledger growth. First find out whether `herdr agent prompt` fails for a blocked or busy seat; nobody has checked. Revisit after VERDICT-2.
- **Ledger growth.** `session-verdicts.jsonl` and `integration.jsonl` are append-only and never compacted; each poll slurps them whole. Small at two rows. Revisit when a swarm runs long enough to measure.
- **The supervisor's remaining private rules.** `origin/main` hardcoded at `loop-bot-herd.sh:1097` and `:1463`; the inlined runnable-`TEST_CMD` rule; eleven hand-built verdict rows. Revisit after VERDICT-8 and VERDICT-9.

## Out of scope

Ruled out at charting on 2026-12-08. These return only as fresh efforts.

- **The execution-containment pilot** (roadmap P0). Its acceptance evidence relies on the verifier this map repairs. It is the next map. That order holds while this map is suspended: the pilot does not start ahead of it unless the driver decides otherwise.
- **Per-seat cost provenance and the repeatable benchmark** (roadmap P1). SESSION-1 in VERDICT-2 is their first step.
- **Splitting the supervisor.** `cmd_once` runs twelve jobs (`loop-bot-herd.sh:1418-1444`) and `lib/cli/stampede-headless.sh:80` obtains its functions by sourcing the command. A refactor, not a fix.
- **Dead configuration beyond `[geometry]`.** Nine exports with no reader, `write_env`/`ENV_FILE`, `headless_deadletter_due`.
- **Portability helpers.** A shared `fmt_epoch` for the BSD-only `date -r` (`lib/arbiter.sh:620`); a jq minimum-version probe.
- **Command-line parity beyond the one remedy line.** `stampede` wrappers for the supervisor subcommands; merging the two `down` parsers.
- **Splitting `blocked_by` from `depends_on`.** They stay synonyms until a real ticket needs the difference.
