# Stampede Claim Check and Priority Roadmap

**Date:** 2026-12-07  
**Repository revision checked:** `0ad17cf` (`main`, merged 2026-12-07)  
**Inputs:** Shared-chat architectural teardown; current repository source and ADRs; GitHub repository API snapshot on 2026-12-07.  
**Purpose:** Correct the teardown against current evidence and turn the remaining gaps into a sequenced roadmap. This is a planning document; no product behavior is changed here.

> **Status note, 2026-12-09: the [Verdict Trust](../../maps/verdict-trust.md) map is suspended.** This roadmap's priorities are unchanged; the note says what the suspension holds up.
>
> - **P0 dependency readiness.** The first part landed as P0.1 (`blocked_by:` waits for integration, v0.7.0). Fail-closed cycle detection and the written meaning of `blocked_by:` against `depends_on:` are the remaining items, and they sit in VERDICT-6 on that map. They are not started.
> - **P0 execution containment, P1 benchmark, P1 cost provenance, P2 local models.** The map ruled the containment pilot out of its own scope because its acceptance evidence relies on the verifier the map repairs, and the benchmark and cost work follow it. With the map suspended that verifier is not repaired, so none of these should begin on the assumption that a green means what it says. Whether to start one anyway is the driver's call and is not made here.
> - **Resuming.** Resume the map first (its *To resume* steps), or record a decision to proceed without it.

## Executive summary

The teardown's central architectural assessment holds: Stampede separates worker claims from supervisor verification, gates exact commits, retests combined changes in an arbiter worktree, and keeps base-branch promotion behind a human boundary. Its security caveat also holds: Stampede is not a process sandbox, and agents run with the invoking user's filesystem, environment, Git credentials, and network access.

Several recommendations and maturity claims in the teardown are stale or too broad. Stampede already has an interactive adversarial reviewer loop, persistent project documentation and task context, trust-tax telemetry, and published `v0.6.0`/`v0.6.1` releases. The old list of nine open issues is not current: the repository API returned no open issues on 2026-12-07. The immediate roadmap should therefore focus on (1) making ticket dependency readiness match integration state where downstream work depends on integrated code, (2) a scoped execution-containment pilot, and (3) a reproducible experiment with honest per-run and per-seat evidence. Local-model support remains a hypothesis to evaluate, not an assumed destination.

## Claim audit

| Teardown claim | Finding | Evidence and correction |
| --- | --- | --- |
| Stampede's core is a trust and integration layer, not merely an agent launcher. | **Confirmed, with scope limits.** | `README.md`, `SECURITY.md`, `loop-bot-herd.sh`, and `lib/arbiter.sh` show independent suite gating, review, integration, and promotion boundaries. This protects verdict and Git-ref integrity; it does not contain arbitrary agent code. |
| Supervisor verifies the claimed commit, checks tree cleanliness before and after tests, and rejects drift. | **Confirmed.** | `loop-bot-herd.sh` canonicalizes and resolves the SHA, checks `gate_tree_matches` before running the suite and again after it, and invalidates a result if the tree changes. See `harvest_verdicts()` and ADRs 0002/0008/0013. |
| Arbiter merges the gated SHA, tests the combined tree, advances by CAS, and leaves base-branch promotion to a human. | **Confirmed.** | `lib/arbiter.sh`, ADR 0009, and the promotion flow document these controls. Interactive draining is deliberate and reviewable; don't describe every green verdict as automatically integrated. |
| `owns:` leases prevent conflicts and are held through integration. | **Confirmed, with a known limit.** | `lib/tickets.py`, `lib/partition.sh`, and ADR 0012 keep path claims through integration. Path overlap is only an approximation: disjoint files can still have semantic dependencies. |
| Headless mode is bounded and does not run the interactive reviewer loop. | **Confirmed.** | ADRs 0015 and 0016 specify bounded batch execution and the accepted reviewer-loop exception. Interactive mode does have reviewer gating. |
| Stampede has no security sandbox; workers run as the invoking user and can access host files, credentials, and network. | **Confirmed.** | `SECURITY.md` explicitly says this. `GATE-HERM-2` allowlists the environment for test execution; that is gate hermeticity, not worker containment. |
| Add an independent QA agent/reviewer loop. | **Already implemented in interactive mode.** | `loop-bot-herd.sh` contains review dispatch and verdict handling; `lib/config.sh` configures reviewer loops and bounded rounds; ADR 0018 documents non-AGY reviewer failover. Headless review remains intentionally disabled. A multi-reviewer panel is not justified without evidence that the current loop misses important defects. |
| Add dependency-aware scheduling. | **Partly present; semantics need a decision.** | `lib/tickets.py` parses `blocked_by:` and `depends_on:` into blocker IDs, but `_open_blockers()` currently treats a terminal status as resolved. ADR 0020 makes that an explicit eligibility rule, while `owns:` claims remain held until integration. For dependencies that require a predecessor's code, terminal status may be too early. Define and test the distinction before changing the accepted ADR contract. There is no cycle check in the eligibility module. |
| Add persistent project knowledge. | **Partly present already.** | `CONTEXT.md`, ticket maps, briefs, handoff/state files, and ADRs preserve project knowledge. Runtime retrieval or automated context selection is not established by those files and should be considered only if repeated rediscovery is measured. |
| Add cost and performance tracking. | **Partly present.** | `docs/findings/trust-tax-telemetry-measurements.md`, `lib/telemetry.py`, and `lib/quota.sh` cover measured process proxies and some provider/quota information. Per-seat worker token/cost attribution is still incomplete; missing data is intentionally represented as missing rather than fabricated. |
| Current open issues include #164, #165, #170–#173. | **Stale.** | The GitHub open-issues endpoint returned `[]` on 2026-12-07. Treat the teardown's issue list as a historical snapshot, not active backlog. Re-triage source-level gaps into current ticket files before opening issues. |
| There are no published releases or tags. | **False now.** | GitHub currently lists releases `v0.6.0` and `v0.6.1`. `SECURITY.md` still says there are no releases or tags, so that policy text needs a truth sweep. |
| Stampede is not production-ready. | **Not a verifiable binary claim.** | Readiness depends on the target and threat model. It is clear that the current product does not isolate workers from host permissions; that limitation must be part of any adoption decision. Avoid making a blanket readiness claim without a defined deployment profile and evidence. |

