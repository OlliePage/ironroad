#!/usr/bin/env bash
# Finish roadmap node `pr-presession-best` on the Mac, with no prompts.
#
# Run it from anywhere inside an Ironroad checkout, without checking the
# branch out first:
#
#   git fetch origin claude/pr-presession-best && \
#     bash <(git show origin/claude/pr-presession-best:scripts/finish-pr-presession-best.sh)
#
# What it does, in order, stopping at the first failure:
#   1. Picks storage the way the roadmap tools do (`tools/roadmap/storage.py`:
#      the approved SSD, or IRONROAD_ROADMAP_SCRATCH_ROOT on the laptop) and
#      never falls back to internal storage.
#   2. Puts the branch in its own worktree there, so your current checkout
#      and its uncommitted work are not touched.
#   3. Runs ./scripts/test.sh with the Swift build and package cache inside
#      that storage, and keeps the full log.
#   4. Only if every test passes: releases the node to `branch` with the new
#      test file as evidence, commits the graph and both pages, pushes the
#      branch, and pushes the roadmap-only commit to master.
#
# It never merges, deploys or re-scores anything. The Claude session watching
# PR #291 republishes the live roadmap preview when the push arrives.
# Written for the bash 3.2 that ships with macOS.
set -euo pipefail

node=pr-presession-best
branch=claude/pr-presession-best
evidence=Tests/IronroadCoreTests/LiftingXPPreSessionBestTests.swift

say() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }

repo=$(git rev-parse --show-toplevel 2>/dev/null) || fail "run this from inside your Ironroad checkout"
[ -f "$repo/tools/roadmap/claim.py" ] || fail "$repo is not an Ironroad checkout"
command -v swift >/dev/null || fail "swift is not installed on this machine"

say "Choosing storage"
roadmap_scratch=$(python3 "$repo/tools/roadmap/storage.py") \
    || fail "no approved storage (on the laptop, export IRONROAD_ROADMAP_SCRATCH_ROOT=/an/absolute/local/folder first)"
if [ -n "${IRONROAD_ROADMAP_SCRATCH_ROOT:-}" ]; then
    # Laptop: everything sits beside the roadmap scratch, on local storage.
    base=$(dirname "$roadmap_scratch")
    work_root="$base/$node"
    worktree="$work_root/worktree"
else
    # SSD machine: storage.py has verified the drive. Scratch and worktree go
    # where CLAUDE.md puts them, under MacOffload/Development.
    scratch_parent=$(dirname "$roadmap_scratch")          # .../Scratch/ironroad
    development=$(dirname "$(dirname "$scratch_parent")") # .../Development
    work_root="$scratch_parent/$node"
    worktree="$development/Worktrees/ironroad/$node"
fi
mkdir -p "$work_root"
log="$work_root/test-$(date +%Y%m%d-%H%M%S).log"
echo "build and log: $work_root"
echo "worktree:      $worktree"
df -h "$work_root" | tail -1

say "Fetching the branch"
git -C "$repo" fetch origin "$branch"
existing=$(git -C "$repo" worktree list --porcelain | awk -v ref="refs/heads/$branch" '
    /^worktree / { path = substr($0, 10) } $0 == "branch " ref { print path }')
if [ -n "$existing" ] && [ "$existing" != "$worktree" ]; then
    # The branch is already checked out somewhere (perhaps your main
    # checkout); Git allows one checkout per branch, so use that one.
    worktree=$existing
    echo "using the existing checkout of $branch at $worktree"
fi
if [ -d "$worktree/.git" ] || [ -f "$worktree/.git" ]; then
    [ -z "$(git -C "$worktree" status --porcelain)" ] || fail "$worktree has uncommitted changes; look at it before running again"
    git -C "$worktree" checkout -q "$branch"
    git -C "$worktree" merge -q --ff-only "origin/$branch" || fail "the worktree's branch has diverged from origin"
else
    mkdir -p "$(dirname "$worktree")"
    if git -C "$repo" show-ref --verify -q "refs/heads/$branch"; then
        git -C "$repo" worktree add -q "$worktree" "$branch"
        git -C "$worktree" merge -q --ff-only "origin/$branch" || fail "your local $branch has diverged from origin"
    else
        git -C "$repo" worktree add -q --track -b "$branch" "$worktree" "origin/$branch"
    fi
fi
cd "$worktree"
git log --oneline -1

say "Running the test suite (this takes a while; full log at $log)"
if ! ./scripts/test.sh --scratch-path "$work_root/build" --cache-path "$work_root/cache" >"$log" 2>&1; then
    tail -40 "$log"
    fail "tests failed. Nothing was released or pushed. Paste the lines above (or the log at $log) to Claude."
fi
tail -5 "$log"

say "Releasing $node to branch"
python3 tools/roadmap/claim.py "$node" --release branch --evidence "$evidence"
git add docs/roadmap/tech-tree.json docs/roadmap/index.html docs/roadmap/tech-tree.html
git commit -q -m "Roadmap: $node released to branch: Swift suite passes"
git push -q origin "$branch"

say "Pushing the roadmap move to master"
tools/roadmap/push_roadmap_to_master.sh "$node released to branch"

say "Done"
echo "Tests passed, the node is at 'branch', and both pushes went through."
echo "Still yours to decide: re-score stored sessions or not (PR #291 description)."
echo "After the PR merges, clear the build output with:"
echo "  python3 tools/roadmap/claim.py $node --teardown   (run from another checkout)"
