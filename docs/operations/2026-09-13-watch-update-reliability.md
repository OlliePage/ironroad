# Watch update failures and distribution options — 2026-09-13

## What failed on this Mac

The updater currently builds Debug applications and installs them with Xcode's
`devicectl`. It does not upload or install TestFlight builds.

Two different failures occurred:

- Earlier runs failed before installation with CoreDevice 4000, tunnel timeouts,
  resource allocation or streaming errors. Those are developer connection failures.
- Build 1318 reached installation and failed with `0xe8008012` for
  `uk.co.ollie.ironroad.watch.complications`. The Watch rejected the extension's
  provisioning profile. A valid code signature alone cannot prove device eligibility.

Decoded embedded profiles in the failed build establish the second cause:

| Bundle | Profile | Created | Includes this Watch |
| --- | --- | --- | --- |
| Watch app | `fc32fa04-593f-40fb-a4df-23256d0b6bac` — explicit Watch app ID | September 6 | Yes |
| Complications | `5f07c19a-d9a4-4620-8969-aa31cfe11e84` — wildcard app ID | September 2 | **No** |

The failed run is recorded under the shared Git directory at
`ironroad-updates/runs/20260913T184928Z-53cb0bef/`. The extension reused an older
wildcard profile. Do not diagnose this specific error by resetting pairing.
Apple documents the device allowlist in `ProvisionedDevices`; the profile also
restricts validity dates and signing permissions. This is a local operator check,
not a replacement for Xcode, codesign or device validation.
[Apple TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles).

## Direct installation changes

The updater now accepts `make update-watch`, `make update-phone`, and the Make
option-separator form `make update -- --watch` / `--phone`. Default `make update`
continues to select both. Selected runs discover, query, directly install, verify
and notify only that device. Watch-only builds use the Watch scheme, avoiding the
phone build. Phone builds still package their companion Watch app.

PR #83 initially used the physical device as the Xcode build destination. The
follow-up reproduced a preparation timeout even while CoreDevice reported the
Watch unlocked and its developer disk image usable. The current updater uses a
generic platform destination, then validates each selected physical UDID against
the actual embedded profiles before installing. A paired update builds the phone
package once, including its Watch app. Automatic signing remains enabled; a
generic destination does not register new physical devices.

On this Mac, the single known stale wildcard profile was preserved under
`ironroad-updates/profile-backups/` and removed from Xcode's active profile cache.
Xcode then generated wildcard profile `f4d0f281-4eed-4afe-b379-6793151e93a2` on
September 13 at 19:30:49 UTC, containing the Watch. Both embedded Watch profiles
now pass the eligibility gate. The updater does not delete profiles or certificates;
this was a targeted operator repair with a backup. See the
[physical release record](2026-09-13-watch-complication-release.md).

Before installing anything, check the selected app and each of its extensions for
an unexpired embedded profile containing that device. Keep the existing signature,
version, source identity and push metadata gates. Persist only the profile name,
UUID, expiration and pass result, without publishing device lists or certificates.
Build-only mode explicitly reports that physical eligibility was not checked.

## What Apple and other developers report

