# Roadmap

The production schematic and the tech tree that tracks it.

| File | What it is |
|---|---|
| `production-schematic.md` | The eleven areas, the seven gates, the status vocabulary and the filing rules. Read this first. |
| `tech-tree.json` | The graph: every node with its area, status, size, dependencies, evidence and, where relevant, its branch, blocker or session. **The single source of truth.** |
| `tech-tree.template.html` | The page, with a `__TECH_TREE_DATA__` placeholder. |
| `index.html` | The built standalone page GitHub Pages serves. Generated; do not hand-edit. |
| `tech-tree.html` | The same page as an Artifact fragment (no doctype/head/body). Generated; do not hand-edit. |
| `../../tools/roadmap/build_tech_tree.py` | Validates the graph and renders the page. |

## The published page

**Canonical:** https://olliepage.github.io/ironroad/roadmap/ — GitHub Pages, served from `docs/` on `master`
(`docs/.nojekyll` turns Jekyll off; `docs/index.html` redirects to the roadmap).
Every merge to `master` that changes the built pages updates it within a minute or two.

**Mirror:** https://claude.ai/code/artifact/83226f18-9293-408c-840b-0bdaaba66308 — a
Claude artifact snapshot. Republish `tech-tree.html` there when convenient (Artifact tool,
`url:` that address); Pages is the truth if they differ.

## Updating it (any agent, local or cloud)

```sh
# 1. edit docs/roadmap/tech-tree.json (status, evidence, a new node, a session note)
# 2. validate and render both pages
python3 tools/roadmap/build_tech_tree.py
# 3. commit the JSON and both built pages, merge to master; Pages redeploys itself
git add docs/roadmap && git commit -m "Roadmap: <what moved>"
```

`python3 tools/roadmap/build_tech_tree.py --check` validates and fails if the committed
pages are stale; `.github/workflows/roadmap.yml` runs it on every push and pull request
that touches `docs/roadmap/` or `tools/roadmap/`. The script refuses to render when the
graph has an unknown id, a cycle, a shipped node without evidence, a blocked node without
a blocker, an active node without a session, or a branch node without a branch. Fix the
finding it prints; never hand-edit a built page.

## Filing a piece of work

Find the node it moves. If none exists, add one under the area whose gate it moves,
with `depends` meaning "cannot be built until" and a one-sentence `summary` that says
what done looks like. Mark it `active` with a `session` note while you work it, and
move it to `branch`, `merged` or `live` only when the named evidence exists.
