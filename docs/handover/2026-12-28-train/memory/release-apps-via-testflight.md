---
name: release-apps-via-testflight
description: "App releases go through TestFlight with `make update`, never `make update-phone`/`update-local`, which need Ollie's phone unlocked and nearby"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-10-02T17:04:34.546Z
---

On 2 Oct 2026 I installed the tidy-ups with `make update-phone`. The phone was locked and away, so it failed with CoreDevice error 4016, and I asked Ollie to unlock it. He said: "The whole point of distributing through TestFlight was that I didn't need to keep my phone unlocked… distributing to people across the world… that's a nonsense obstacle."

**Why:** since 1 Oct (PR for the default TestFlight update) `make` / `make update` tests the app, uploads iPhone and Watch together to App Store Connect, and waits until the build is available to the automatic internal group. Testers update from TestFlight with no cable, unlock or presence.

Run it with stdin closed (`make update < /dev/null`, e.g. from Bash in the background, writing a log with an end line). From a Terminal tab, the script tests' fake `swift` in tools/scripts/tests/test_rehearse_sqlite_migrations.py reads stdin on its `-e` path and hangs to the 20 s timeout. On 2 Oct that failed two uploads with "FAILED (errors=9)"; it is not a load problem.

**How to apply:** for any app release, run `make update` from the release checkout (`make update-check` is the read-only preflight), and watch its log for the end-of-run line. Use `make update-local` only when Ollie asks for a direct install. Never ask Ollie to unlock or connect his phone for a release. Related: [[release-from-m5-mac]], [[ship-small-and-often]].

After changing anything under `tools/scripts/`, run the whole suite as the gate does: `TMPDIR=<SSD scratch> python3 -B -m unittest discover -s tools/scripts/tests` (a /var TMPDIR gives false failures). Only another Ironroad release blocks a release.
