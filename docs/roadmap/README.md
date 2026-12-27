# Roadmap

The production schematic and the tech tree that tracks it.

| File | What it is |
|---|---|
| `production-schematic.md` | The eleven areas, the nine gates, the status vocabulary and the filing rules. Read this first. |
| `tech-tree.json` | The graph: every node with its area, status, size, dependencies, evidence and, where relevant, its branch, blocker or session. **The single source of truth.** |
| `tech-tree.template.html` | The page, with a `__TECH_TREE_DATA__` placeholder. |
| `index.html` | The built standalone page GitHub Pages serves. Generated; do not hand-edit. |
| `tech-tree.html` | The same page as an Artifact fragment (no doctype/head/body). Generated; do not hand-edit. |
| `../../tools/roadmap/build_tech_tree.py` | Validates the graph and renders the page. |

## The published page

**Canonical:** https://olliepage.github.io/p-b34bad6f3a43/ — GitHub Pages, served from the public mirror repo
`OlliePage/p-b34bad6f3a43`, which holds nothing but the built page, `.nojekyll` and a `robots.txt` that keeps it
out of search engines. `ironroad` itself stays private. `tools/roadmap/publish_pages.sh` pushes
master's built page to the mirror; the merge hook in `.claude/settings.json` calls it after every
merge to master (the workflow's `publish` job is manual-only reference: hosted Actions is off by
decision, because this hobby project pays GitHub nothing). The mirror was created once with
`tools/roadmap/bootstrap_pages_mirror.sh`.

**The update log.** The published page opens with who last changed the graph, in which commit and
pull request, how long ago, and a chevron per update that unfolds a readable diff (nodes moved,
added, claimed, released, re-blocked; completion before and after). It is computed from git by
`build_tech_tree.py --history origin/master` at publish time, so the page always knows its own
latest commit; the committed `index.html` carries no history because it is built before the commit
that carries it. "Who" is read from the commits' `Co-Authored-By` trailers (the agent model) and the
`Claude-Session` trailer (a link to the session); the branch and pull request come from the merge
commit. Session display names are not in git, so the branch name stands in for them.

**Mirror:** https://claude.ai/code/artifact/83226f18-9293-408c-840b-0bdaaba66308 — a Claude artifact
snapshot, republished when convenient. Pages is the truth if they differ.

## The contract (any agent, local or cloud)

Every change to code or docs moves one node here, and the graph travels in the same commits as the
work. `CLAUDE.md` states it; the hooks enforce it; §4 of the schematic is the full text.

```sh
python3 tools/roadmap/claim.py --list ready                          # what could start now
python3 tools/roadmap/claim.py <node-id> "what you are doing"       # claim: active, on your branch
# ... build, test ...
python3 tools/roadmap/claim.py <node-id> --release branch --evidence Tests/...   # tests pass on the branch
python3 tools/roadmap/claim.py <node-id> --release merged --evidence ...        # in the PR that lands it (done: players never receive it)
python3 tools/roadmap/shipped.py --app-commit <sha> --server-commit <sha> --label "Server vN, TestFlight build N"   # after a release: merged -> live
```

## Updating the graph by hand

```sh
# 1. edit docs/roadmap/tech-tree.json (status, evidence, a new node, a session note)
# 2. validate and render both pages
python3 tools/roadmap/build_tech_tree.py
# 3. commit the JSON and both built pages, merge to master; Pages redeploys itself
git add docs/roadmap && git commit -m "Roadmap: <what moved>"
```

`python3 tools/roadmap/build_tech_tree.py --check` validates and fails if the committed
pages are stale; the push hook runs it before every `git push` and `gh pr create`. Hosted
Actions is off by decision, so nothing runs it on GitHub. The script refuses to render when the
graph has an unknown id, a cycle, a shipped node without evidence, a blocked node without
a blocker, an active node without a session, or a branch node without a branch. Fix the
finding it prints; never hand-edit a built page.

## Filing a piece of work

Find the node it moves. If none exists, add one under the area whose gate it moves,
with `depends` meaning "cannot be built until" and a one-sentence `summary` that says
what done looks like. Mark it `active` with a `session` note while you work it, and
move it to `branch`, `merged`, `done`, `dark` or `live` only when the named evidence exists.
