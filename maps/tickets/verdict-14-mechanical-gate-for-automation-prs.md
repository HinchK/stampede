---
id: VERDICT-14
title: "A mechanical gate for automation pull requests: shell changes must be comments or usage text"
type: wayfinder:task
status: paused
assignee: arch
blocked_by: VERDICT-4
owns: .github/workflows/automation-prs.yml, scripts/pr-text-only.sh, tests/test_pr_text_only.sh
parent: maps/verdict-trust.md
---

# VERDICT-14: automation pull requests are checked by a machine

> **Paused 2026-12-09** with the [Verdict Trust](../verdict-trust.md#suspended) map. `paused` is a parked status ([ADR 0020](../../docs/adr/0020-ticket-eligibility-and-status-categories.md)): nothing dispatches it and it holds no `owns:` paths. To resume, set `status: backlog`.

## Intended Outcome

A pull request opened by an automation cannot be merged when its changes to shell files are anything but comments, usage text or console messages. The map's rule for automation pull requests gets teeth.

## Background

On 2026-12-08 the Cursor documentation-consistency automation opened twenty chained pull requests in three hours. The rule for them was adopted the same day and is to be written into `CONTRIBUTING.md` by [VERDICT-12](verdict-12-docs-remainder.md): documentation and usage text only; a change to what a command does closes the pull request.

That chain was checked by hand. Its shell changes were 50 added and 38 removed lines. 19 of them were not comments, and each was read by a person and then by an independent reviewer. One hunk, a progress message at `lib/seating.sh:247`, was outside the rule's letter and needed a recorded waiver on [VERDICT-1](verdict-1-land-the-cursor-docs-stack.md). A script would have flagged it in seconds.

What counts as text in a `*.sh` file:

- a full-line comment, or a blank line;
- text inside a here-document, from a `<<` marker to its terminator;
- the arguments of `printf`, and of the console helpers `say`, `step`, `note`, `warn`, `good`, `bad` and `ok`, when every argument is a quoted string or a variable;
- the arguments of a `--help` branch of a `case`.

Everything else is a finding, including a removed command, a line commented out and a line un-commented.

Automations are identified by the pull request's author. For the Cursor cloud agents that login is `app/cursor`. The list of automation logins lives in the workflow, not in the script.

The classifier reads `git diff <merge-base>...<head> -- '*.sh'`, the same range a reviewer reads.

Why it waits for [VERDICT-4](verdict-4-aborted-suite-is-red.md): this ticket adds a suite, and VERDICT-4 owns `tests/` until the abort sentinel is in.

## Done-Criteria

1. `scripts/pr-text-only.sh BASE_REF HEAD_REF` prints each finding as `path:line: text`, returns 1 when there is any finding, 0 when there is none, and 2 on a usage error. It reads nothing from the network. `--list-allowed` prints the classes above.
2. `tests/test_pr_text_only.sh` builds scratch diffs and asserts: a comment-only change passes; a usage string inside a here-document passes; a `step "…"` message passes; an added `if`, a removed command, a line commented out and a line un-commented each fail and name their line; a change with no shell file passes. The suite cannot skip silently (VERDICT-4's rule).
3. `.github/workflows/automation-prs.yml` runs the script on `pull_request` with `permissions: contents: read`. When the author is in the automation list and the script finds anything, the check fails. For any other author the job reports success without running the script, so that a required check never blocks a human's pull request.
4. Run once by hand against the landed Cursor chain, `git diff 519b5fa...c164083 -- '*.sh'`. The script's findings are exactly the nineteen lines a person read on 2026-12-08, including `lib/seating.sh:247`. The output is pasted into the resolution.
5. The automation paragraph of `CONTRIBUTING.md` names the check. `CONTRIBUTING.md` belongs to VERDICT-12: hand it the sentence in the resolution.
6. `make check` is green on both legs. One `[Unreleased]` bullet in `CHANGELOG.md`.

Out of scope: checking documentation changes for truth (that needs a reader); gates for human pull requests; changing the Cursor automation itself.

## Verification Step

```bash
bash scripts/pr-text-only.sh --list-allowed
bash scripts/pr-text-only.sh 519b5fa c164083; echo "rc=$?"     # the nineteen lines, then rc=1
/bin/bash tests/test_pr_text_only.sh
make check
```
