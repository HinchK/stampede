# Phase 2 Architecture Specification: Git Worktree Parallel Worker Isolation

> **Status:** Draft / Accepted for Phase 2  
> **Author:** `agy-docs`  
> **Associated Decision Record:** [ADR 0006: Git Worktree Worker Isolation and Lifecycle Management](adr/0006-git-worktree-worker-isolation.md)  
> **Master Roadmap:** [Wayfinder Map: Universal Herdr Swarm](../maps/universal-herdr-swarm.md)  
> **Reference Prototype:** `loop-bot-herd-claude/herdr-loop-claude-pm.sh` (external lineage — not part of this repo)

---

## 1. Executive Summary

Milestone 1 established the foundations, profile detection, fail-closed test gating, slug namespacing, and safe workspace lifecycle for a single sequential herd. In Milestone 1, all agents operate in the root repository checkout (`$PWD`) on a single branch.

**Phase 2** evolves the swarm from sequential execution into a **concurrent, parallel worker swarm**. Using native `git worktree` isolation, multiple worker agents (`arch_1`, `docs`, parallel code sub-agents) work simultaneously on independent tasks without file collisions, branch switching conflicts, or Git lock contention.

Completed worktree branches are independently verified via the Suite Gate within their respective worktree environments. A green sha is merged onto the integration ref; the base branch moves only on a human promote.

---

## 2. System Architecture & Topology

```mermaid
flowchart TD
    Human["👤 Human Driver\n(promote --confirm or promote --pr --confirm)"] --> Looper["🔄 looper (AGY)\nBounded orchestrator"]

    subgraph RootWorkspace ["Root checkout (CWD: $PWD / base branch)"]
        Looper
        Telemetry["📊 telemetry-stream (lib/telemetry.py)\nLogs tab"]
    end

    subgraph Worktrees ["Isolated Git Worktrees (.herdr-swarm/worktrees/)"]
        subgraph WT0 ["Worktree (.herdr-swarm/worktrees/pm-kultivait)"]
            PM["🎩 pm-kultivait\nBranch: swarm/kultivait/pm-kultivait"]
        end
        subgraph WT1 ["Worktree (.herdr-swarm/worktrees/arch-1-kultivait)"]
            Arch["📐 arch-1-kultivait (OpenCode)\nBranch: swarm/kultivait/arch-1-kultivait"]
        end
        subgraph WT2 ["Worktree (.herdr-swarm/worktrees/docs-kultivait)"]
            Docs["📝 docs-kultivait (AGY)\nBranch: swarm/kultivait/docs-kultivait"]
        end
    end

    Looper -.->|Dispatch ticket| Arch
    Looper -.->|Dispatch ticket| Docs

    Arch -->|ARCH DONE #ticket sha| Sup["🔍 Supervisor (loop-bot-herd.sh)\nSuite gate in the seat worktree"]
    Docs -->|ARCH DONE #ticket sha| Sup

    Sup -->|Green verdict enqueued| Arbiter["⚖️ lib/arbiter.sh\nCAS onto swarm/kultivait/integration"]
    Arbiter -->|Human promote| Human
```

