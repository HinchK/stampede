---
id: VERDICT-1
title: "Land the Cursor docs stack: one review of the cumulative diff, then merge the tip"
type: wayfinder:task
status: backlog
assignee: human
parent: maps/verdict-trust.md
---

# VERDICT-1: land the Cursor docs stack

> **Human ticket.** Merging is not delegated (`CLAUDE.md`, git safety rules). No `owns:` is declared because nothing is dispatched.

## Intended Outcome

No `cursor-review/*` pull request stays open. Every correction the stack makes is on `main`, read once as a whole, and nothing in it changes behaviour.

## Background

On 2026-12-08 the Cursor documentation-consistency automation (`app/cursor`, branches `cursor-review/*`) opened a linear stack: #206, then #208 through #217, one every seven minutes or so. Each pull request contains the heads of the ones before it; all were cut from `519b5fa`. Nothing in the repository configures the automation. It is driven from the driver's Cursor account.

What the stack already corrects, so no other ticket redoes it:

- `SECURITY.md:41-43`, "There are no releases or tags".
- `docs/lib-guide.md` contract lines for `stampede version [--check]` and `stampede quota [dir] [--json]`; the commands parse no such flags.
- `CLAUDE.md:122-124`, the claim that `lib/partition.sh` has no caller.
- Every `herdr agent send-keys … enter` instruction in the six briefs.

What to read rather than skim: its code-adjacent hunks. Usage strings and comments in `loop-bot-herd.sh` (#208, #211), `herdr-loop-swarm.sh` (#213, #215), `lib/cli/stampede-arbiter.sh`, `lib/cli/stampede-attention.sh` and `lib/partition.sh` (#206), `lib/cli/stampede-headless.sh` (#210), `lib/cli/stampede-doctor.sh` (#212), `lib/gh_sync.sh` (#208), `lib/common.sh` (#215).

The standing rule for automation pull requests, adopted with this map: documentation and usage text only. A change to what a command does is a reason to close that pull request.

CI: the macOS leg of #206, #208 and #211 was cancelled with the annotation "The job was not acquired by Runner of type hosted even after multiple attempts". That is GitHub's hosted capacity, not this repository's configuration. #215's macOS run covers the stack up to #215; #216 and #217 need a macOS run of their own.

## Done-Criteria

1. The automation is paused at its source, so the stack stops growing while it is read.
2. One review of the cumulative diff, `git diff main...<tip head>`. Every hunk is documentation, a usage string or a comment. Any behaviour change is split into its own pull request, or the stack member is closed with a line saying why.
3. Both CI legs have run and are green on the tip. A macOS leg cancelled as "not acquired" is re-run until it runs. If it never does, the resolution says so; it is not waved through.
4. The tip is merged. The other members close on their own, because their heads are ancestors of the tip. If one stays open, it is closed by hand.
5. After the merge, `main` is green on both legs and no `cursor-review/*` branch has an open pull request.

## Verification Step

```bash
gh pr list --state open --json number,headRefName --jq '.[] | select(.headRefName | startswith("cursor-review/")) | .number'   # expect no output
gh run list --branch main -L 1 --json headSha,status,conclusion --jq '.[]'                                                      # completed, success
```

Record the merged pull request and the merge commit in this ticket's resolution, then tick the map.
