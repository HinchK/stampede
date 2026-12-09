# Stampede Strategy

## Vision
<!-- vision: author-approved 2026-12-09 -->

Stampede exists so that a maintainer can put a small team of coding agents to work on a Git repository and decide what to accept from evidence they can inspect.
It serves the maintainer who owns the repository's working rules and turns scoped tickets into staged changes with a traceable history.
It owns exactly one thing: the coordination of agent work from ticket intake to verified Git integration.

### Work starts with a bounded ticket

A ticket states its intended outcome, completion criteria, and verification before dispatch.
Project-local tickets own scope, reserved paths, and acceptance, and local ticket state drives dispatch by default.
An explicitly selected GitHub triage mode can source assignments and readiness from GitHub while the ticket's working rules stay local.
Dispatch waits when the selected authority cannot establish readiness.
The dispatcher checks ticket eligibility and reserves declared paths before concurrent work begins.
A prerequisite that changes the repository keeps dependent work waiting until its changes reach the integration ref.
When a prerequisite requires no repository change, the maintainer can close it with a local record of the outcome.
Scope decisions and ambiguous acceptance criteria return to the maintainer.

### Automation has a budget

The coordinator makes bounded decisions from recorded project state, with routine actions limited by the operator's attention setting.
Models and harnesses fit the seat's job, and provider substitution preserves the seat's authority and reports the change.
Automatic model tier changes require opt-in, measured outcomes and spend, an explicit per-role provider and price policy, and a reversible model choice.
Headless batch work is reserved for small changes whose acceptance the suite can establish, with limits on attempts and runtime.
A demonstrated suite-green incident can reopen the headless review boundary for maintainer judgment.
When configured, independent review is a gate with an assigned reviewer and a stopping point.
Exhausted retries or unresolved questions leave a visible handoff.

### Evidence follows the tree

The supervisor independently runs the project's real suite against the exact worker commit under bounded, explicit execution conditions.
The arbiter runs the configured suite itself on the exact combined candidate tree before advancing the integration ref.
A result supplied by a remote runner cannot substitute for the arbiter's gate.
Every candidate needs its own worker evidence, and every integration ref advance needs a suite run on the resulting tree.
A separate receipt store adds no precondition to a verified ref advance.
Missing inputs, a moving tree, and an interrupted gate leave the result unverified, with a reason the maintainer can act on.
A conclusive test failure is recorded distinctly from a failure to obtain a verdict.
Changing a worker commit or combined tree invalidates the evidence for the previous version.

### Human authority travels with the action

The maintainer controls advancement to the base branch through explicit confirmation or a revocable, expiring authorization for local promotion.
The integration queue and staged ref make the work inspectable before it advances.
A maintainer can opt in to publishing verified integration refs to a draft pull request under a revocable authorization.
Pushing the base branch, merging on the host, and releasing remain decisions for the maintainer.
Agent messages and successful gates carry evidence and leave authorization with the maintainer.
The execution path enforces promotion and review boundaries wherever an agent can invoke it.

### Recovery preserves the maintainer's work

Concurrent writers use separate worktrees, and lifecycle actions identify managed seats and worktrees from recorded project state.
When the seat ledger is missing, recovery can re-establish ownership from corroborating host and Git records.
Automatic recovery requires a preview, confirmed ownership and seat death, and verified preservation of dirty or unmerged work before cleanup.
Ambiguous ownership keeps cleanup from touching the checkout.
The operator can inspect failures and resume work from the recorded state after interruption.

### Scope

Stampede delegates model execution to harnesses, terminal operation to the workspace host, and test assertions to the repository's suite.
Another workspace host fits when live checks establish stable seat identity, readiness, prompt delivery, and managed teardown.
Its scope excludes general-purpose issue hosting, a terminal multiplexer, and independent CI or release infrastructure.
The project keeps runtime receipts local and uses configured integrations for deliberate sharing.
Changes to coordination and verification get checks that demonstrate the failure and the corrected behavior, with live receipts for claims about live operation.

A change aligns when it makes scoped agent work easier to recover, verify, or integrate while preserving exact-tree evidence and the maintainer's authority.
A change should be resisted when it broadens agent discretion without a bounded authority, advances work on inferred evidence, or takes ownership of a neighboring system that already supplies the necessary capability.
