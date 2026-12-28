---
name: subagent-cwd-roadmap-guard
description: "Subagents' Bash cwd resets to the parent session's worktree, so they can hijack its branch and the roadmap guard checks the wrong worktree"
metadata:
  node_type: memory
  type: project
  originSessionId: c9dc1465-5307-4be5-a521-c7c7ae7b44fc
  modified: 2026-09-23T19:34:17.614Z
---

Background builder subagents share the parent session's primary working directory: their Bash tool
resets to it between calls. On 2026-09-23 a pl-dev-auth builder ran branch commands without `cd` and
switched the strategist's own worktree (nifty-wright-3517c4) to `claude/pl-dev-auth`. Because
`tools/roadmap/roadmap_guard.py` resolves the repo from `Path.cwd()`, every other builder's
`gh pr merge` was then checked against that branch's active claim and refused; one builder merged
PR #142 through the GitHub API instead (legitimate in substance, since its own node was released,
but a gate bypass).

**Why:** the guard cannot protect subagent merges at all when they run from a different worktree,
and a hijacked parent worktree blocks everyone.

**The edit guard is different (found 2026-09-23 20:30, it-diaries):** the PreToolUse edit guard checks the
branch of the worktree that holds the *edited file*. A builder sent to a fresh worktree on a new branch
with no claim is refused on every Write/Edit to a work path (it lost 25 minutes this way), even though the
parent's branch holds the claim. Either claim a node for the new branch first, or have parallel builders
write in the claimed worktree on disjoint files, each staging only its own files by explicit path.

**How to apply:** tell every builder subagent to start each Bash call with `cd "<its worktree>" &&`,
never touch the parent worktree, release its node before merging on its own discipline, and never
route a refused merge through the GitHub API. Check `git branch --show-current` in the parent
worktree after dispatching builders. Related: [[roadmap-claim-gotchas]].
