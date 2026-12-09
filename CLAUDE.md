# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Bash + Python orchestrator that seats a herd of LLM agents (`looper`, `arch`, `pm`, `agy-docs`, `agy-gh`) in
[Herdr](https://herdr.dev) terminal panes and supervises their work against **any** target repository. There is no build
step and no package manifest: the deliverables are `herdr-loop-swarm.sh` (launcher), `loop-bot-herd.sh` (supervisor
daemon), and the `lib/*.sh` libraries they source.

The code that runs here drives *other* repositories. `TARGET_DIR`/`$PWD` is the repo being worked on, which is usually
not this one.

## Commands

```bash
# Aggregate entry points (the Suite Gate resolves to `make test` here — #PROFILE-MAKE)
make check                              # lint + every suite, failure-propagating
make test                              # all suites under /bin/bash (bash 3.2 is the platform floor)
make lint                              # production shell: 0 findings; tests: 0 warnings; bash -n + py_compile
# CI parity (DOG-18): `make check` IS the gate — reach for it first; ci-local only adds the pin-parity signal
scripts/ci-local.sh [--strict] [--gnu-sim] # runs make check (rc authoritative) + warns when local shellcheck != CI's pinned SC_VERSION (--strict: exit 1 on unproven parity)
# Suites — `ls tests/*.sh`. Run one with `/bin/bash tests/test_<name>.sh`.

# Lint gate — `make lint` above. Production shell is 0 findings at any severity;
# tests are 0 warnings (Makefile LINT_SH / LINT_TESTS_SH).
shellcheck bin/stampede herdr-loop-swarm.sh loop-bot-herd.sh lib/*.sh lib/*/*.sh scripts/*.sh
shellcheck --severity=warning tests/*.sh tests/helpers/*.sh
bash -n bin/stampede herdr-loop-swarm.sh loop-bot-herd.sh lib/*.sh lib/*/*.sh scripts/*.sh tests/*.sh tests/helpers/*.sh
"$(bash lib/pyenv.sh)" -m py_compile lib/telemetry.py lib/setup.py lib/attention.py lib/roles.py lib/tickets.py lib/gate_timeout.py lib/mirror_plan.py tests/lib/fake_herdr.py tests/lib/fake_herdr_app.py

# Launcher (safe, read-only subcommands first)
./herdr-loop-swarm.sh status [dir]                 # workspace, seats, profile, recent traces
./herdr-loop-swarm.sh verify [dir] [timeout_ms]    # every seat alive and brief-ready
./herdr-loop-swarm.sh up [dir] -m s                # seat-only: no task dispatch
./herdr-loop-swarm.sh down [dir] [-y] [--keep-ws]  # selective teardown (destructive)

# One-call repo state (read-only) — prefer this over ad-hoc git log/gh probe sequences (DOG-17)
scripts/repo-state.sh [dir]                        # branch, last 10 commits, merged-to-main branches, best-effort CI, dirty tree

# Worktree sweep — `up` runs this pre-seating as `--apply --force --swarm-only --slug <slug>` (SWEEP-1):
# scoped to .herdr-swarm/worktrees/ on swarm/<slug>/*, seats die only on positive evidence
# (dead pid / absent pane / merged branch), abandoned seats auto-commit into salvage/<slug>/<seat>-<ts>
scripts/worktree-sweep.sh [dir] [--apply] [--force] [--swarm-only] [--slug <slug>]   # dry-run audit by default

# Unattended batch (HEADLESS-6) — backlog and queued tickets in/out, no Herdr panes; reviewer loop off in batch mode
bin/stampede headless [dir] [--max-tickets N] [--timeout M]   # dispatch→gate→enqueue per ticket, then drain queued records; dead-letter + non-zero exit on failures

# Supervisor daemon
./loop-bot-herd.sh status          # control flags, verdict count, channel files
./loop-bot-herd.sh once            # one pass: health, verdict harvest, suite gate
./loop-bot-herd.sh watch           # poll loop
./loop-bot-herd.sh gate-on|gate-off|pause|resume|drain-on|drain-off

# Individual library entry points (each is also a CLI)
bash lib/preflight.sh              # dependency matrix before launch
bash lib/config.sh dump <slug>     # TOML → shell exports
bash lib/profile.sh ensure <dir> 0          # fail-closed profile resolution (exits 1 when unresolvable)
bash lib/profile.sh is-runnable "<test cmd>" # rejects "", none, true
bash lib/worktree.sh provision <seat> <slug> [base] [dir]   # WORKTREE_ADOPT_BRANCHES=1 to adopt a stale branch
bash lib/arbiter.sh enqueue <ticket> <seat> <sha> | enqueue-and-drain <ticket> <seat> <sha> | drain | promote [--pr] [--confirm] | grant-session [--ttl s] | revoke-session | init-ref [base] | pr-body <file>
bash lib/partition.sh check <ticket.md> [repo] | can-dispatch <ticket.md> [repo] | lease acquire|release|list|reconcile | suggest <base> <branch> [repo] | drift-check <ticket> <owns> <base> <head> [repo] | overlaps <set_a> <set_b> [repo]
bash lib/gh_sync.sh --dry-run            # ticket ↔ GitHub issue reconciliation (--apply to write)
python3 lib/telemetry.py log <session> <event> <agent> <ticket> '<json>' --trace-dir <dir>
python3 lib/telemetry.py stream <session> <trace-dir>
```

Before adding or calling anything under `lib/`, check [`docs/lib-guide.md`](docs/lib-guide.md) —
it documents every module's purpose, consumers, contract, and public functions.

No suite has a per-test filter. To exercise one function, source the lib in a scratch repo yourself (that is what the
suites do) rather than narrowing the file.

## Architecture

**Config → environment → launcher.** `swarm.config.toml` is the single source of seat truth. `lib/config.sh` parses it
with Python `tomllib` and emits `shlex.quote`d `export SEAT_*_<key>` lines that the launcher `eval`s. Slug and paths
travel as `sys.argv`, never interpolated into Python source. Adding or removing a seat should be a TOML edit only —
never hardcode a seat name in shell.

**Profile is fail-closed.** `lib/profile.sh` detects `REPO`, `TEST_CMD`, `ECOSYSTEM`, `DOCS_DIR` from the target repo
and caches them in `<target>/.herdr-swarm/profile.env`. The launcher calls `ensure_profile` with the interactive flag
on. On a terminal, a missing GitHub remote prompts for `owner/repo` or local-only (`REPO=""` and `REPO_LOCAL_ONLY=1`),
and a missing suite prompts for a command. A stored `REPO="none"` is rejected, and `test_cmd_is_runnable` rejects
`""`, `none` and `true`. Off a terminal, or when those facts stay unresolved, it returns non-zero and the launcher
aborts *before* any workspace mutation. A synthetic gate would green-light everything, which is the failure mode the
whole design exists to prevent.

**Seating order matters.** `herdr agent start` has **no `--cwd`**; an agent inherits the cwd of the pane it starts in,
and a pane's cwd is fixed at `herdr pane split --cwd`. So for an isolated seat the order is
`worktree_provision` → `split_pane` (with the worktree as cwd) → `agent start` → ledger entry. Herdr commands route by
explicit workspace-prefixed IDs (`wM:p5`); `pane split --current` resolves to the human's foreground pane and can land
in the wrong workspace — never use it in scripts.

**Two kinds of seat.** Seats without `worktree = true` run in the target repo root on its base branch. In this repo's `swarm.config.toml` the enabled ones are `looper`, `pm`, `gh`, `docs`, and `reviewer`; the telemetry stream pane runs there too. A new `stampede setup` sets `worktree = true` on every role except `looper`.
Isolated seats (`worktree = true` in TOML — in this repo `arch_1`, `arch_2`, `helper`, and disabled `pi`) get `.herdr-swarm/worktrees/<name>-<slug>` on
`swarm/<slug>/<name>-<slug>`, sharing the one object store. `<name>` is the seat table's `name` (`arch-1` for `[seats.arch_1]` in this file). More concurrent workers means another `[seats.arch_N]` table, not
new shell. Agent names are global across Herdr workspaces, so every seat is namespaced `<name>-<slug>` via `slugify()`
in `lib/common.sh` (`^[a-z][a-z0-9_-]*$`).

**Seat ledger.** `<target>/.herdr-swarm/seats.json` records each seat's pane, `worktree_dir`, `branch` and `isolated`
flag. It is what makes teardown selective: `swarm_down` closes only recorded panes, resolves the workspace by strict
physical-cwd match (never by `$HERDR_WORKSPACE_ID` alone, never by basename label), and asks before closing anything.

**Completion protocol.** Workers emit one anchored line, `ARCH DONE #<ticket> <sha>`. The supervisor harvests it,
verifies the sha exists, runs `TEST_CMD` itself, and records the outcome in `.herdr-swarm/session-verdicts.jsonl`,
deduping on `(ticket, sha)` so a RED ticket can be re-verdicted at a new sha. Only a green gate retires a ticket; a
skipped or unverifiable verdict escalates to the human and must not be reported to `looper` as done. Never accept an
agent's own claim that tests passed.

**Integration pipeline.** A green verdict is enqueued to `lib/arbiter.sh` (`.herdr-swarm/integration.jsonl`). `drain`
holds one lock and merges the **gated sha** (not the branch tip) onto `swarm/<slug>/integration` in its own detached
worktree. When `TEST_CMD` is runnable it runs the suite on the *combined* result and advances the ref with a compare-and-swap
(`update-ref <ref> <new> <expected-old>`) only if that gate passes; with `TEST_CMD` unset, `none`, or `true`, the ref advances with no suite. `stampede arbiter` refuses that case outright (`lib/cli/stampede-arbiter.sh:49-52`); only a bare `bash lib/arbiter.sh drain` reaches it. A plain `update-ref` silently loses concurrent updates; CAS rejects the
losers loudly. Conflicts are aborted and handed back to the worker — the arbiter never resolves them, never rebases a
seat branch, and never writes the base branch. `main` moves only by human `promote`: `merge --ff-only` **run inside the
root worktree**, or a PR. Moving a checked-out branch from outside its worktree leaves that checkout staging a reversal.

**Partition and leases.** `lib/partition.sh` reads a comma-separated `owns:` line from a ticket's frontmatter (the
frontmatter parser is line-based; a YAML list is marked malformed and the dispatch is refused) and refuses to co-dispatch tickets whose paths
overlap. A lease in `.herdr-swarm/leases.json` is held until the ticket **integrates**, not until its verdict is green —
releasing at green would let the next worker branch from a base missing that work.

**Libraries land before their callers.** A library can ship and be unit-tested before anything calls it
(`lib/partition.sh` is called from `loop-bot-herd.sh` and `lib/cli/stampede-headless.sh`; `lib/arbiter.sh` from `loop-bot-herd.sh`). Before assuming a behaviour is live, grep for a caller in
`herdr-loop-swarm.sh` / `loop-bot-herd.sh` — a passing suite does not mean the herd uses it.

**Briefs travel as file paths.** `briefs/*.in.md` are templates rendered with project variables into
`.herdr-swarm/briefs/` and delivered as a short path plus a nonce reply file. Piping brief text into
`herdr agent prompt` saturates the PTY and silently truncates instructions.

**Telemetry.** `lib/telemetry.py` writes JSONL events to `.herdr-swarm/traces/` and streams them as one-line ANSI
badges. A bounded launch shows them in the Logs tab `telemetry-stream` pane; a legacy unbounded install shows
them in the Ops anchor pane.

## Working conventions

- **Documents are part of the work.** Decisions become ADRs in `docs/adr/`; plans live in `maps/universal-herdr-swarm.md`
  with one file per ticket in `maps/tickets/` (frontmatter `id`/`status`/`github_issue` drives `lib/gh_sync.sh`, and
  `owns:` drives partition checking — one comma-separated line, never a YAML list);
  `STATE.md` is the resumable checkpoint; `CONTEXT.md` defines the vocabulary and its `_Avoid_` lines; PM reviews land in
  `docs/audits/`. Read `CONTEXT.md` before naming anything new.
- **Claims need receipts.** Tickets carry an explicit Verification Step, and findings quote the command output that
  proves them. Probe git semantics in a scratch repo rather than asserting them.
- **Git safety rules this repo has paid for:** never `git stash` (the stash stack is shared across worktrees — use a WIP
  commit); never `git worktree remove --force` (git's refusal on a dirty tree is the safety net); never move a branch
  that is checked out somewhere (`update-ref` succeeds silently and leaves that checkout staging a reversal); never
  push or merge to a base branch without explicit human approval.
- Changes land as conventional commits referencing the ticket, e.g. `feat: … (#P2-1)`.

## Foreign agent configs

An OpenAI Codex config (`~/.codex/config.toml`) and a Gemini CLI config (`~/.gemini/settings.json`) exist on this
machine. To pull their MCP servers, slash commands, subagents or instructions into Claude Code, reply `/import` to scan
and list what's importable, then `/import --yes=<digest>` with the digest that scan prints. If `/import` isn't available
on this surface, run `claude import` from a terminal.
