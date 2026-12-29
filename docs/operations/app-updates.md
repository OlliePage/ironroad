# Direct installation on iPhone and Watch

The default `make -C tools update` now uploads through TestFlight and waits for internal
tester availability. See [TestFlight releases](testflight.md). This page covers
the explicit `make -C tools update-local` route and its device-specific aliases.
`make -C tools update-check` now checks TestFlight access; local installed-version checks
use `make -C tools update-local-check`. `make -C tools update-status` still reports local runs.

Run these from the project root (`~/Developer/ironroad` on Ollie's Mac):

```sh
make -C tools update-local             # Update both devices.
make -C tools update-watch       # Build/update/verify only the Watch.
make -C tools update-phone       # Update/verify only the phone.
make -C tools update-background  # Start a detached update; the terminal can close.
make -C tools update-status      # Read its progress, device results and log location.
make -C tools update-local-check       # Fetch master and query both installed app versions now.
```

Flag-style selection is also available: `make -C tools update-local -- --watch` or
`make -C tools update-local -- --phone`. The extra `--` is required because Make consumes its
own command-line options before reading the Makefile. Selection also works with
`make -C tools update-local-check -- --watch` and `make -C tools update-background -- --phone`. Selecting
both flags is an error; omit them to update both devices.

A selected run does not require, query, install directly to, or notify the other
device. Watch-only builds use `IronroadWatch` and skip the phone build. Phone-only
builds still contain the packaged companion Watch app; watchOS controls companion
app automatic installation separately. The default remains both devices.

`make -C tools update-local` stays attached to the terminal and shows plain `[INFO]` messages
for fetching, building, installing and verifying each device. Long commands show
an activity message every 20 seconds. Raw compiler and device output streams to
the saved log. When a command fails or times out, an `[ERROR]` message shows the
failed command and up to the last 40 lines of its output (bounded to 12,000
characters), with the full log available for deeper investigation. Private push
credentials and provider output remain protected by the existing transport.
The command ends with
a summary for both devices; a failed install or notification exits nonzero and
preserves any successful installation. `make -C tools update-device` is also a local installation alias.

Keep the terminal open for `make -C tools update-local`. Control-C stops the current command,
records an interrupted run and prints the device results reached so far. Use
`make -C tools update-background` when you want to close the terminal during an update.
Its output goes to the saved log. `make -C tools update-status` is a snapshot of the last
attempt and does not contact devices or GitHub. `update-local-check` queries them and
never installs anything. An unreachable device produces an error rather than a
claim that it is current.

From another terminal directory, point Make at the project root:

```sh
make -C ~/Developer/ironroad update-local
make -C ~/Developer/ironroad update-status
```

`-C` applies only to that Make invocation; it does not change your terminal's
working directory. Include it on each command, or first run `cd ~/Developer/ironroad`.

The updater manages its build checkout internally; no shortcut or extra working
directory is needed. Keep helpers inside the project: `~/Developer` holds project
roots only. Agent worktrees belong under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/`.

## What reaches the devices

The updater fetches `origin/master` and uses its exact committed contents in a
dedicated detached worktree. It builds the existing Ironroad iPhone app, embedded
Watch app and both notification extensions with normal developer signing. It
checks their identities, matching versions and signatures before installing.
For each selected device, it also checks the app and embedded extensions have
unexpired provisioning profiles containing that hardware UDID. Builds use a
generic platform destination so Xcode does not require a
debugger-ready physical Watch. The explicit profile check catches an old wildcard
profile even when code-signature verification passes. Paired updates build the
phone package once, including its embedded Watch app.
The preliminary installed-version query only avoids redundant installs: if the
connection interrupts that query, the updater still attempts the audited build.
After installation, a matching independent version read is required whenever
the device can list its apps. One interrupted or empty verification read is retried once;
installation itself is not retried.

From 22 September 2026 the iPhone (iOS 26.6.2 with Xcode's CoreDevice 518.33 on
the M5 Mac mini) has answered every app-list query with no apps at all, Apple's
own included, whether locked or unlocked, while installs kept succeeding. When
the read-back comes back empty after an install, the updater asks the device for
its full app list. If that list is empty too, it confirms the install from the
device's own install record: the record must name `uk.co.ollie.ironroad` (or the
Watch bundle) at an installation location for the built `Ironroad.app`, and the
audited product must carry the build number being installed. The device result
then reads "installed; version read-back unavailable", with a line giving the
reason and the installation location; the update still completes and sends its
notice. If the device lists apps but not Ironroad, or the record names anything
else, the device is reported as not verified. A different listed version is
still reported as "Installed version did not match the built product."

The iPhone and Watch can stay locked throughout the build. The initial paired-device
listing selects the intended devices and their hardware UDIDs without asking for
an unlock; builds use generic iOS/watchOS destinations. No lock-state or installed-app
query occurs until the products and provisioning have been audited.

Before a direct install the updater checks whether that device is locked. If it
is, the updater asks for it to be unlocked, waits up to 2 minutes, and then
installs anyway. Keep that device unlocked for its installation; the phone does not
need to stay awake for the remaining Watch update. Apple still controls whether a
locked device accepts installation; there is no lock bypass. `make -C tools update-local-check` reports "installed version unknown" when
the device lists no apps, rather than "update available".
It queries each physical device afterwards to confirm the installed build, then
sends that device an ordinary push: “Ironroad updated — Version … is installed
on your iPhone/Apple Watch.” It never launches or activates either app. Tapping
the notification opens the app normally; dismissing it needs no app interaction.
These notices do not enter the workout inbox or award XP. A direct install is
development-signed, so its notice goes only to a sandbox registration. A device
that last ran a TestFlight build stays registered for production until the new
build is opened once; until then the notice is reported as "Notification failed"
rather than sent where the app cannot receive it. The TestFlight route sends its
own "ready to install" notice; see [TestFlight releases](testflight.md).

Installation and acknowledgement are reported separately. A notification failure
is labelled "Notification failed" and saved as `noticeError` in the device receipt;
the verified installation stays successful. An APNs failure keeps
the successful install and a pending notice for retry. Accepted notices are saved
in a local ledger, so repeating the same update does not send them again. A stable
APNs collapse identifier also covers retries after a lost response; Apple controls
display and cannot guarantee exactly-once delivery. A receipt says “accepted by
Apple”, not “seen by the user”. Existing notification permissions and Focus apply.

The app version appears at the bottom of Settings on both devices. For example,
`Version 60` is the release, the same number that TestFlight and What's new show
(`tools/scripts/release_version.py`). The line under it, `Build 3700 · 721a950f7c1e`, is the
build number and the first twelve characters of the exact source commit. For
`make -C tools update-local` the build number is
the full Git history's commit count for that revision, so repeated attempts at
the same merged revision use the same number. `make -C tools update-local-check` compares that
number with current merged master. Documentation-only master commits also get
a new number; it identifies the whole checkout, not a separately tagged release.

Ordinary Xcode Run builds show `Local Xcode build` unless the source stamp is
explicitly supplied. `make -C tools update-local` is the route to an identifiable merged
build. It builds the tip captured at the start of the run; changes merged during
the build arrive on the next update.

Before building, `make -C tools update-local` checks `app/sources/Shared/releases.json` — the "What's new" log
Settings shows on both apps (see `AGENTS.md`, "Release log (What's new)") — against the
revision it is about to build. It logs the newest release date the build will ship, and,
if any commit under `app/sources/` or `game/sources/` landed since the log was last touched, a
non-blocking warning naming how many. This never stops the update; it is a nudge to check
Settings → What's new covers what actually shipped, best acted on before the release
receipt (see `docs/operations/2026-09-23-health-results-release.md`).

The managed checkout, incremental build cache, logs and JSON receipts are under
the repository's shared Git directory at `ironroad-updates/`. No branch switch,
stash, reset or clean is applied to the developer's working folder. Edits found
inside the managed checkout also cause a stop; preserve them before retrying.
The managed build checkout is refreshed automatically from fetched master.

Both apps keep their existing bundle IDs, app containers and Keychain data.
There is no uninstall, database reset, workout replay or credential replacement.
The managed build has no local `Secrets/worlds.json`: existing connection setup
remains on the phone and syncs to the Watch normally. These are Debug-signed
physical apps with development APNs entitlements, as in the qualified live
workout loop. The selected server world remains independent of signing: Prod
continues to mean `https://ironroad.fly.dev`.

## How the Watch app is delivered

A paired update always installs the iPhone app first, over USB or its
established wireless connection. That phone package embeds the Watch app, and
iOS normally delivers it to the paired Watch on its own within a few minutes,
without any direct Mac→Watch install. This needs Automatic App Install on in
the iPhone's Watch app (My Watch › General).

Once the phone install verifies, `make -C tools update-local` waits up to 5 minutes for the
Watch to report the matching build before it falls back to the direct
Mac→Watch tunnel install. That direct route uses a Wi‑Fi developer tunnel to
the Watch and times out or conflicts with an in-progress iPhone delivery far
more often than the phone-delivered route does, so preferring delivery first
avoids most of those failures. If the direct install then fails, for example
because the iPhone started delivering at the same moment, the updater waits
once more before reporting the Watch as not verified. It never retries the
direct install itself. If the Watch is already on the target build
when the run starts, or only the Watch is selected, it skips this wait as
before. The receipt records which route actually installed the Watch app:
`"route": "delivered by iPhone"` or `"route": "direct install"`.

During the wait, each check reports the installed version or says that verification
is unavailable. A failed developer connection cannot establish whether the iPhone
has delivered the app. The fallback therefore says "delivery not confirmed".
Repeated polling failures keep their command output in the run log, while the
terminal shows a short warning and the last confirmed version. The receipt and
status summary retain that observation separately from the verified install result.
Each query has a 75-second process timeout; a query and the polling interval can
finish after the five-minute polling window. A second window is announced if the
direct install fails. If the Watch remains unverified, the summary includes Xcode
connection checks and preserves the iPhone result.

Pass `--watch-delivery-wait 0` to restore the old direct-only behaviour, for
example `python3 tools/scripts/update_apps.py --watch-delivery-wait 0`. `make
update-watch` always installs directly, since a Watch-only run has no phone
install in this run to wait on.

## Device and Mac requirements

Full Xcode must be installed and selected, with its Apple developer account
configured for signing; the Xcode window does not need to stay open. The project
reproducibility check uses the repository's pinned XcodeGen 2.46.0. GitHub fetch
uses the Mac's configured credentials. A shallow clone is rejected because it
cannot produce reliable build numbers.

The iPhone and Watch must be paired with Xcode, have Developer Mode enabled and
be reachable. Connect the phone by USB or its established wireless developer
connection, keep the Watch nearby and unlock both when installing.
The command cannot approve a trust dialog, unlock a device, or renew an expired
account session for you. Its log gives the underlying Xcode/device error.

When multiple devices are paired, select the pair explicitly:

```sh
python3 tools/scripts/update_apps.py --background --phone 'phone name' --watch 'watch name'
```

Use `python3 tools/scripts/update_apps.py --only watch --watch 'watch name'` to select
one Watch when several are paired. `--phone` and `--watch` on the Python command
retain their original meaning as device name/ID selectors; `--only` selects the
platform. See [Watch failure diagnosis and TestFlight research](2026-09-13-watch-update-reliability.md)
for provisioning errors versus developer connection failures.

A per-repository lock prevents overlapping runs across worktrees. If one device
fails after the other succeeds, its individual result stays in the receipt.
Reconnect/unlock it and run the command again; an already matching install is
retained and a failed acknowledgement is retried. A crashed updater is reported as interrupted
once its lock is gone. No scheduled daemon is installed: run `make -C tools update-local` when
you want the newest merged build. The Mac must remain awake and connected while
the build and installation complete.

## Server releases and developer verification

App installation and Fly deployment are separate. For update notices, this
command uses authenticated Fly SSH to read the mapped device's existing push
registration. It does not deploy Fly or activate server-only mechanics. Follow the existing release
runbook when a change also needs a backend deployment. Pulling Git changes alone
does not update installed apps or the running server.

Before merging updater changes, an operator can build/audit a fully committed
candidate with `python3 tools/scripts/update_apps.py --build-only --revision <full SHA>`.
Add `--only watch` or `--only phone` as appropriate. Build-only does not select
physical hardware, so it cannot establish provisioning eligibility; the receipt
makes that limitation explicit.
Omit `--build-only` to install that candidate; candidate builds add `.1` to the
build number and always install, because branch commit counts can coincide.
They cannot be mistaken for a matching master build. Return both devices to merged master
with ordinary `make -C tools update-local` afterwards. Do not use `--revision` for routine
updates, or mix the managed build directory with `build-for-testing` products.

Regression checks are `make -C tools test-updater` and `tools/scripts/regenerate-project.sh
--check`, followed by the platform compile gates and actual signed-product/device
verification. The updater never claims a physical install from a simulator run.

## One-time setup for update acknowledgements

This Mac's private `ironroad-updates/push-config.json` records the existing Fly
app/Machine, database path and owner, Apple team/key IDs and local `.p8` path, and
a mapping from each CoreDevice identifier to its confirmed push installation ID.
It contains no APNs tokens or private-key contents. Ollie's pair was already
qualified for real workout pushes on September 9; setup binds those two unique
enabled sandbox registrations to that same physical pair. Other devices need
their own confirmed mapping; the updater never guesses a token from another
device or falls back to another owner/environment/topic.

The configuration fields are `flyApp`, `machine`, `database`, `user`, `keyPath`,
`keyID`, `teamID` and `devices`. Each `devices` entry uses the CoreDevice ID as its
key and stores `platform` (`iOS`/`watchOS`) plus `installationID`. An operator can
list eligible non-secret registration IDs with `python3 tools/scripts/update_push.py
--list-installations`; complete the device mapping only after confirming which
physical installations they belong to. Do not map a line that begins with `off`:
that device was switched off, and the line says when and why
([what the reasons mean](push-notifications.md#allow-alerts-and-verify-registration)).
If the Fly Machine is replaced, update its ID in this local configuration.

The production image deliberately has no SQLite command-line tools. A small
repository-owned C helper is compiled once using the pinned Linux builder image
and cached locally, then copied into the Machine's temporary directory. Docker
is required for this first compilation (or after that helper's source changes).
Its only queries read push registrations, with SQLite opened read-only and
explicit filters. The listing covers one owner's iPhone and Watch registrations
and never selects a token. Only the lookup for one mapped installation that is
switched on returns its token. The helper cannot write the database, migrate it,
or read workouts. It runs as the existing `ironroad` OS user and is restored
automatically if the temporary file disappears. No packages are installed in the
running server.

The Mac signs the alert with CryptoKit using the existing Apple key and sends it
directly to sandbox APNs over HTTPS. Device tokens travel from Fly through SSH
and into the sender through stdin, remaining in memory. They, JWTs and key
contents never appear in process arguments, normal logs or receipts. This
operator path requires the existing Fly login, Docker cache/setup and local
Apple key; it adds no new public server endpoint or phone-held credentials.
Fresh app installations must have been opened and granted notification access
once before update acknowledgements can use an existing registration.

Apple references: [command-line tools](https://developer.apple.com/documentation/xcode/xcode-command-line-tool-reference),
[running on physical devices](https://developer.apple.com/documentation/Xcode/running-your-app-on-simulated-or-physical-devices),
and [bundle build numbers](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleversion).

## Internal TestFlight preparation

The separate [TestFlight preparation command](testflight.md) archives and audits
an owner-only distribution package without uploading or contacting devices.