## Priority roadmap

### P0 — Make dependency readiness safe for code-dependent tickets

**Problem:** A dependent ticket can become eligible when its blocker is terminal, while the predecessor's path claim remains held until its change is integrated. This is an explicit difference between `blocked_by` eligibility and `owns:` lease release. For code-dependent work, dispatching from a base that does not contain the predecessor can lead to stale assumptions and avoidable integration conflicts.

**Work:**

1. Write down the intended meanings of `blocked_by:` and `depends_on:`. Decide whether one means “work completed” and the other means “change integrated,” or whether all code dependencies require integration evidence.
2. Preserve current ADR 0020 behavior for ordinary terminal blockers unless a new decision explicitly changes it.
3. Add fail-closed cycle detection for ticket dependencies, with clear diagnostics naming the cycle.
4. Add fixtures for unresolved blockers, terminal-but-not-integrated blockers, integrated blockers, missing blocker records, and dependency cycles.

**Acceptance evidence:** Eligibility cannot dispatch a code-dependent ticket before the required integration record exists; no dependency cycle is dispatched; existing terminal-only workflows retain their explicitly chosen semantics; documentation and `tests/test_tickets.sh` agree.

**Primary files:** `lib/tickets.py`, `tests/test_tickets.sh`, `docs/adr/0020-ticket-eligibility-and-status-categories.md`, `CONTEXT.md`.

### P0 — Define and prototype an execution-containment boundary

**Problem:** Worktree isolation is Git concurrency isolation, not security isolation. An agent process can read host-accessible files, use inherited credentials, access the network, and run arbitrary commands. This limits claims about zero trust and makes sensitive-target use a separate decision from the correctness of the verifier.

**Work:**

1. Specify a threat model and supported pilot environment before selecting a container or VM implementation.
2. Prototype one opt-in worker runner with a disposable filesystem/worktree boundary, no ambient secrets, explicit resource limits, and network denied by default with narrowly declared exceptions.
3. Keep credentials and the arbiter/promotion authority outside the worker environment. Do not pass a credential that lets a worker move protected refs.
4. Run tests in a separate constrained environment and capture the environment policy and execution receipt with each run.
5. Document escape and host-platform limitations; do not call the pilot a general sandbox until measured and reviewed.

**Acceptance evidence:** Adversarial fixtures show a worker cannot read a designated host secret, modify a protected host path/ref, or make an undeclared network request; ordinary ticket work and independent verification still complete; teardown removes the disposable environment; failures remain visible and fail closed.

