# Physical app updater qualification — 10 September 2026

The quiet updater is qualified at source
`2b01d409f7b8471a05a96775962a30106e0636ee`. Both physical devices report
**0.1.0 (1162.1)** after installation, and Apple accepted each separate version
acknowledgement. The `.1` suffix identifies this pre-merge candidate; ordinary
daily runs build merged master with an unsuffixed build number.

The [sanitised receipt](2026-09-10-device-updater-receipt.json) records the source,
device results and checks. The full private run is under the shared Git directory
at `ironroad-updates/runs/20260910T080624Z-9961b317/`. Its log contains installation
and installed-version queries, with **no app-launch command**. Neither app was
launched for this verification. Visible delivery/Focus presentation remains an
OS/user observation; APNs acceptance is not a claim that either notice was seen.

## Validation

- All **28 Python checks** pass: 23 updater/registration tests plus five project
  generation regressions. They cover dirty-worktree preservation, background
  lock ownership, incorrect packaged versions, test-host/credential exclusion,
  partial-device failures, incorrect install readback, pending notification retry
  and deduplication, candidate/master build-number separation, and scoped
  read-only token lookup with secret-safe failure output.
- Normal signed physical iPhone and embedded Watch products build successfully;
  the two notification extensions have matching versions and valid signatures.
  `verify-push-build-metadata.py` passes for development APNs metadata and actual
  entitlements. Source stamps match the exact candidate. No test bundles or
  `BundledWorlds.json` are present.
- Both iPhone and Watch generic **Release Simulator** compile gates pass after
  the app delegates' update-notification routing change. Logs are under
  `/tmp/ironroad-updater-verification/`, named
  `Ironroad-notification-simulator-build.log` and
  `IronroadWatch-notification-simulator-build.log`.
- The real Linux registration helper compiles from its committed C source in
  the pinned Swift 6.2.4 jammy builder. It runs as the existing `ironroad` user on
  the current Fly Machine, opens SQLite read-only and returns only the explicitly
  scoped registration. The existing two physical registrations were bound to
  this Mac's known iPhone/Watch pair. No database changes, package installs or
  Fly deployment were needed.
- The Mac-only CryptoKit/URLSession sender delivered the actual acknowledgement
  requests to sandbox APNs. Both were accepted. Device tokens, JWTs and key
  contents stayed out of logs, receipts and process arguments.

An earlier updater prototype installed build 1161 and opened the iPhone; Ollie
explicitly rejected that interruption. The final candidate removes the launch
step entirely and uses `IRONROAD_APP_UPDATE_V1` notices. Its notification delegates
allow native presentation and treat a user tap as an ordinary app opening, without
fetching or acknowledging a workout. Workout/level-up routing remains separate.

The earlier Watch tunnel timeout was transient; it was reachable for the final
installation and readback. The updater preserves per-device results when a future
connection fails, and retains pending update acknowledgements for retry.

## Day-to-day use

The local `~/Developer/fitscape/daily` link points to the managed build checkout.
Run `make -C ~/Developer/fitscape/daily update`, followed by `update-status` or
`update-check` as needed. The original development worktree and its pre-existing
uncommitted deletion were preserved. Read [the operating guide](app-updates.md)
for the local push mapping, credentials, cache and device requirements.

Ollie's subsequent layout correction moved this shortcut inside the project and
the updater development checkout to `.claude/worktrees/device-updater/`. Both
new top-level Developer entries were removed. The relocated `update-status`
command and project reproducibility check pass, and `AGENTS.md`/`CLAUDE.md`
record the project-root-only rule identically.

This work changes neither the live v2 workout formula nor Fly release v8. The
previously saved equipment/PB calibration programme remains the next mechanics
work; version acknowledgements do not create game events or award XP.

The roadmap's GitHub Pages mirror is published through the repository helper.
The required Claude Artifact publisher is unavailable in this session, so the
separate Claude artifact preview could not be refreshed.
