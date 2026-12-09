---
id: VERDICT-1
title: "Land the Cursor docs stack: one review of the cumulative diff, then merge the tip"
type: wayfinder:task
status: resolved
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
4. The stack lands on `main` through one merge. The stack's pull requests are chained branch to branch (each one's base is the previous one's branch), so only a pull request retargeted to `main` lands anything. The rest are closed by hand once their heads are in `main`. *(Corrected 2026-12-08: this criterion first said the other members would close on their own. They do not, because their bases are not `main`.)*
5. After the merge, `main` is green on both legs and no `cursor-review/*` branch has an open pull request.

## Verification Step

```bash
gh pr list --state open --json number,headRefName --jq '.[] | select(.headRefName | startswith("cursor-review/")) | .number'   # expect no output
gh run list --branch main -L 1 --json headSha,status,conclusion --jq '.[]'                                                      # completed, success
```

## Resolution (2026-12-08 and 2026-12-09)

**Landed.** The chain is on `main` as merge commit `96b2dd7`, "Merge pull request #225 from HinchK/cursor-review/documentation-consistency-4f5b", with parents `8ed3187` and `2145b1a`.

**What the mess was.** By 22:27Z the automation had opened twenty pull requests, #206 and #208 to #226, one every seven minutes. They were one linear chain of commits and also one chain of pull requests: each pull request's base was the previous one's branch, not `main`. The driver paused the automation; nothing opened or changed after 22:27Z.

**Review one, by the coordinator.** 36 files, +418 and −380, no file deleted. Of the changed shell lines (+50 and −38), 19 are not comments: usage strings (`lib/cli/stampede-arbiter.sh:7`, `lib/cli/stampede-attention.sh:6`, `lib/cli/stampede-headless.sh:37-39`, `lib/partition.sh:501`, `loop-bot-herd.sh:1485-1486`), two banners in `herdr-loop-swarm.sh`, and one progress message in `lib/seating.sh:247`. No deleted line is code, and no added line is code.

**Review two, independent and read-only.** Every changed line in all 36 files was read, and each factual claim was checked against the code at the chain's head, including all 258 relative links. No false statement. No critical issue. The verdict was "ready to merge, with fixes". The fixes were two recorded decisions (below) and eleven minor items, now on [VERDICT-12](verdict-12-docs-remainder.md).

**The gate.** `make check` on the exact tree the merge would produce, `main` at `8ed3187` merged with the chain's content: rc 0, lint clean on 77 shell files, all 39 suites green, under `/bin/bash` 3.2.57. The merge commit's tree is `828794ec2dae`, identical to the tree tested. CI on the reviewed head: both legs passed. CI on `main` at `96b2dd7` (run 48225514292): macOS 9m31s and Ubuntu 5m40s, both passed.

**How it landed, including one mistake.** The first merge attempt merged #226, the top of the chain, while its base was still #225's branch. That produced a merge inside the chain (`2145b1a`) and touched nothing on `main`. The cause was an assumption, never checked, that the pull requests targeted `main`. It was corrected by reading `baseRefName`. #225 was retargeted to `main` and merged, pinned to head `2145b1a`. The other eighteen pull requests were closed with a comment each, after verifying that every head is an ancestor of `main`. The 22 remote `cursor-review/*` branches were deleted, after verifying 21 heads as ancestors of `main` and the last one (`documentation-consistency-8c7c`) as tree-identical to the in-main commit `8361c97`.

**Decision 1, waived.** The progress message at `lib/seating.sh:247` now prints the branch with the seat name, which is what the ledger records. It is output text, not behaviour, but it is neither documentation nor usage text by the letter of the map's rule. It was waived rather than split out, because the split would rewrite thirteen commits of a chain that is otherwise documentation. Decided by the driver's delegate under the driver's delegation of 2026-12-08. To reverse it, revert that one line.

**Decision 2, accepted, with follow-ups.** Four statements were narrowed to match code the chain did not change. Each replacement is true.

- `CONTEXT.md` §14 no longer says that enqueue fails closed on a missing integration ref. The code does not. [VERDICT-9](verdict-9-bound-base-branch-and-cas-retry.md) now gives it that tooth.
- The integration paragraph of `CLAUDE.md` now says the ref advances with no suite when `TEST_CMD` is unusable. The sentence "`stampede arbiter` refuses that case outright" was added the same day, so the paragraph does not read as an invitation. Whether the library keeps that path is a question in the map's fog.
- The profile paragraph of `CLAUDE.md` now describes the interactive prompt. A staleness fix.
- `docs/worktree-swarm.md` no longer claims a non-zero test count is required. The gate counts nothing.

**After the merge.** `main` is green on both legs. One pull request is open: #207, the input to [VERDICT-2](verdict-2-land-recovered-drift-dedup-and-session.md) and [VERDICT-3](verdict-3-seat-brief-policy.md), which are now takeable.
