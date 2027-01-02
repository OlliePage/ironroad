#!/usr/bin/env bash
# Publish the roadmap page to the public GitHub Pages mirror.
#
# The ironroad repository is private and the plan does not allow Pages on it, so
# the page is served from a separate PUBLIC repository holding nothing but the
# built page. Its name is deliberately random and the page carries
# <meta name="robots" content="noindex">; obscurity, not secrecy.
#
# Reads meta.pagesRepo (owner/name) from docs/roadmap/tech-tree.json. Renders the
# page from master as it stands on origin (after a fetch), never from the working
# tree, and with the update log computed from git at publish time, so the page
# always knows its own latest commit. The same history-bearing fragment is left
# under validated roadmap scratch preview/ for the Claude artifact mirror.
#
# Locally: pushes over SSH with the developer's key.
# In CI:   set ROADMAP_PAGES_DEPLOY_KEY (the deploy key's private half).
# Cloud:   set ROADMAP_PAGES_REMOTE to the mirror's HTTPS URL when the session's
#          git proxy holds the credential (a Claude session that attached the
#          mirror repository with add_repo); SSH is not available there.
# Exit 0 when published or already current; non-zero otherwise, with the reason.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export PYTHONDONTWRITEBYTECODE=1
# Validate storage before any temporary copy; settings affect this process only.
scratch=$(python3 "$script_dir/storage.py")
work=$(python3 "$script_dir/storage.py" create)
export TMPDIR="$work"
trap 'rm -rf "$work"' EXIT
export GIT_TERMINAL_PROMPT=0
# Never publish a stale tracking ref, or fall back to an unmerged HEAD.
git -C "$root" fetch -q origin refs/heads/master:refs/remotes/origin/master
src_ref=$(git -C "$root" rev-parse --verify refs/remotes/origin/master)
sha=$(git -C "$root" rev-parse --short "$src_ref")

# Render from the published ref, not the working tree: extract the graph, the
# template and the builder as they are at $src_ref, then build with history.
mkdir -p "$work/src" "$work/site"
git -C "$root" archive "$src_ref" docs/roadmap/tech-tree.json docs/roadmap/tech-tree.template.html tools/roadmap/build_tech_tree.py \
    docs/product/2026-12-22-privacy-policy.md tools/roadmap/build_privacy_page.py \
  | tar -x -C "$work/src"
repo=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['meta'].get('pagesRepo',''))" "$work/src/docs/roadmap/tech-tree.json")
if [ -z "$repo" ]; then
  echo "publish_pages: verified master's meta.pagesRepo is not set"; exit 2
fi
python3 "$work/src/tools/roadmap/build_tech_tree.py" --root "$root" --history "$src_ref" --out "$work/site" >/dev/null
cp "$work/site/index.html" "$work/index.html"
# The app links to the privacy policy here, so a policy that cannot be made stops the lot.
python3 "$work/src/tools/roadmap/build_privacy_page.py" --root "$work/src" --out "$work" >/dev/null
preview="$scratch/preview/$src_ref"
mkdir -p "$preview" && cp "$work/site/tech-tree.html" "$preview/tech-tree.html"
echo "publish_pages: artifact preview at $preview/tech-tree.html"
touch "$work/.nojekyll"
printf 'User-agent: *\nDisallow: /\n' > "$work/robots.txt"

remote="${ROADMAP_PAGES_REMOTE:-git@github.com:${repo}.git}"
export GIT_TERMINAL_PROMPT=0
if [ -n "${ROADMAP_PAGES_DEPLOY_KEY:-}" ]; then
  keyfile="$work/deploy_key"
  printf '%s\n' "$ROADMAP_PAGES_DEPLOY_KEY" > "$keyfile"
  chmod 600 "$keyfile"
  export GIT_SSH_COMMAND="ssh -i $keyfile -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
fi

mirror="$work/mirror"
if ! git clone -q --depth 1 "$remote" "$mirror" 2>"$work/clone.err"; then
  # An empty repository cannot be cloned shallowly; start one.
  if grep -qiE 'empty repository|warning: You appear to have cloned an empty' "$work/clone.err" || git clone -q "$remote" "$mirror" 2>/dev/null; then
    [ -d "$mirror/.git" ] || { git init -q "$mirror"; git -C "$mirror" remote add origin "$remote"; }
  else
    echo "publish_pages: cannot reach $remote"; cat "$work/clone.err"; exit 3
  fi
fi
git -C "$mirror" checkout -q -B main 2>/dev/null || true
cp "$work/index.html" "$work/privacy.html" "$work/.nojekyll" "$work/robots.txt" "$mirror/"
# Public, machine-readable freshness proof; contains no source or credentials.
python3 -c 'import json,sys; from pathlib import Path; Path(sys.argv[1]).write_text(json.dumps({"sourceCommit": sys.argv[2], "sourceRef": "refs/heads/master"}) + "\n")' "$mirror/source.json" "$src_ref"
git -C "$mirror" add -A
if git -C "$mirror" diff --cached --quiet; then
  echo "publish_pages: mirror already at ironroad $sha"; exit 0
fi
git -C "$mirror" -c user.name="ironroad roadmap" -c user.email="roadmap@ironroad.invalid" \
  commit -q -m "Roadmap page from ironroad master $sha"
# A later source push during this render must not publish an older page.
latest=$(git -C "$root" ls-remote origin refs/heads/master | cut -f1)
if [ "$latest" != "$src_ref" ]; then
  echo "publish_pages: master advanced while rendering; retry publication"; exit 4
fi
git -C "$mirror" push -q -u origin main
echo "publish_pages: published ironroad $sha to https://github.com/$repo (Pages: https://$(echo "$repo" | cut -d/ -f1 | tr 'A-Z' 'a-z').github.io/$(echo "$repo" | cut -d/ -f2)/)"
