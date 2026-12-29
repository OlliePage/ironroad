---
name: regenerate-project-script
description: Ironroad's Xcode project must be made with tools/scripts/regenerate-project.sh; plain xcodegen in a worktree breaks the release
metadata:
  type: feedback
---

After adding or moving an app file, run `tools/scripts/regenerate-project.sh`, then `--check`, before merging. Never plain `xcodegen`.

**Why:** plain `xcodegen` in a worktree writes the folder's name (`sh-fading-home`) into the project. The build and every test still pass, and `make update` then stops at `--check` after the merge (27 December 2026, PR 476).

**How to apply:** put the `--check` beside the final test run. See [[make-update-builds-master-only]].
