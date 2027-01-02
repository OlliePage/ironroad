# Release Ironroad through TestFlight

Use the CLI below to test, archive, sign and upload a new internal TestFlight
build. It waits until Apple makes that exact build available to the existing
**Internal Testing** group. It does not install on devices, deploy the backend,
change tester membership or release to the App Store.

Run `make -C tools update` (or simply `make`) from the project root. It invokes the audited
uploader below and waits for internal tester availability. `make -C tools update-foreground`
is the same TestFlight route. `make -C tools update-check` checks read-only Apple access and
the existing automatic internal group; it does not build or upload.

When the release also changes the server, run `make -C tools update-after-server` instead,
beside the server's rehearsal: it builds and tests at once, and uploads only when
the rehearsal's receipt says a server built from the same code is live. See "A
release in 20 minutes" in the [runbook](production-runbook.md). If the server is
not live after 40 minutes it stops, with the tested build kept; resume it with
`python3 tools/scripts/prepare_testflight.py upload --resume <run folder>`, and it waits
for the server again. If the server's code changed after this app was built, it says
so and stops: start again with `make -C tools update-after-server`. If the server's release is
called off, start the app's again with `make -C tools update`; the old run goes on waiting.

`make -C tools update-for-friends` is the same release as a build that may also be given to
testers from outside the team. It gives it to nobody and invites nobody: see
[A friend comes in](a-friend-comes-in.md). Every other release stays internal-only.

Use `make -C tools help` for the command summary. Direct installation remains available as
`make -C tools update-local` (also `make -C tools update-device`), `make -C tools update-phone`, and
`make -C tools update-watch`. Local progress and installed-version checks are
`make -C tools update-local-status` and `make -C tools update-local-check`. Device selection cannot
be combined with TestFlight targets. See [direct installation](app-updates.md).

The underlying entrypoint is `tools/scripts/prepare_testflight.py`, with `check-auth`,
`upload`, and `prepare` modes.

`check-auth` is read-only: it checks the configured credentials, Ironroad app and
automatic internal group, and reports the next remote build number. It does not
prove signing permission. `upload` chooses its own unused integer build number
from Apple's paginated history and retained local runs. Do not supply
`--build-number` in upload mode.

## Before starting

- Merge the intended app changes into `origin/master` and check compatibility
  with the live backend. A fresh run fetches and pins the latest merged master
  into a clean detached checkout; it does **not** release the caller's current
  branch or uncommitted edits. There is no custom source-ref option. The source
  SHA is recorded in the run receipt; the marketing version comes from that
  source. Another master merge before the fetch can therefore enter the release.
- Keep the approved external SSD connected with at least **60 GiB free**. The
  script verifies that the drive has its own UUID, listed in
  `tools/scripts/approved_ssd.py`. Builds and tests that
  other sessions run, for Ironroad or any other project, do not stop or delay a
  release (owner standard, 12 October 2026): the release uses private build,
  scratch and module-cache paths. Only another Ironroad *release* is refused, by
  the release lock (`.upload.lock` in the runs folder). Upload mode stops its own
  run below 15 GiB free. Xcode can reserve about 37 GiB for compilation cache
  even with cache flags disabled.
- Have Xcode and project tooling installed, Apple agreements accepted, and the
  existing Ironroad app (`uk.co.ollie.ironroad`, team `4YXXQUP56L`) configured with
  its private automatic internal group. The uploader validates that group; it
  does not create testers or change access.
- Use the shared Developer API key configuration described below. The key signs in
  Apple's cloud, so the Mac needs no **Apple Distribution** certificate and no
  distribution profiles: build 3607 went out that way on 23 December 2026, from a
  Mac whose Keychain holds a development certificate only. If the export stops with
  `Cloud signing permission error`, Apple has refused the key. Repair the key's
  access and resume; do not make a certificate for it.
  On 27 December 2026 Apple refused the M5 Mac mini's key this way, at the export
  of a build: it signs an archive, but may not use the distribution certificate
  that Apple keeps, nor renew a store profile. Apple does not let a key's role be
  changed, so Ollie made that Mac a new team key with the Admin role the same
  day. The refused archive then exported at once, signed for the store, and so did
  two new archives that afternoon ("Permissions for Train", below). Nothing
  has been uploaded from that Mac with it yet. A Mac set up later needs a key
  with the Admin role too.