### Topology Principles:
1. **Root Anchors**: The bounded looper stays in `$PWD` on the base branch, with the agentless Logs-tab panes (telemetry-stream, supervisor, worklog, and the handoff tail, or the routing proxy when `[proxy]` is enabled). A new `stampede setup` sets `worktree = true` on every other role (`pm`, `gh`, `docs`, architect, `helper`).
2. **Worker Isolation**: Each isolated seat gets a directory under `.herdr-swarm/worktrees/<agent>` on branch `swarm/<slug>/<agent>`. `<agent>` is the namespaced name the launcher passes to `worktree_provision` (`SEAT_NAME_<key>`: the seat's configured `name`, then `-<slug>`). For `[seats.arch_1]` with `name = "arch-1"` and slug `kultivait`, that is `.herdr-swarm/worktrees/arch-1-kultivait` on `swarm/kultivait/arch-1-kultivait`. The seat key (`arch_1`, `pm`) is not the directory or the branch.
3. **Common Object Store**: All worktrees share the primary `.git/` object database. No full clones or duplicate histories are created.

---

## 3. Worktree Provisioning and Seating Protocol

Worktrees are managed by `lib/worktree.sh` `worktree_provision SEAT SLUG [BASE_REF] [TARGET_DIR]` during seating. The launcher passes the namespaced agent name as SEAT. The function creates `.herdr-swarm/worktrees/<seat>` on `swarm/<slug>/<seat>`, locks it (`git worktree lock --reason "seated: <seat>"`), and prints the path and the branch. An existing branch that still has commits not on the base is refused unless `WORKTREE_ADOPT_BRANCHES=1`. Provision does not symlink `node_modules`, set `VIRTUAL_ENV`, or copy compiler caches.

---

## 4. Task Partitioning and File Ownership Invariant

Parallel agents must never attempt to modify the same file concurrently. The Phase 2 swarm introduces **File Ownership Partitioning**:

### A. Partition Contract
A ticket declares ownership in its frontmatter as one comma-separated line. A YAML list is rejected.

```
owns: src/core/engine.py, tests/test_engine.py
```

A ticket with no `owns:` line takes an exclusive whole-repo lease.

### B. Partition Invariant Check
Before dispatch, `loop-bot-herd.sh` and `stampede headless` run `partition_check` from `lib/partition.sh`. Frontmatter is read by `lib/tickets.py record`; this check does the overlap maths:
- The candidate's `owns:` line is compared with active claims and live leases in `.herdr-swarm/leases.json`.
- A path collision returns blocked (`rc 1`) and that dispatch does not proceed.
- No `owns:` line returns exclusive-clear (`rc 2`): the ticket runs alone.
- Worktree provisioning does not run this check. Seats are created at launch; partition runs when a ticket is handed to a worker.

---

## 5. Durable State Accounting (`seats.json`)

To preserve idempotent lifecycle management, `.herdr-swarm/seats.json` (introduced in [ADR 0004](adr/0004-safe-workspace-lifecycle-and-seat-ledger.md)) is extended with worktree and branch metadata:

```json
{
  "version": 2,
  "workspace_id": "wM",
  "seats": [
    {
      "name": "looper-kultivait",
      "kind": "agy",
      "pane": "wM:p1",
      "worktree_dir": "/path/to/target-repo",
      "branch": "main",
      "isolated": false,
      "agentless": false
    },
    {
      "name": "arch-1-kultivait",
      "kind": "opencode",
      "pane": "wM:p2",
      "worktree_dir": "/path/to/target-repo/.herdr-swarm/worktrees/arch-1-kultivait",
      "branch": "swarm/kultivait/arch-1-kultivait",
      "isolated": true,
      "agentless": false
    }
  ]
}
```

The launcher writes `version`, `workspace_id`, and those seat fields. It does not store `base_branch`, `created_at`, `task_id`, or `status` in this file.

---

## 6. Independent Suite Gate in Worktree Context

The supervisor daemon ([`loop-bot-herd.sh`](../loop-bot-herd.sh)) evaluates each worker independently within that worker's assigned worktree:

1. **Detection**: Worker emits `ARCH DONE #<ticket> <sha>`.
2. **Context Resolution**: The supervisor checks `seats.json` to find the worker's `worktree_dir`.
3. **Suite Gate Execution**: `lib/common.sh` `gate_exec` runs `TEST_CMD` in that worktree under an allowlist (`PATH`, `HOME`, `CI=true`, the gate's `TMPDIR`, and names listed in the profile's `TOOLCHAIN_VARS`).
4. **Verification Criteria**:
   - Before the suite, and again after it, `HEAD` must be the declared SHA and the tree must be pristine. Untracked files count as drift (`stale` before the run, `invalidated` if the tree moves during it).
   - The suite exit code must be `0`. A non-zero exit is `RED`, or `base_red` when the merge-base of that sha fails the suite too. There is no separate test-count check. When the suite gate is off, or `TEST_CMD` is not runnable, the suite is not run and the record is `skipped`.
5. **Logging**: The verdict is recorded in `.herdr-swarm/session-verdicts.jsonl`. The line names the seat, the sha, and the `suite` field (`green`, `RED`, `stale`, `invalidated`, `base_red`, `dead_letter`, `skipped`, `unresolvable`). A missing or wrong-branch worktree is `unresolvable` and is not gated in the root checkout. `_headless_deadletter` appends a `dead_letter` line. The inline gate writes `RED` or `invalidated` before that append; a background reap writes `dead_letter` on its own line when the ceiling replaced that result. A headless base failure does the same, so its own line is `dead_letter` rather than `base_red`.

---

## 7. Arbiter Integration and Branch Promotion Protocol

A green verdict enqueues the gated sha. `arbiter_drain` merges that sha — not the seat-branch tip — onto `refs/heads/swarm/<slug>/integration` in a detached worktree, runs the suite on the combined tree when `TEST_CMD` is runnable, and advances the ref only with compare-and-swap (`update-ref <ref> <new> <expected-old>`). The base branch is not written here.

```
[Gated sha]
      │
      ▼  enqueue, then drain
[Merge sha onto swarm/<slug>/integration and gate the combined tree]
      │
      ┌──────┴──────────┐
      │                 │
(Gate passes, CAS)  (Conflict or RED)
      │                 │
      ▼                 ▼
[Integration ref    [That record is resolved;
 advances]           the ref stays. A conflict
                     goes back to the worker]
```

### Arbiter Rules:
1. **Integration ref**: drain does not fast-forward or squash the seat branch into the base branch, and it does not rebase. A conflict is aborted and recorded. When `TEST_CMD` is unset, `none`, or `true`, the ref advances with no suite.
2. **Pull request**: `promote --pr` needs the same human gate as a local promote (`--confirm`, `PROMOTE_CONFIRM=1`, or a valid session grant). It then pushes `swarm/<slug>/integration` and runs `gh pr create --base "$BASE_BRANCH" --head "swarm/<slug>/integration"`.
3. **Base branch**: `promote --confirm`, `PROMOTE_CONFIRM=1`, or a valid session grant fast-forwards the integration ref into the base branch inside the root checkout (`merge --ff-only`). The grant does not push the base branch. Pushing the base branch or tags stays a separate human act.

---

## 8. Safe Teardown and Garbage Collection (`swarm_down`)

Teardown must be cleanly separated between disposable worktrees and permanent Git history:

1. **Pane Retirement**: Herdr closes the worker's pane.
2. **Worktree Removal**: `worktree_prune` unlocks the seat worktree, runs `worktree_salvage` (reason `prune at down`), and only then `git worktree remove --force`. Salvage refuses while git-ignored files are present and leaves that worktree in place. When the salvage commit exists, it is also marked with `swarm/<slug>/<seat>-checkpoint-<timestamp>`.
3. **Branch Preservation**:
   - The seat branch `swarm/<slug>/<seat>` is **retained**.
   - Commits that were not yet integrated stay on that branch. The checkpoint ref names the salvage commit when one was made.
4. **Root Safety**: The root directory (`$TARGET_DIR`) is protected by explicit path assertion and is never targeted by `worktree remove`.

---

## 9. Phased Implementation Roadmap

| Milestone | Deliverable | Primary Assets | Done-Criteria |
|---|---|---|---|
| **Phase 2.1** | Worktree Lifecycle Engine | `lib/worktree.sh` | Clean creation, lock, and salvage-before-remove. Provision does not bootstrap dependencies. The force flag does not skip salvage. |
| **Phase 2.2** | Seat Ledger & Launcher Wiring | `herdr-loop-swarm.sh`, `lib/lifecycle.sh` | A seat's `worktree = true` provisions the worktree; persist `worktree_dir` and `branch` in `seats.json`; prune during `down`. |
| **Phase 2.3** | Task Partition Checker | `lib/partition.sh` | Validates file ownership sets; rejects overlapping write targets. |
| **Phase 2.4** | Multi-Worktree Supervisor Gate | `loop-bot-herd.sh` | Runs test runner concurrently within target worktree directories; logs per-worktree verdicts. |
| **Phase 2.5** | Arbiter PR & Merge Engine | `lib/arbiter.sh` | Compare-and-swap the gated sha onto the integration ref. A human promote fast-forwards the base branch or opens a pull request. |
