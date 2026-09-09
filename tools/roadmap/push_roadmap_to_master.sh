#!/usr/bin/env bash
# Push the roadmap, and only the roadmap, straight to master, then publish the page.
#
# Rule 5 of the roadmap contract (CLAUDE.md): a claim or release must not wait for
# the pull request that carries the work, or the status page lags the truth. This
# three-way merges the graph at HEAD into origin/master, rebuilds both pages
# in a throwaway worktree, and pushes that roadmap-only commit to
# master, and runs publish_pages.sh. Nothing else on the branch travels.
#
# Usage: tools/roadmap/push_roadmap_to_master.sh "what moved"
# Exit 0 when master carries the roadmap (pushed now or already there).
set -euo pipefail

root=$(git rev-parse --show-toplevel)
summary=${1:-"Roadmap update"}
paths=(docs/roadmap/tech-tree.json docs/roadmap/index.html docs/roadmap/tech-tree.html)

for p in "${paths[@]}"; do
  if ! git -C "$root" diff --quiet HEAD -- "$p"; then
    echo "push_roadmap_to_master: $p has uncommitted changes; commit the roadmap on the branch first"; exit 2
  fi
done
python3 "$root/tools/roadmap/build_tech_tree.py" --check >/dev/null

git -C "$root" fetch -q origin master
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)
work=$(mktemp -d)
cleanup() { git -C "$root" worktree remove --force "$work" 2>/dev/null || true; rm -rf "$work"; }
trap cleanup EXIT
git -C "$root" worktree add -q --detach "$work" origin/master

python3 "$root/tools/roadmap/merge_graph.py" --root "$root" --branch "$branch" \
  --out "$work/docs/roadmap/tech-tree.json"
python3 "$work/tools/roadmap/build_tech_tree.py" >/dev/null
git -C "$work" add -- "${paths[@]}"
if git -C "$work" diff --cached --quiet; then
  echo "push_roadmap_to_master: master already carries this roadmap"
else
  branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)
  git -C "$work" -c user.name="$(git -C "$root" config user.name || echo ironroad)" \
    -c user.email="$(git -C "$root" config user.email || echo roadmap@ironroad.invalid)" \
    commit -q -m "Roadmap: $summary" -m "From $branch at $(git -C "$root" rev-parse HEAD); roadmap files only (contract rule 5)."
  # This command publishes synchronously below; no duplicate hook worker.
  IRONROAD_ROADMAP_SYNC_PUBLISH=1 git -C "$work" push -q origin HEAD:master
  echo "push_roadmap_to_master: pushed $(git -C "$work" rev-parse --short HEAD) to master"
fi
cleanup
trap - EXIT
bash "$root/tools/roadmap/publish_pages.sh"