**Primary files:** `SECURITY.md`, a new execution-policy ADR, runner implementation, and hermetic attack-fixture tests. Keep the existing unsandboxed mode clearly labeled until the pilot is proven.

### P1 — Turn the trust hypothesis into a repeatable benchmark

**Problem:** Current trust-tax measurements are useful historical receipts, but they are not a randomized or repeated comparison of Stampede against a single-agent/control workflow. They cannot establish that multi-agent operation improves outcomes, that distrust behavior emerges, or that a fat harness permits thinner models.

**Work:**

1. Build a small fixed workload with versioned acceptance checks and a stable starting snapshot.
2. Compare at least a single-agent control with a Stampede multi-agent condition; separately vary reviewer/integration controls where feasible.
3. Repeat runs, balance run order, record model/provider/version, prompts/config, timeouts, machine limits, human interventions, failures, and run costs where providers report them.
4. Preserve raw run artifacts and distinguish direct observations, derived metrics, and hypotheses.
5. Treat “zero-trust policy convergence” and “fat harness / thin model” as preregistered hypotheses with measurable falsifiers.

**Acceptance evidence:** A clean command reproduces a run from a pinned configuration; result tables include failed and incomplete runs; control/treatment differences can be recomputed from raw records; no unsupported universal claim is made from a small pilot.

**Primary files:** `maps/evolving-harness-swarm/issues/01-workload-and-success.md`, `03-evaluation-methods.md`, `09-experiment-protocol.md`, plus a runnable experiment harness and new findings with receipts.

### P1 — Complete per-seat usage and cost provenance

**Problem:** Stampede has trust-tax and operational telemetry, but worker-seat token and cost attribution is incomplete. Without it, a benchmark cannot report the actual resource cost of additional agents with confidence.

**Work:**

1. Record provider-reported usage by run, ticket, seat, model, and worktree when available.
2. Keep fields absent when a provider does not report them; separate measured cost from local price estimates.
3. Track wall time, retries, reviewer rounds, suite-gate time, integration-gate time, and human intervention using existing event boundaries.
4. Add an export that derives benchmark tables from the raw JSONL traces and ledgers.

**Acceptance evidence:** Per-seat records join to run and ticket identifiers; missing usage remains `unknown`/absent rather than zero; totals are reproducible from source events; tests cover duplicate events and incomplete provider reports.

**Primary files:** `lib/telemetry.py`, `lib/quota.sh`, `docs/findings/telemetry-schema.md`, and telemetry tests.

### P2 — Evaluate local-model and adapter interchangeability

**Problem:** The README says local models are deferred. Provider and harness variety exists, but the local-model part of the fat-harness/thin-model thesis is not established in the current release.

**Work:**

1. Define a minimal adapter contract for one task, one tool surface, structured completion evidence, timeout/cancellation, and reported usage.
2. Trial one local model behind that contract only after the P1 benchmark and containment boundary exist.
3. Compare quality, failure modes, latency, resource use, and operator effort with the same workload and harness policy.
4. Keep model choice interchangeable; do not hard-code a local model as the assumed winner.

**Acceptance evidence:** The same pinned experiment can switch between a hosted CLI and a local adapter without changing acceptance criteria or evidence schema; results report model and runtime configuration; the local condition is evaluated on task outcomes rather than claimed as safer by default.

**Primary files:** `README.md`, provider adapter/configuration code, and the experiment protocol.

## Explicitly deferred

- **A second or panel of reviewers:** the interactive independent reviewer loop already exists. Revisit only if benchmark or incident evidence shows misses attributable to single-reviewer limits.
- **A new project-memory system:** Stampede already has briefs, maps, handoffs, `CONTEXT.md`, and ADRs. First measure which decisions agents repeatedly fail to recover.
- **A large orchestration-platform rewrite:** the current lean local harness is a deliberate architectural choice. Add only capabilities supported by the roadmap evidence.
- **Claims of emergent zero-trust convergence or cost superiority:** these remain research hypotheses until repeatable experiments support them.

## Next decision gate

The first implementation slice should settle the dependency semantics and cycle behavior in P0, while the execution-containment work begins as a bounded design and attack-fixture pilot. Do not expand unattended autonomy or describe Stampede as process-isolated until the containment acceptance evidence is available. The research benchmark should then measure the cost and outcome trade-offs of these controls against a single-agent baseline.
