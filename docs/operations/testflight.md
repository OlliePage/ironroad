# Preparing an owner-only TestFlight build

Run the preparation script after its PR is merged and the local checkout updated:

```sh
python3 /Users/olliepage/Developer/ironroad/scripts/prepare_testflight.py
```

It prompts for a new integer build number (1–9999). Check App Store Connect first:
use a number greater than the latest uploaded build, including earlier failed or
processed uploads. Rebuilding the same source needs a new number if its previous
upload was accepted. The script does not guess account state or let Xcode change
versions during export. The marketing version remains the one in the project.

This command prepares a local artefact. It does **not** upload, install, launch,
notify devices, deploy the server or create an App Store release. The existing
`make update` remains the direct-install route.

## Before running

- The existing `uk.co.ollie.ironroad` app record must belong to team `4YXXQUP56L`.
  Use an owner-only internal testing group; do not create external tester links.
- Sign in to the intended Apple Developer account in Xcode and finish any account
  agreements. Automatic signing may contact Apple to create/update profiles.
  A missing local Apple Distribution certificate is not itself a blocker: Xcode
  supports account-managed distribution signing, including cloud signing where
  the account permits it. This script creates no API credentials.
- Connect the approved external SSD. The command verifies its UUID/writability
  and requires 35 GiB free: an estimated 25 GiB peak plus 10 GiB reserve.
  Space is shared with other work; pause other large builds if necessary.
- Confirm the chosen merged master remains compatible with the live backend.
  Changing distribution alone does not authorise a Fly deployment or migration.

## What preparation does

It fetches `origin/master`, resolves one exact commit, and creates a fresh detached
source checkout in its external run directory. The caller's checkout stays intact.
It archives the `Ironroad` phone scheme using Release and generic iOS; that archive
includes Watch, complications, SkillsWidget, and both notification extensions.

Archive, DerivedData, package clones/cache, module cache, temporary files, exported
IPA, extracted audit copy and logs all stay in
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/testflight/runs/`.
Rebuildable cache directories are excluded from Time Machine using `tmutil`;
the source, archive, receipts and export are not excluded. Signing identities and
Xcode account state remain in Apple's supported Keychain/account locations.
A failed phase leaves its receipt/log and unique output available for inspection.
No automatic cleanup removes a failed or unreviewed build.

The archive audit requires exactly six expected app/extension bundles, matching
versions, the source stamp, Release push metadata, strict signatures, expected
team/application identities, HealthKit and shared app/Keychain groups. Any test
host or `BundledWorlds.json` fails the audit. This protects against the legacy
build phase embedding checkout-local server credentials.

Automatic archive signing may use a development profile. The local export then
uses `app-store-connect`, `testFlightInternalTestingOnly=true`, automatic signing,
and `manageAppVersionAndBuildNumber=false`. The exported IPA is extracted and
re-audited, additionally requiring production APNs on phone/Watch and disabled
debugger entitlement on every bundle. The direct updater's hardware UDID profile
allowlist is deliberately not a distribution requirement.

The receipt marks `prepared` only after export validation and always records
`uploadPerformed=false`. Preparation proves no Apple processing, tester assignment,
notification delivery or physical-device data retention.

## Separate owner upload and first installation

Open the receipt's `.xcarchive` in Xcode Organizer and use **Distribute App →
TestFlight Internal Only**. Keep build-number management off and the recorded
version/build unchanged. Organizer can re-sign during upload; inspect its summary
against the receipt. Successful local export is not evidence that this separate
upload succeeded. Check processing and the exact build number in App Store
Connect, answer export compliance from actual app crypto use, and add only the
owner's internal group. An internal-only build cannot later be promoted to the
App Store or external testing; that would require a separate upload.

Install through TestFlight on the iPhone, then check the Watch companion's
install/version. Preserve the currently installed app until its in-place update
is ready; do not uninstall to switch channels. Verify saved configuration/game
state, Health permissions, phone widget and Watch complication access, and
WatchConnectivity. Confirm both devices register production APNs tokens and
receive a real notification with the app closed. Existing server code routes
sandbox/production per registration, but that implementation is not physical
rollout evidence. Preserve bundle IDs, team/application prefix and Keychain groups.

Retain the small receipt and logs at least 90 days. After owner acceptance, review
rebuildable caches and extracted audit copies for cleanup, checking active callers
and preserving the archive/export/source evidence needed for follow-up. Do not
remove another active run or worktree merely because it is old.

## Initial upload validation correction

The first archive (build 3553) was signed in Organizer, but Apple rejected its
upload: the phone was missing `NSHealthUpdateUsageDescription` and the skills
widget identifier had a two-component suffix. The phone now includes both Health
purpose strings; its HealthKit clients request read access with `toShare: []` and
do not save Health records. The audit rejects either missing or blank string.

The widget identifier is now `uk.co.ollie.ironroad.skillswidget`. This replaces the
previous extension identity, so an existing skills widget may need adding again
from the widget gallery. The phone/Watch identities, signing team, Keychain groups
and `group.uk.co.ollie.ironroad.widgets` data group are unchanged. Do not uninstall
the phone app as a migration step. A new archive/build is required; editing the
rejected archive is not supported.

## Validation boundary

Tooling is covered by mocked command-order and fixture-based audit tests plus the
existing updater suite. The first real archive passed its six-bundle audit; command-line export could
not access Xcode accounts. Organizer signing succeeded, but upload was rejected
as described above. The corrected archive, Apple acceptance and device migration
remain unverified until the next rollout attempt.

Apple references: [internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers),
[cloud-managed certificates](https://developer.apple.com/help/account/certificates/cloud-managed-certificates),
[archive and internal-only upload](https://developer.apple.com/tutorials/develop-in-swift/test-your-beta-app).