Credentials live outside Git. The shared file
`~/.config/appstoreconnect/testflight.json` contains `key_id`, `issuer_id` and
`private_key_path`; it and the separate `.p8` file must be private (mode 600).
`ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_PATH` override those fields. Optional
`ASC_APP_ID` must match the resolved Ironroad app. Keep the key out of source,
command examples and logs. Existing configuration can be reused without shell
exports; the uploader does not generate keys or broaden their permissions.

The one-time signing bootstrap used Xcode to create a local distribution
identity, then refresh matching profiles. Organizer was cancelled before any
old build was exported or uploaded. Repeat account/profile repair only when a
signing error requires it; ordinary releases use the CLI.

## What a release proves

The printed `Upload run:` directory is under:

`MacOffload/Development/Scratch/ironroad/testflight/runs/` on whichever approved SSD
is mounted: `/Volumes/2TB_SSD_Storage` on the M5 Mac mini, `/Volumes/1TB_SSD_Storage`
on the other Mac. Each is checked against its own volume UUID before anything is written.

The exact clean source runs all script tests, the real Swift suite
(`tools/scripts/test.sh`) and the app check (`tools/scripts/app_check.py`: the iPhone and
Watch unit tests that protect a player's history or would stop a broken app, and three
journeys through the app, on simulators) beside a generic iOS
Release archive. The app check makes two simulators the first time, "Ironroad
release check" and "Ironroad release check Watch"; `IRONROAD_PHONE_SIMULATOR` and
`IRONROAD_WATCH_SIMULATOR` name others. `make -C tools app-check-full` also makes "Ironroad
release check iPad" (`IRONROAD_PAD_SIMULATOR`) and runs `IronroadPadTests` and `IronroadTrainTests` on it. Simulators hang when an app
opens a file on the 1 TB drive, so there the compiled apps go to
`~/Library/Caches/ironroad-app-check`, with 10 GiB free (15 the
first time, for the two simulators, which always go on the Mac's own disk).
`IRONROAD_APP_CHECK_BUILD` names another folder. If the
simulators themselves are broken, `upload --skip-app-check "<reason>"` leaves it
out and records why; give it again on a resume. Never use that for a failing test: "When a test
stops the app's half" in the runbook says how a second try leaves out what the first one showed. The
tests and the archive
are joined before anything is audited or exported: if the tests fail the archive is
discarded, so nothing is exported or uploaded unless the tests passed on that exact
commit. The pinned packages (`game/Package.resolved` stays authoritative) are fetched
once into a persistent download cache,
`MacOffload/Development/Cache/ironroad-release-swiftpm`, which only releases use, so
a release normally clones nothing from GitHub. Clones and DerivedData stay private to
each run. The archive and the exported app are each audited once, and the archive is
hashed once; a later process that picks up a prepared or uploaded run re-checks them
before it goes on. The phone archive embeds
Watch, complications, SkillsWidget and both notification extensions. Archive and
IPA audits require exactly six bundles, consistent versions and source stamps,
expected team/app/Keychain groups and Health purpose strings. They reject test
hosts, demo files and `BundledWorlds.json`, which previously risked carrying local
secrets, and look through every file for anything shaped like a key.
The exported IPA also requires production APNs on phone/Watch and no debugger
entitlement on any bundle.

Export and upload use `app-store-connect`, internal-only testing and unchanged
version/build numbers. The archive is re-audited before upload and its full digest
must match the receipt. Xcode may re-sign during upload: the local IPA hash is
not claimed to be the hash of Apple's uploaded bytes.

Success prints **TestFlight ready** with the version/build and Apple build ID, confirms that this app-only command leaves the server unchanged, and exits 0.
`upload-state.json` records `phase: available`, the exact Apple build ID,
`processingState: VALID` and `internalBuildState: IN_BETA_TESTING`. The API check
also requires `INTERNAL_ONLY` (`APP_STORE_ELIGIBLE` for a build for friends), cleared exempt-encryption metadata and membership
of the recorded automatic group. A successful upload command alone is not this
success condition. Processing failures, missing compliance or timeout stop the
flow; the default processing wait is 1,800 seconds.

The package tests, the app check and the archive may each take an hour, and the script
tests ten minutes, which fits a healthy Mac. On one that is running slowly,
`IRONROAD_SLOW_MAC=6 make -C tools update` gives every local step six times as long (1 to 20). It
skips no check and leaves the wait for Apple alone.

The Watch artwork is fitted by a Python with Pillow. On a Mac whose own Python lacks it, name one that has
it before the release: `export IRONROAD_WARDROBE_PYTHON=<its python3>`. On the M4 Mac mini that is
`/Volumes/1TB_SSD_Storage/MacOffload/Development/Tools/pipx/venvs/aider-chat/bin/python3`. Without it the archive
stops with "requires an existing Python with Pillow".

Once the build is available, the Mac sends the iPhone mapped in the updater's
`push-config.json` an ordinary Ironroad push: “Ironroad update ready — Version …
(…) is ready to install from TestFlight.” The Watch shows it through the phone, so
it gets no separate push. The notice follows the push environment the phone's
installation is registered with on the server; a TestFlight build registers as
production, a direct Xcode install as sandbox. It shares the direct updater's
notice ledger, so resuming an available run does not announce the same build
twice, and a failed send is retried with the same APNs identity on the next resume.
A notice failure prints “Notification failed”, is saved as `noticeError` in
`upload-state.json`, and leaves the release successful. Sending needs `fly` access
and, the first time the registration helper's source changes, Docker (Colima) to
compile it; the helper is cached by source digest after that.

## Progress and diagnostic logs

The console shows named checks, tests, archive, verification, export, upload and
Apple-processing stages. Each finishes with elapsed time; a long stage reports
activity every 20 seconds. These messages indicate activity, not a percentage or
an estimated completion time. Full commands and routine tool/signing output stay
in `upload.log`; failures show at most twelve diagnostic lines, shortened to
300 characters each, including the first detected error when the tail would
otherwise hide it.

The command prints the retained log and existing receipt paths on completion,
failure or interruption. A failure before a run directory exists says that no
run log was created and shows available tool diagnostics. Later preflight errors
also create `invocation-error.json`, without replacing the resumable upload
ledger. Timeout and interruption preserve output already received from tools.
An upload-command error explicitly proceeds to check whether Apple received the
same build; it does not submit a second upload. Notification delivery remains a
separate, non-fatal outcome after confirmed TestFlight availability.

## Resume a failed or interrupted run

Keep its directory and use the entrypoint's `upload --resume` option with the exact
`Upload run:` path. Inspect `upload.log`, `receipt.json` and `upload-state.json`
before choosing recovery. Resume accepts only a direct run directory under the
runs root of the SSD mounted on this Mac, so resume a run on the Mac that started
it. Changing a path in a receipt does not prove the source or archive identity.

| Failure point | Recovery |
| --- | --- |
| Tests or preparation | Fix the cause. Resume preserves the original clean source and reuses a passing test gate only for its exact SHA. Source changes require a fresh release. |
| Local export/signing | Repair signing access or profiles, then resume. An audited archive checkpoint is verified and re-audited, so export can retry without rebuilding. |
| Upload attempted, connection failed or processing timed out | Resume verifies the retained source, archive and IPA, then polls the recorded app/version/platform/build. It never submits another upload, even when the earlier result was uncertain. |
| On TestFlight, but the notice failed | Resume. The tidy-up has removed the source by then, so nothing is checked again: it only sends the notice. |
| Changed source or artefact | Stop and investigate the mismatch. Do not edit receipts, restamp hashes or replace the archived app. |

Native recovery still needs 60 GiB free. Once upload has been attempted,
poll-only resume needs 1 GiB and runs no native build. A fresh `upload` creates a
new build; it is not the way to recover an uncertain previous submission.

Xcode adds distribution history to the archive root `Info.plist` after upload.
Resume first checks the full digest; only after a recorded attempt may it remove
that one `Distributions` key in memory and require the reconstructed **whole
archive** to match the original digest. No payload, stored hash or file on disk
is changed. Any other metadata or executable change still fails verification.

## Local preparation and device acceptance

The same entrypoint with `prepare` (also the default without a mode) prompts for
an integer build number and produces a local audited archive/IPA only. It does
not run upload mode's additional full test gate, submit to Apple or establish
tester availability. Its receipt says `prepared` and `uploadPerformed=false`.
Choose a number greater than existing Apple uploads when preparing manually.
Organizer's **TestFlight Internal Only** upload remains a separate manual
fallback, with its own signing and Apple acceptance checks; do not mix it into
an uncertain CLI run. Internal-only builds cannot be promoted to external
TestFlight or the App Store.

Once available, install through TestFlight on iPhone and check the Watch
companion's version. Do not uninstall the existing app to switch channels.
Verify saved game/configuration data, Health permissions, widget/complication
access and WatchConnectivity. Check production push registration and actual
notifications on both devices with the apps closed. Server token routing and
Apple availability do not establish physical-device acceptance. The direct
installer remains a separate route; this guide does not authorise backend work.

## Permissions for Train

Checked on 27 December 2026, on the M5 Mac mini with Xcode 27.0. Workouts recorded in
Ironroad will need permissions that the app does not ask for today. A trial build that
held them all, version 0.1.0, build 9999, was archived, signed for the store with that
Mac's Admin key and sent to Apple's own check, `xcrun altool --validate-app`. It
answered:

> VERIFY SUCCEEDED with no errors

That check delivers nothing: no build reached TestFlight, and the branch was never
merged. A second build, the same but for `workout-processing` in the iPhone's
`UIBackgroundModes`, was refused, so the check does read these keys:

> Invalid Info.plist value. The Info.plist key UIBackgroundModes contains an invalid
> value: 'workout-processing'. (90112)

What was accepted, word for word as read back from the exported app:

| Where | Key | Value |
|---|---|---|
| iPhone | `NSSupportsLiveActivities` | `true` |
| iPhone | `UIBackgroundModes` | `remote-notification`, `location`, `bluetooth-central` |
| iPhone | `NSLocationWhenInUseUsageDescription` | Ironroad uses your location during a run to measure it and draw its map. It stays on your devices. |
| iPhone | `NSBluetoothAlwaysUsageDescription` | Ironroad joins a rower, treadmill or bike to read its distance. |
| iPhone | `NSMotionUsageDescription` | Ironroad counts your steps while you run or walk on a treadmill, to measure how far you have gone. |
| iPhone, Watch | `NSHealthUpdateUsageDescription` | Ironroad saves the workouts you record with it to Apple Health. |
| Watch | `WKBackgroundModes` | `workout-processing` |
| Watch | `UIBackgroundModes` | `remote-notification` |
| Watch | `NSLocationWhenInUseUsageDescription` | Ironroad uses your location during a run to measure it and draw its map. It stays on your devices. |

That table is the trial's. The app's Bluetooth words are in `app/project.yml`. One sentence has to be true of both uses: the Watch's
heart rate passed to an iPad, and a rowing machine that is joined.

In `app/project.yml` the Health words are the setting
`INFOPLIST_KEY_NSHealthUpdateUsageDescription`; the others go under each app's `info`
properties. The trial also had one plain Live Activity in the `IronroadSkillsWidget`
extension, in a `WidgetBundle` beside today's widget. The bundles stayed six, and
nothing needed a new entitlement or a change to the App ID.

Each key enters the real app only with the feature that uses it. `tools/scripts/verify-push-build-metadata.py`,
which `make -C tools update-local` runs on the signed apps, then expects it by itself: it compares each app with
its own `Info.plist` in the source, and names what is missing or different under `notAsDeclared`.

The check reads the app's contents. It does not show how the permissions behave on a
device, and it is not App Review, which internal TestFlight builds do not go through.

## Verified rollout and retained evidence

On 1 October 2026, build **3555**, version **0.1.0**, completed the CLI route from
source `e8cb17f8f6259110847c76da40b3922feb5108e3`: 188 script tests, 3,362 Swift
tests and five project-generator tests passed, followed by archive/export and
all six bundle audits. Apple reported internal testing availability, with one
internal tester. After the distribution-history verification fix, poll-only
resume exited 0 without another upload. The original 2 TB run `20261001T070951Z-b40d6d09` retained
its `completion-receipt.json`, source, archive, IPA and logs. Physical installation
and notification delivery are separate checks.

Earlier build 3553 was rejected for a missing Health update purpose string and a
widget identifier suffix. Both were corrected before 3554's manual upload. The
current widget is `uk.co.ollie.ironroad.skillswidget`; an old skills widget may
need adding again. Phone/Watch identities, Keychain groups and shared data group
are unchanged. The Health clients request read access with `toShare: []`.

Configurable build/test outputs and caches stay in the external run. Existing
macOS-managed CoreSimulator state and Xcode signing diagnostics may still write
to internal storage. Build, test and release scripts never call Time Machine
(`tmutil`): the external SSD is not backed up by it (owner rule, 12 October 2026).
Push work to GitHub instead.
Retain small receipts and logs for at least 90 days. After acceptance, review
owned caches and audit copies for cleanup only after checking active callers;
preserve source, archive and IPA needed for recovery. Never delete another
active run or worktree because it is old.
