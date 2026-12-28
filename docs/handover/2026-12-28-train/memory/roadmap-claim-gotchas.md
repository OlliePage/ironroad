---
name: roadmap-claim-gotchas
description: built pages left Git in PR #484; the push hook runs from the main checkout; new nodes need a path to go-prod-ready; roadmap page conflicts on rebase or merge; the Bash guard matches command text; a released node blocks further code edits
metadata:
  node_type: memory
  type: project
  originSessionId: efc3057c-19ca-41ea-ab5a-4bf4f64e2bb4
  modified: 2026-09-23T16:51:56.047Z
---

Non-obvious snags with `tools/roadmap/claim.py` and the roadmap road (first three hit 2026-09-22, wd-generator-swift; the last two 2026-09-23, PR #126):

- **Since 28 Dec 2026 (PR #484) the two built pages are not in Git.** Only `tech-tree.json` is committed; every claim.py write still builds the pages locally, ignored. Joining a branch cut earlier: merge master, then `git rm -q --cached --ignore-unmatch docs/roadmap/index.html docs/roadmap/tech-tree.html && git commit --no-edit`. Steps for a clash in the graph itself are in `docs/roadmap/README.md`. After joining master, run `build_tech_tree.py` before publishing the preview.
- The pre-push hook that every worktree uses is a link to the MAIN checkout's `tools/roadmap/git_hooks.py`. A change to the hook does nothing until `~/Developer/ironroad` is pulled (it was 1,768 commits behind until 28 Dec 2026).
- `claim.py --new ...` options consumed every following argument until PR #484 fixed the documented order; on older branches a trailing `"what you are doing"` gets eaten by `--summary`. Put the description FIRST: `claim.py "what I'm doing" --new <id> --area ... --summary "..."`.
- A new node must feed `go-prod-ready` or `build_tech_tree.py --check` fails, and `push_roadmap_to_master.sh` then exits 1 with no output (its check is piped to /dev/null). Add the new id to a downstream node's `depends`.
- After pushing the roadmap to master, rebasing the work branch can duplicate a new node in the json. Master already holds the right roadmap: `git checkout origin/master -- docs/roadmap/tech-tree.json` then continue. The same resolution works for `git merge --no-commit origin/master` before `gh pr merge` (needed when the graph itself conflicts); the push/merge guard accepts it because master's graph holds the branch's `branch` checkpoint.
- The Bash guard (`roadmap_guard.py bash`) regex-matches the raw command text for `git push` and `gh pr create|merge`, so even `grep -n "gh pr merge" tools/roadmap/roadmap_guard.py` is refused as a merge while a claim is active (2026-09-23, PR #130). Search with patterns that avoid those phrases, or use the Read tool.
- Since 2026-09-23 16:57 the shared pre-push hook (`git_hooks.py`, installed in the common git dir) refuses any push whose range changes work but not `docs/roadmap/tech-tree.json` ("this push changes work without moving the roadmap"). To push mid-task work, re-claim the node with a progress note (`claim.py <id> "progress …"` rewrites `session` and `updated`), commit the graph, push; then `push_roadmap_to_master.sh`, the HTTPS `publish_pages.sh`, and the preview republish. Batch pushes at milestones to keep the ceremony down.
- The edit guard (`roadmap_guard.py edit`) accepts only an *active* claim. Once a node is released to `branch`, review fixes to code are refused until you re-claim it (`claim.py <id> "review fixes ..."`), then release to `branch` again; each step is a claim.py write, so push the roadmap and republish the preview each time.
- Never amend or rebase a branch commit after `push_roadmap_to_master.sh` has copied it to master (2026-09-27, PR #184). The master receipt names the old SHA, so `merge_graph` falls back to the ancestry base and reports a "concurrent roadmap conflict" on your own node. To recover, `git merge --no-commit origin/master`, keep the branch's roadmap files if master only holds your own earlier claim, rebuild, commit, and retry.

- `--release ... --evidence` takes every path after ONE flag (`--evidence a b c`); repeating `--evidence` keeps only the last path (2026-09-28, PR #229). A re-claim followed by a release that leaves the graph byte-identical makes the pre-push hook refuse the push as work without a roadmap move.

[[roadmap-pages-is-authority]].

If `publish_pages.sh` fails with "Permission denied (publickey)", rerun it with `ROADMAP_PAGES_REMOTE=https://github.com/OlliePage/p-b34bad6f3a43.git` (seen on the old Mac mini; unverified on the M5).
