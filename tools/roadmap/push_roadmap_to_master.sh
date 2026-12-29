#!/usr/bin/env bash
# Push the roadmap, and only the roadmap, straight to master, then publish the page.
#
# Rule 5 of the roadmap contract (AGENTS.md): a claim or release must not wait for
# the pull request that carries the work, or the status page lags the truth. This
# three-way merges the graph at HEAD into origin/master in a throwaway worktree,
# checks it builds, pushes that roadmap-only commit to master, and runs
# publish_pages.sh, which builds the pages. Nothing else on the branch travels.
#
# Usage: tools/roadmap/push_roadmap_to_master.sh "what moved"
# Exit 0 when master carries the roadmap (pushed now or already there).
set -euo pipefail

root=$(git rev-parse --show-toplevel)
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export PYTHONDONTWRITEBYTECODE=1
work=$(python3 "$script_dir/storage.py" create)
previous_tmpdir=${TMPDIR:-}
export TMPDIR="$work"
cleanup() { git -C "$root" worktree remove --force "$work" 2>/dev/null || true; rm -rf "$work"; }
trap cleanup EXIT
summary=${1:-"Roadmap update"}
graph=docs/roadmap/tech-tree.json

if ! git -C "$root" diff --quiet HEAD -- "$graph"; then
  echo "push_roadmap_to_master: $graph has uncommitted changes; commit the roadmap on the branch first"; exit 2
fi
python3 "$root/tools/roadmap/build_tech_tree.py" --check >/dev/null

git -C "$root" fetch -q origin master
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)
# Populate only what building needs, never an entire project copy.
git -C "$root" worktree add -q --no-checkout --detach "$work" origin/master
git -C "$work" sparse-checkout set --no-cone \
  "/$graph" /docs/roadmap/tech-tree.template.html /tools/roadmap/build_tech_tree.py
git -C "$work" checkout -q --detach origin/master

python3 "$root/tools/roadmap/merge_graph.py" --root "$root" --branch "$branch" \
  --out "$work/$graph"
python3 "$work/tools/roadmap/build_tech_tree.py" >/dev/null
git -C "$work" add -- "$graph"
# The built pages are not kept. If master still holds them (as it did until this
# script first ran, or because an old branch brought them back), they go now.
git -C "$work" rm -q --cached --sparse --ignore-unmatch -- docs/roadmap/index.html docs/roadmap/tech-tree.html
if git -C "$work" diff --cached --quiet; then
  echo "push_roadmap_to_master: master already carries this roadmap"
else
  branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)
  git -C "$work" -c user.name="$(git -C "$root" config user.name || echo ironroad)" \
    -c user.email="$(git -C "$root" config user.email || echo roadmap@ironroad.invalid)" \
    commit -q -m "Roadmap: $summary" -m "From $branch at $(git -C "$root" rev-parse HEAD); roadmap files only (contract rule 5)."
  # This command publishes synchronously below; no duplicate hook worker.
  IRONROAD_ROADMAP_SYNC_PUBLISH=1 git -C "$work" push -q origin HEAD:master || {
    echo "push_roadmap_to_master: master did not take it. If the hook asked for docs/roadmap/index.html, the checkout" \
      "that holds this Mac's hook is out of date: pull master in $(dirname "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)"), then retry"
    exit 1
  }
  echo "push_roadmap_to_master: pushed $(git -C "$work" rev-parse --short HEAD) to master"
fi
cleanup
trap - EXIT
export TMPDIR="$previous_tmpdir"
bash "$root/tools/roadmap/publish_pages.sh"
