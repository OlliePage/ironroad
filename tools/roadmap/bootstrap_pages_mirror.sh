#!/usr/bin/env bash
# One-time bootstrap of the public GitHub Pages mirror for the roadmap page.
# Run by Ollie from inside the ironroad checkout, after the branch that adds
# meta.pagesRepo to docs/roadmap/tech-tree.json has merged to master:
#
#     bash tools/roadmap/bootstrap_pages_mirror.sh
#
# It creates the public repo named in meta.pagesRepo, publishes master's built
# page to it, switches Pages on for that repo, adds a deploy key so the Roadmap
# workflow can publish from CI, and waits for the first Pages build.
# Idempotent: every step skips what already exists.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
graph="$root/docs/roadmap/tech-tree.json"
repo=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['meta']['pagesRepo'])" "$graph")
owner=${repo%%/*}; name=${repo##*/}
site="https://$(echo "$owner" | tr 'A-Z' 'a-z').github.io/$name/"

# The agent sessions on this Mac carry a GH_TOKEN for another account; gh must
# use the OlliePage keyring login instead.
unset GH_TOKEN
gh auth status >/dev/null

echo "1/5 public mirror repo $repo"
if gh repo view "$repo" >/dev/null 2>&1; then
  echo "    exists"
else
  gh repo create "$repo" --public --description "" >/dev/null
  echo "    created"
fi

echo "2/5 publish master's built page"
bash "$root/tools/roadmap/publish_pages.sh"

echo "3/5 GitHub Pages from main:/"
if gh api "repos/$repo/pages" >/dev/null 2>&1; then
  echo "    already enabled"
else
  gh api -X POST "repos/$repo/pages" -H "Accept: application/vnd.github+json" \
    --input - <<< '{"source":{"branch":"main","path":"/"},"build_type":"legacy"}' >/dev/null
  echo "    enabled"
fi

echo "4/5 deploy key so the Roadmap workflow can publish from CI"
if gh secret list --repo "$owner/ironroad" 2>/dev/null | grep -q '^ROADMAP_PAGES_DEPLOY_KEY'; then
  echo "    secret already set"
else
  key=$(mktemp -u)
  ssh-keygen -q -t ed25519 -N "" -C "ironroad roadmap pages deploy key" -f "$key"
  gh repo deploy-key add "$key.pub" --repo "$repo" --title "ironroad roadmap publish" --allow-write >/dev/null
  gh secret set ROADMAP_PAGES_DEPLOY_KEY --repo "$owner/ironroad" < "$key"
  rm -f "$key" "$key.pub"
  echo "    deploy key added to $repo, private half stored as an Actions secret on $owner/ironroad"
fi

echo "5/5 waiting for the first Pages build"
for _ in $(seq 1 30); do
  status=$(gh api "repos/$repo/pages/builds/latest" --jq .status 2>/dev/null || echo pending)
  [ "$status" = "built" ] && break
  sleep 6
done
echo "    build status: ${status:-unknown}"
echo
echo "Page: $site"
echo "Check it, then release the node: python3 tools/roadmap/claim.py qa-roadmap-pages --release live --evidence $site"
