# scripts

## Overview
Standalone operator scripts. `worktree-sweep.sh` is also called by the launcher at `up` (`herdr-loop-swarm.sh`, as `--apply --force --swarm-only --slug <slug>`) and by `stampede worktree`.

## Interface
- `ci-local.sh [--strict] [--gnu-sim]` [scripts/ci-local.sh]: runs `make check`; `--gnu-sim` runs it in a docker/podman image (`CI_GNU_SIM_IMAGE` uses a prebuilt one); `--strict` exits 1 after a green gate unless shellcheck parity with the CI pin is proven. `-h` exits 0, other args exit 1.
- `repo-state.sh [dir]` [scripts/repo-state.sh]: read-only report: branch, last 10 commits, merged branches, CI (`gh run list -L 5`), dirty tree.
- `worktree-sweep.sh [dir] [--apply] [--force] [--swarm-only] [--slug S] [--base REF]` [scripts/worktree-sweep.sh]: dry-run audit by default. Tags: `[ROOT] [EXT] [SEAT] [UNKNOWN] [LOCKED] [MISSING] [SAFE] [DIRTY!] [DIRTY] [ABANDON] [UNMERGED]`. Base: `origin/main`, else `main`, `master`, `HEAD`.

## Invariants
- `ci-local.sh` propagates a failing gate exit code verbatim; `--strict` cannot change it
- `repo-state.sh` only reads; a missing or unauthenticated `gh` degrades the CI section and still exits 0
- `worktree-sweep.sh`: dry-run exits before any removal; the root checkout is never pruned; with `--swarm-only`, worktrees outside `.herdr-swarm/worktrees/` or off `swarm/<slug>/*` are `[EXT]` and kept even with `--apply --force`
- Seat liveness is fail-closed: unknown pane state is kept; "dead" needs a dead pid or a pane absent from `herdr pane list`
- A worktree with no ledger row is removed only if merged and clean. Salvage failure keeps the worktree. Plain `worktree remove` is used; `--force` only after salvage

## Side Effects
- `ci-local.sh`: runs `make check`; `--gnu-sim` may build an image (network) and bind-mounts the repo read-write
- `repo-state.sh`: read-only `gh` network calls
- `worktree-sweep.sh --apply`: `git worktree prune|unlock|remove`, `git branch -m` to `salvage/<slug>/<name>-<ts>`, `checkpoint/*` branches in manual `--force`; salvage commits via `lib/worktree.sh`

## Verification
- Run: `make test`
