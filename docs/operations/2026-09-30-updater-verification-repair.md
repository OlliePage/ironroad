# Updater verification and notification repair — 30 September 2026

## Failure and correction

The reported run `20260930T105434Z-f6ee6884` built and signed source
`d28811ed8f50bac8ea8a7df76b6e08a5bed8f3ec` successfully. Both preliminary
device queries reported 0.1.0 (3505), so neither device was reinstalled.
The Watch final query returned success with an empty app list. A fresh
read-only query confirmed the same build was still installed.

The updater now retries an empty final verification once, as it already did
for an interrupted query. It never retries installation. A listed wrong build
still fails; two unavailable reads still require the existing validated
installation-record fallback or the device remains unverified.

Notification exceptions now have their own `noticeError` receipt field and
are labelled "Notification failed" in the terminal and status summary. The
verified installation state remains intact, and incomplete notification
acknowledgements still make the run exit nonzero for retry.

## Verification

Three regression assertions failed before implementation. `make test-updater`
then passed all 74 tests, including successful recovery without reinstallation,
persistent-empty rejection, retained install-record checks and notification
failure separation. `git diff --check` passed. Independent code review found
no actionable issues. No app source, app build or signing behavior changed.

## Local update-notice setup

The owner confirmed only update notices were missing, not workout/game pushes.
At investigation start, the active updater directory had no push configuration; the September 23
health-results release record already recorded that absence on this Mac.
The production server still has push enabled and its existing signing identity.
No evidence establishes deletion by the latest updater.

The existing deployed key was recovered without printing it or rotating any
credential, into a mode-0600 file under SSD `Libraries/Ironroad/OperatorSecrets`.
The repository-owned registration reader and APNs sender were compiled and
cached in the existing updater `push-tools` directory. The live read-only lookup
returned exactly one enabled sandbox registration per platform for the owner.
The owner confirmed that the connected iPhone and Watch are the only pair used
with Ironroad. Both were independently queried again and reported 0.1.0 (3505).
The matching per-platform registrations were bound in a mode-0600 configuration
under SSD `Libraries/Ironroad/OperatorConfig`, linked from the existing updater
state directory. The normal updater sender and acknowledgement ledger then
recorded Apple acceptance for both devices without reinstalling or opening an
app. Original run receipts remain unchanged. The owner subsequently confirmed receiving the notice on both devices.

## Storage and retained evidence

The current Codex worktree is on the approved SSD. Its UUID, writability and
free space were checked before writes. Tests use external TMPDIR with Python
bytecode disabled. Test logs are under
`MacOffload/Development/Scratch/ironroad/pl-device-updater-push-recovery/`.
The Swift module cache is external and Time Machine-excluded. The existing
Colima root/data disks are external; it was started with a supported SSD mount
and without changing the active Docker context to compile the small read-only
helper. No server deployment or database mutation was performed.

The Claude artifact publishing tool is unavailable in this session. The
roadmap was published through the repository script to its GitHub Pages mirror
using the supported HTTPS remote override after SSH authentication failed.

## Operational receipt and retention

Private acceptance evidence: node Scratch `push-recovery-receipt.json`, plus
`iOS-verified.json` and `watchOS-verified.json`. No token or private-key content
is present in those receipts. The existing updater acknowledgement ledger
contains accepted entries for both devices at the originally installed source.
The durable key and configuration remain in Libraries; they must not be removed
with build scratch. Retain the small diagnostic receipt/test logs for at least
90 days, review 29 December 2026. Reusable helper binaries remain with updater
state, and the excluded Swift/Colima caches are rebuildable. No bulk database
copy was made.

## Physical update-notice confirmation

After Apple accepted the two ordinary updater notices, the owner confirmed
"Received on both" in this session. This proves restored update-notice delivery
on the current iPhone and Watch. No workout notification settings were changed.
The retry/logging code remains a separate PR awaiting merge into master.
