---
name: roadmap-pages-is-authority
description: GitHub Pages tech tree is the authority; the Claude preview artifact must never differ from it — republish the Pages copy itself after every roadmap push
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-09-27T14:26:31.113Z
---

On 2026-09-27 Ollie saw the Claude preview artifact (`meta.artifactUrl`) and https://olliepage.github.io/p-b34bad6f3a43/ disagree: "they should never be out of sync, but even so the [Pages site] is the authority".

**Why:** several sessions republish the preview from their own branch builds, so it drifted from master; Pages follows master, which roadmap-only commits reach directly.

**How to apply:** after each `push_roadmap_to_master.sh` / `publish_pages.sh`, wait for Pages to serve the new master (check `meta.asOf`/node status in its `tree-data` JSON), `curl` the Pages page into the scratchpad, and publish *that file* to the artifact URL. Never publish a branch-only build to the preview. Related: [[roadmap-claim-gotchas]].

**Unresolved:** the repo CLAUDE.md (step 4) says to publish the branch's `tech-tree.html` to the preview after every claim or release, while this ruling of 27 Sep says never publish a branch-only build.

A refused publish means another session published first: compare the `tree-data` JSON, `read` the artifact afresh, republish. Never use `force`.
