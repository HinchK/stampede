---
id: VERDICT-4
title: "A suite that aborts is red: a completion sentinel in every EXIT trap, assertions that can fail, timeout as a declared prerequisite"
type: wayfinder:defect
status: paused
assignee: arch
blocked_by: VERDICT-2
owns: tests/, CONTRIBUTING.md, lib/preflight.sh
parent: maps/verdict-trust.md
---

# VERDICT-4: an aborted suite is red

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

On the bash 3.2 floor, a suite that dies before its summary exits non-zero and `make test` says so. No assertion can pass by staying silent. A missing `timeout(1)` is a stated failure, not a skipped section.

## Background

Line numbers are as of `main` at `5d13d85`.

**The exit status.** `tests/test_arbiter.sh:7,27` is the common shape: `set -euo pipefail` and `trap cleanup EXIT`. Under `/bin/bash` 3.2.57 a shell error (an unbound variable under `set -u`, a failed `source`) runs the trap, and the trap's successful `rm -rf` becomes the script's exit status. Reproduced on 2026-12-08, three ways:

- a six-line script dies on an unbound variable and exits 0; bash 5 exits 1 on the same file;
- `tests/test_arbiter.sh` with `echo "$NOPE"` planted right after its trap exits 0, with 22 of 165 assertions run;
- `make test TESTS=tests/test_arbiter.sh` prints `OK` and `All suites green (1)`.

So the Ubuntu leg catches such a death and the macOS leg does not. 34 of 39 suites have an EXIT trap. `tests/test_headless.sh:17-20` documents the quirk and preserves `$?`, which does not help: the trap sees `rc=0`.

**Assertions that cannot fail.** `tests/test_worktree.sh:302-303` and `:328-330` read `[[ … ]] && ok "…"` with no `|| bad`. Mutation runs on 2026-12-08: flattening the nested paths in a salvage, or resetting an adopted branch to its base, left the suite at "79 passed, 0 failed". They are the only content checks on salvage and on branch adoption. 114 lines across the suites have this shape on one line; most are links in multi-line chains that do end in `|| bad`.

**`timeout(1)`.** `tests/test_cli.sh:130-133` symlinks the binary only if it is present. Seven sections (`:183` and following) then skip, and only one prints a skip note. With both binaries hidden the suite prints "38 passed, 0 failed" instead of 79. Those sections are the only end-to-end runs of `bin/stampede headless`. `CONTRIBUTING.md:18-25` does not list `timeout(1)`.

**A flaky test.** `tests/test_arbiter.sh:584-600` starts a drain with `TEST_CMD="sleep 5"`, waits up to five seconds for the lock, then `kill -9`s the drain's pid only. The gate child it started survives, and can still be running when `arbiter_enqueue_and_drain` recovers the lock. On 2026-12-08 the assertion at `:600` ("wanted integrated, got integration_red") failed once on Ubuntu and passed on the re-run.

Why this ticket is first: every other ticket on the map is verified by `make check`.

## Done-Criteria

1. One helper in `tests/helpers/`, named to match its neighbours, is used by every suite that has an EXIT trap: a flag set to 0 at the top, set to 1 as the last statement after the final `(( FAIL == 0 ))`, and a trap that exits 1 with "suite ABORTED before its summary" unless the flag is 1. A normal run keeps its exit status.
2. Seeded pair for (1): a planted unbound variable in a scratch copy of one suite makes `/bin/bash` 3.2 exit non-zero, and `make test` names the suite. Use `tests/helpers/seed.sh` (`with_seeded_defect`) the way the existing pairs do.
3. Every `[[ … ]] && ok "…"` line that has no failure branch gets one, starting with the two proven sites. The resolution lists any line left as it is and why.
4. `tests/test_cli.sh` fails once, with the remedy, when neither `timeout` nor `gtimeout` resolves. `tests/test_async_gate.sh` does the same before its headless section, instead of failing later under a misleading label. `CONTRIBUTING.md` lists `timeout(1)` as a prerequisite, and `lib/preflight.sh` gains a `timeout` row. The eight suites that print `SKIP` and exit 0 without `jq` or a `tomllib` Python do the same.
5. `tests/test_arbiter.sh:584-600` ends the drain's whole process group, gate child included, before the recovering drain runs. A seeded pair shows the old shape losing the race.
6. `make check` is green on both CI legs under `/bin/bash`, and the macOS leg has actually run.
7. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: a per-suite bound in the `Makefile`; a parallel `make test`; any production change except the `lib/preflight.sh` row.

## Verification Step

Run in a scratch copy of the tree, never in the seat's own checkout of record:

```bash
sed -i '' '28i\
echo "$NOPE_UNBOUND_VAR_XYZ"
' tests/test_arbiter.sh && /bin/bash tests/test_arbiter.sh; echo "rc=$?"     # expect rc=1
grep -nE '&& ok ' tests/*.sh | grep -vE '\|\| *bad' | wc -l                      # the resolution lists what remains
# hide timeout and gtimeout the way tests/test_cli.sh builds its scratch PATH, then:
/bin/bash tests/test_cli.sh; echo "rc=$?"                                         # expect rc=1 and the remedy
make check
```

## State at suspension

Recorded 2026-12-09 when the [map](../verdict-trust.md#suspended) was suspended.

- **Work done.** Branch `verdict-4/aborted-suite-is-red`, tip `1e5b01c`, pushed to origin on `main` at `4d93758`. No pull request is open and nothing is merged. Four commits:
  - `eb35269`: a live HANDOFF block.
  - `8c1d7b5`: the completion-sentinel helper and `tests/test_suite_sentinel.sh`; fail branches on five `&& ok` lines in `tests/test_worktree.sh`; missing `timeout`, `jq` and `tomllib` now fail with a remedy instead of skipping; a `CONTRIBUTING.md` note.
  - `0131154`: the arbiter's killed drain now kills its whole process tree, with a seeded-regression pair and the changelog bullet.
  - `1e5b01c`: HANDOFF records the suspension and what was verified.
- **Verified.** Each suite run on its own: `tests/test_arbiter.sh` 182 of 182 on three runs in a row, `tests/test_suite_sentinel.sh` 10 of 10, lint clean.
- **Not verified.** The full `make check` was stopped at the suspension and has not run on this branch. CI has not run either.
- **Not done.** Check the ticket's Done-Criteria against the branch before treating it as finished: it was stopped mid-ticket.
- **To resume.** Rebase onto `main`, run the full `make check`, finish any unticked Done-Criteria, open the pull request.

