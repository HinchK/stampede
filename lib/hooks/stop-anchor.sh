#!/usr/bin/env bash
# lib/hooks/stop-anchor.sh — Claude Code `Stop` hook for isolated worker seats
# (prior-art §8 item 5). The completion protocol is one anchored line,
# ARCH DONE #<ticket> <sha>; a standing brief only *asks* for it. This hook
# makes the harness ask again: when the worktree HEAD carries commits the
# supervisor cannot know about, exit 2 blocks the turn end and feeds the
# reminder back to the agent. It never loops (stop_hook_active) and never
# fails a turn on its own errors (every probe failure exits 0).
in=$(cat)
[[ "$(jq -r '.stop_hook_active // false' <<<"$in" 2>/dev/null)" == true ]] && exit 0
cd "$(jq -r '.cwd // "."' <<<"$in" 2>/dev/null)" 2>/dev/null || exit 0
head=$(git rev-parse HEAD 2>/dev/null) || exit 0
root=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
root="${root%/.git}"
base=$(git -C "$root" rev-parse HEAD 2>/dev/null) || exit 0
# Nothing new on this seat, or the supervisor already holds a verdict for HEAD.
git merge-base --is-ancestor "$head" "$base" 2>/dev/null && exit 0
# A seat fast-forwarded to an integration tip (dispatch_sync_worker) sits on
# arbiter merges that no verdict names — already-known work, never "new".
while IFS= read -r ref; do
  git merge-base --is-ancestor "$head" "$ref" 2>/dev/null && exit 0
done < <(git -C "$root" for-each-ref --format='%(refname)' 'refs/heads/swarm/*/integration' 2>/dev/null)
jq -e -s --arg h "$head" 'any(.[]; (.sha // "") as $s | ($s | length) >= 7 and ($h | startswith($s)))' \
  "$root/.herdr-swarm/session-verdicts.jsonl" >/dev/null 2>&1 && exit 0
# Announced this session: the anchor is in the hook input (last_assistant_message
# on harnesses that send it) or the transcript.
pat="ARCH DONE #[A-Za-z0-9_.-]+[[:space:]]+${head:0:7}"
grep -Eq "$pat" <<<"$in" && exit 0
tp=$(jq -r '.transcript_path // empty' <<<"$in" 2>/dev/null)
[[ -n "$tp" && -f "$tp" ]] && grep -Eq "$pat" "$tp" && exit 0
# Wording must never match $pat itself, or the transcript satisfies the hook.
printf 'Stampede: worktree HEAD %s has commits the supervisor has not been told about. If the ticket is finished and committed, end with the completion anchor line: the words ARCH DONE, then #<ticket>, then the full HEAD sha. If you are blocked or asking a question, say so and stop again.\n' "${head:0:12}" >&2
exit 2
