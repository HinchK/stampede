---
id: VERDICT-10
title: "Every mkdir lock goes through the guarded reaper, and the OpenRouter key never appears in a command line"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-6, VERDICT-7, ELIG-2
owns: lib/partition.sh, lib/worktree.sh, lib/common.sh, lib/quota.sh, loop-bot-herd.sh, tests/test_partition.sh, tests/test_worktree.sh
parent: maps/verdict-trust.md
---

# VERDICT-10: one reaper, and no key in argv

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

A stale lock is evicted only under the flock guard, with the real holder's pid inside. The lease lock's mutual exclusion is tested for real. The OpenRouter key reaches `curl` without being visible to other processes.

## Background

Line numbers are as of `main` at `5d13d85`.

**The locks.** `lib/partition.sh:254-269` (`_lease_lock`) and `lib/worktree.sh:28-44` (`_wt_lock`) decide "stale" with a bare `kill -0` and remove with `rm -rf "$lk"`. They then stamp `$$`, which is the parent's pid whenever the caller runs inside `$(…)` (`lib/seating.sh:253`, `lib/cli/stampede-headless.sh:133`). Two dispatchers that both see a dead holder can each remove the other's fresh lock and both proceed. The slower one's write to `leases.json` is silently lost.

The guarded reaper exists. `lock_reap_stale` (`lib/common.sh:115-145`) re-reads the holder under an exclusive flock on `<lock>.reap` before removing. Its own comment (`:95-97`) names `_wt_lock` as one of the protocols it serves. `arbiter_lock` (`lib/arbiter.sh:203-222`) already uses it and stamps the real holder with `sh -c '$PPID'`. HYG-1's ticket recorded the two unguarded sites as "observed, not changed".

No test names `leases.lock`. `tests/test_partition.sh:180-200` (case 13, two dispatchers racing) still passed 10 of 10 runs with the lock functions replaced by no-ops.

**The key.** `loop-bot-herd.sh:1129` and `lib/quota.sh:99-100` pass `-H "Authorization: Bearer $key"` to `curl` as an argument. Any same-user process can read it, including the unsandboxed agent panes. It is off by default (`[proxy] enabled`). Two audit passes found it independently on 2026-12-08. No credential value was seen.

## Done-Criteria

1. `arbiter_lock` and `arbiter_unlock` move to `lib/common.sh` as `lock_acquire` and `lock_release`. The arbiter keeps one-line wrappers. `_lease_lock`, `_lease_unlock`, `_wt_lock` and `_wt_unlock` become wrappers over them, and the four bodies are deleted. Eviction goes through `lock_reap_stale`, and the holder pid is the real one.
2. `lock_release` removes the lock only when the caller is the holder, so one process cannot unlock another's lock.
3. A real exclusion test in `tests/test_partition.sh`, on the fifo and subprocess pattern of `tests/test_queue_writes.sh:74-129`: a contender holds the lease lock, a second dispatcher waits or loses, exactly one acquires. Add a dead-holder cell and a live-holder-is-left-alone cell. With the lock functions no-oped, this test fails.
4. Both `curl` calls take the header from stdin (`curl --config -`) or from a file created under `umask 077`, never from an argument. A test inspects the arguments of a stub `curl`.
5. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`. The new names in `lib/common.sh` are handed to [VERDICT-12](verdict-12-docs-remainder.md) in the resolution, for `docs/lib-guide.md`.

Out of scope: the lease record format; `lease_reconcile` at startup (the ADR 0012 amendment is VERDICT-12's); any other credential.

## Verification Step

```bash
grep -n 'rm -rf "\$lk"' lib/partition.sh lib/worktree.sh            # expect no output
grep -n 'lock_reap_stale\|lock_acquire' lib/partition.sh lib/worktree.sh | head
grep -n 'Authorization: Bearer' loop-bot-herd.sh lib/quota.sh       # only inside a stdin or file payload, never an argument
/bin/bash tests/test_partition.sh && /bin/bash tests/test_worktree.sh
make check
```
