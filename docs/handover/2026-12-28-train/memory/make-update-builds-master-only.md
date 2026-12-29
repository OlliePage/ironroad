---
name: make-update-builds-master-only
description: "Iron Road `make update` builds origin/master only; merge first, then release"
metadata:
  node_type: memory
  type: project
  originSessionId: 59f2985a-2a73-4d74-8e34-fa5c3fa9236d
  modified: 2026-10-14T08:59:23.654Z
---

`make update` (TestFlight, `tools/scripts/prepare_testflight.py`) fetches and builds `origin/master`, whatever branch you run it from, and has no option to change that. On 14 Oct 2026 an unmerged fix was missing from the build.

`--revision <40-character SHA>` exists only in `tools/scripts/update_apps.py` (`make update-local`, direct device install), for developer verification.

The release gate runs `tools/scripts/test.sh`, not the app-target tests in `app/tests/`. So run the focused `xcodebuild test -only-testing:` tests on a private simulator, merge, then `make update < /dev/null` and record the receipt on the PR. This is the exception to releasing from the branch head.
