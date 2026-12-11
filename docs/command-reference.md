# Stampede command reference

`make check` / `make test` / `make lint` in `CLAUDE.md` are the aggregate entry points and the
gate. The commands below are what those targets run, plus the per-module CLIs — reach for them
only when you need one piece on its own.

## Lint gate, expanded

```bash
# Lint gate — `make lint` above. Production shell is 0 findings at any severity;
# tests are 0 warnings (Makefile LINT_SH / LINT_TESTS_SH).
shellcheck bin/stampede herdr-loop-swarm.sh loop-bot-herd.sh lib/*.sh lib/*/*.sh scripts/*.sh
shellcheck --severity=warning tests/*.sh tests/helpers/*.sh
bash -n bin/stampede herdr-loop-swarm.sh loop-bot-herd.sh lib/*.sh lib/*/*.sh scripts/*.sh tests/*.sh tests/helpers/*.sh
"$(bash lib/pyenv.sh)" -m py_compile lib/telemetry.py lib/setup.py lib/attention.py lib/roles.py lib/tickets.py lib/gate_timeout.py lib/mirror_plan.py tests/lib/fake_herdr.py tests/lib/fake_herdr_app.py
```

## Individual library entry points

```bash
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

Before adding, editing, or calling anything under `lib/`, check `docs/lib-guide.md` — it documents
every module's purpose, consumers, contract, and public functions.