A 2026 Apple Developer Forums thread contains reports of Watch tunnel failures
with a working wired iPhone. Apple's DTS engineer described a possible regression,
but could also connect successfully on his own configuration. A Developer Tools
engineer clarified that the Watch must remain unlocked throughout developer disk
image mounting, and recommended `devicectl diagnose` and device sysdiagnoses for
persistent failures. One developer reported using TestFlight to bypass the blocked
developer connection.
[Apple staff replies and firsthand reports](https://developer.apple.com/forums/thread/813066).

Use this order for **connection** errors:

1. Keep the Watch unlocked on the wrist near the Mac, and the paired iPhone nearby.
   Confirm Developer Mode and existing trust. Keep Wi-Fi and Bluetooth enabled;
   connecting the phone by USB does not eliminate every Watch network requirement.
   [Apple device pairing guidance](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub).
2. Confirm the Watch is actually connected to the intended Wi-Fi network. A simple
   shared network is a reasonable diagnostic. Some developers report success with
   a shared 2.4 GHz network or iPhone hotspot; others report no improvement.
   Treat these as experiments, not guaranteed repairs.
3. Allow preparation to finish, then retry only the Watch. Reports include Watches
   disappearing after unpairing. Apple's engineer recommends diagnostics when
   killing pairing daemons seems necessary.
4. For repeatable failures, capture Apple's requested CoreDevice and Watch
   sysdiagnose logs for a Feedback report. Logs should be reviewed before sharing.
   [Apple's diagnostic instructions](https://developer.apple.com/forums/thread/811726).

## Recommended everyday route: internal TestFlight

For this personal app, internal TestFlight is a useful next distribution project.
The expected reliability benefit is an inference: it removes the Mac-to-Watch
Xcode tunnel from installation. It does not promise instant delivery or remove
Apple's build processing and compatibility checks.

- Create/configure the Ironroad App Store Connect record, then archive and upload
  the phone app with its embedded Watch app and complications using distribution
  signing. The repository currently has no TestFlight upload command.
  [Apple build upload workflow](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).
- Add Ollie's existing App Store Connect user to an internal testing group and
  enable automatic distribution to that group. Internal testing supports up to
  100 App Store Connect users; public App Store release is a separate step.
  [Apple internal testing setup](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers).
- On the paired iPhone, install through TestFlight. For a companion Watch app,
  install the iPhone app first, then open its **App Details** under Information.
  Apple provides a separate Watch **Install/Update/Open** button when compatible.
  Enable TestFlight automatic updates, but use the explicit Watch button and its
  installed version when confirming an update. TestFlight builds expire after
  90 days. [Apple's tester instructions](https://testflight.apple.com/).

A TestFlight transition also needs qualification of distribution push metadata,
production APNs registration/delivery, upgrade data retention and the complication
Keychain group. The current direct updater deliberately uses development APNs.
Keep the existing bundle identifiers and verify connection setup after the switch.
No TestFlight upload, external tester invitation or distribution conversion is
performed as part of this updater fix.

## Initial qualification of PR #83

- All 2,099 portable Swift tests in 241 suites pass after integration.

- All 41 updater/push tests pass. They cover independent device selection,
  background worker arguments, Make parsing, profile expiration and membership,
  refusal to install either device when a selected extension profile is wrong,
  retained successful installs, notice deduplication and absence of app launching.
- All five project regeneration tests pass, and the generated project is current.
- Normal signed Watch-only build `0.1.0 (1322.1)`, source `22c3e195bac6`, passes
  bundle identity, source stamp, push metadata and strict app/extension signature
  checks. Receipt: `ironroad-updates/runs/20260913T190711Z-3e1bad7a/receipt.json`.
- Normal signed phone build including its Watch app and all three extensions
  `0.1.0 (1323.1)`, source `2f089dc4ca20`, passes the corresponding package and
  signature gates. Receipt:
  `ironroad-updates/runs/20260913T190922Z-f14f507f/receipt.json`.
- Real phone-only `make update-check -- --phone` succeeds and reports installed
  build 1318, with no Watch query. Receipt:
  `ironroad-updates/runs/20260913T191120Z-bf7917db/receipt.json`.
- The new eligibility check passes the actual phone and both phone extension
  profiles, and rejects the actual Watch complication profile from build 1318.
  Full profile device lists and certificates are not included in this document.
- Physical Watch profile refresh/install remains pending. Two actual-destination
  build attempts stopped at Xcode's Watch preparation/unlock error; a separate
  bounded `devicectl device info lockState` query also timed out. No app was
  installed or launched during this qualification. Once reachable and unlocked,
  `make update-watch` requests destination-specific signing, checks the resulting
  profiles, installs only the Watch and verifies its installed version.
