# Roadmap

The production schematic and the tech tree that tracks it.

| File | What it is |
|---|---|
| `production-schematic.md` | The eleven areas, the seven gates, the status vocabulary and the filing rules. Read this first. |
| `tech-tree.json` | The graph: every node with its area, status, size, dependencies, evidence and, where relevant, its branch, blocker or session. **The single source of truth.** |
| `tech-tree.template.html` | The page, with a `__TECH_TREE_DATA__` placeholder. |
| `tech-tree.html` | The built page. Generated; do not hand-edit. Committed so it can be republished without Python. |
| `../../tools/roadmap/build_tech_tree.py` | Validates the graph and renders the page. |

## The published page

https://claude.ai/code/artifact/83226f18-9293-408c-840b-0bdaaba66308

Republish `tech-tree.html` to that URL after every rebuild so every session reads the same map. From another session pass it as `url` to the Artifact tool; without it a publish creates a second, separate page.

## Updating it

```sh
# 1. edit docs/roadmap/tech-tree.json (status, evidence, a new node, a session note)
# 2. validate and render
python3 tools/roadmap/build_tech_tree.py
# 3. republish docs/roadmap/tech-tree.html to the URL above (Artifact tool, url: <that URL>)
# 4. commit both files
```

The script refuses to render when the graph has an unknown id, a cycle, a shipped
node without evidence, a blocked node without a blocker, an active node without a
session, or a branch node without a branch. Fix the finding it prints; do not edit
the built page.

## Filing a piece of work

Find the node it moves. If none exists, add one under the area whose gate it moves,
with `depends` meaning "cannot be built until" and a one-sentence `summary` that says
what done looks like. Mark it `active` with a `session` note while you work it, and
move it to `branch`, `merged` or `live` only when the named evidence exists.
