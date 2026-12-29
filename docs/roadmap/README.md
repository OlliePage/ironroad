# Roadmap

The production schematic and the tech tree that tracks it.

| File | What it is |
|---|---|
| `production-schematic.md` | The eleven areas, the nine gates, the status vocabulary and the filing rules. Read this first. |
| `tech-tree.json` | The graph: every node with its area, status, size, dependencies, evidence and, where relevant, its branch, blocker or session. **The single source of truth.** |
| `tech-tree.template.html` | The page, with a `__TECH_TREE_DATA__` placeholder. |
| `index.html` | The standalone page GitHub Pages serves. Built, ignored by Git; do not hand-edit. |
| `tech-tree.html` | The same page as an Artifact fragment (no doctype/head/body). Built, ignored by Git; do not hand-edit. |
| `../../tools/roadmap/build_tech_tree.py` | Validates the graph and renders the page. |

A fresh checkout has neither page, and joining master leaves yours behind the graph.
`python3 tools/roadmap/build_tech_tree.py` makes both; every `claim.py` write runs it.

## The published page

**Canonical:** https://olliepage.github.io/p-b34bad6f3a43/ — GitHub Pages, served from the public mirror repo
`OlliePage/p-b34bad6f3a43`, which holds nothing but the built page, `.nojekyll` and a `robots.txt` that keeps it
out of search engines. `ironroad` itself stays private. `tools/roadmap/publish_pages.sh` builds
the page from master's graph and pushes it to the mirror; the merge hook in `.claude/settings.json` calls it after every
merge to master (the workflow's `publish` job is manual-only reference: hosted Actions is off by
decision, because this hobby project pays GitHub nothing). The mirror was created once with
`tools/roadmap/bootstrap_pages_mirror.sh`.

**The update log.** The published page opens with who last changed the graph, in which commit and
pull request, how long ago, and a chevron per update that unfolds a readable diff (nodes moved,
added, claimed, released, re-blocked; completion before and after). It is computed from git by
`build_tech_tree.py --history origin/master` at publish time, so the page always knows its own
latest commit. A page built in a checkout, which is what the private page shows, takes the log and the
progress graph from the commit of master it is built on, then adds its own graph as the newest point.
Beside the percentage stand the cards finished and added in the last seven days. "Who" is read from the commits' `Co-Authored-By` trailers (the agent model) and the
`Claude-Session` trailer (a link to the session); the branch and pull request come from the merge
commit. Session display names are not in git, so the branch name stands in for them.

**Mirror:** https://claude.ai/code/artifact/83226f18-9293-408c-840b-0bdaaba66308 — a Claude artifact
snapshot, republished when convenient. Pages is the truth if they differ.

## The contract (any agent, local or cloud)

Every change to code or docs moves one node here, and the graph travels in the same commits as the
work. `AGENTS.md` states it; the hooks enforce it; §4 of the schematic is the full text.

```sh
python3 tools/roadmap/claim.py --list ready                          # what could start now
python3 tools/roadmap/claim.py <node-id> "what you are doing"       # claim: active, on your branch
# ... build, test ...
python3 tools/roadmap/claim.py <node-id> --release branch --evidence game/tests/...   # tests pass on the branch
python3 tools/roadmap/claim.py <node-id> --release merged --evidence ...        # in the PR that lands it (done: players never receive it)
python3 tools/roadmap/shipped.py --app-commit <sha> --server-commit <sha> --label "Server vN, TestFlight build N"   # after a release: merged -> live
```

## Updating the graph by hand

```sh
# 1. edit docs/roadmap/tech-tree.json (status, evidence, a new node, a session note)
# 2. validate and render both pages
python3 tools/roadmap/build_tech_tree.py
# 3. commit the JSON, merge to master; Pages redeploys itself
git add docs/roadmap/tech-tree.json && git commit -m "Roadmap: <what moved>"
```

`python3 tools/roadmap/build_tech_tree.py --check` validates without writing the
pages; the push hook builds the pushed graph before every `git push` and `gh pr create`. Hosted
Actions is off by decision, so nothing runs it on GitHub. The script refuses to render when the
graph has an unknown id, a cycle, a shipped node without evidence, a blocked node without
a blocker, an active node without a session, or a branch node without a branch. Fix the
finding it prints; never hand-edit a built page.

## When two branches move cards

Different cards join by themselves, whatever the day. The graph still clashes when both sides
changed the same card, or each added a card in the same place: `claim.py --new` puts a card after
the nearest id before it in its area, so two new cards clash only when no existing id falls between
them. Your own card counts as "the same card" if master holds an earlier copy of it, so run
`push_roadmap_to_master.sh` before joining master. When the graph clashes while you join master,
this joins it card by card, or names the one card both sides changed, which you mend by hand:

```sh
python3 tools/roadmap/merge_graph.py --root . --branch "$(git branch --show-current)" --out docs/roadmap/tech-tree.json && git add docs/roadmap/tech-tree.json
```

**Joining a branch cut before 28 December 2026.** Master no longer keeps the two built pages, so
Git reports both as deleted there and changed on the branch. Mend any other conflict, then:

```sh
git rm -q --cached --ignore-unmatch docs/roadmap/index.html docs/roadmap/tech-tree.html && git commit --no-edit
```

Until it has joined, such a branch can still push itself, but its own `push_roadmap_to_master.sh`
stops with master untouched and prints these steps. If joining has to wait, run that script from an
up-to-date checkout while standing in the old branch.

The hook every worktree uses is the one in the checkout that installed it, so each clone pulls
master there once: an older hook refuses any push without the pages.

## Filing a piece of work

Find the node it moves. If none exists, add one under the area whose gate it moves,
with `depends` meaning "cannot be built until" and a one-sentence `summary` that says
what done looks like. Mark it `active` with a `session` note while you work it, and
move it to `branch`, `merged`, `done`, `dark` or `live` only when the named evidence exists.
