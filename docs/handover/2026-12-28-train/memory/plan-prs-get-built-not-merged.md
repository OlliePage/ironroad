---
name: plan-prs-get-built-not-merged
description: "A PR holding only a plan or design is finished by writing the code on that same branch, never merged as paper or closed"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-09-27T15:26:18.001Z
---

On 2026-09-27, triaging Ironroad's open PRs, I proposed merging #121 (activity scoring plan, no code) and #122 (skill records design, no code) as documents. Ollie: "no if theres a plan with no code, then code should be written on that same branch that fulfills the plan".

**Why:** the draft PR is the feature's tracking home; merging the plan alone closes the tracker while the capability he asked for still doesn't exist.

**How to apply:** when clearing a PR backlog, a plan-only or design-only PR gets built out on its own branch (write the implementation plan first if only a design exists), then reviewed and merged with the code. Don't offer "merge the plan" or "close it" as the default for these. Related: [[roadmap-pages-is-authority]].

Ollie (4 Oct 2026): "Branches will get lost. They have to be a PR." Open a draft PR at the first commit, have builders push after every commit, and sweep worktrees for unpushed commits and untracked deliverables before ending.
