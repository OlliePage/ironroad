# Phone level-up banner decoration — 15 October 2026

Signed native build and **24 focused native tests pass** on source
`3085d59055f7d468b4f97334eb688a4fb542a2f2`: seven XCTest cases and seventeen
Swift Testing cases, with zero failures. Builder and controller independently
reviewed the five original captures below. The fresh full host suite also
passes: **4,169 tests in 492 suites**, with zero failures.

## Player-visible change and boundary

[AD-043's approved 02b banner](../../design/concepts/celebrations/2026-10-03/02b-medium-level-up-banner.png)
and the [owner-approved specification](../superpowers/specs/2026-10-03-celebrations-design.md)
select the existing parchment strip, current skill/Power icon and canonical
final-level copy. A thin gold ring fills around that icon; short stepped rays
and three small sparks fade within 1.1 seconds, leaving a filled ring.

Only [PhoneOutcomeBanner](../../app/sources/iOS/PhoneOutcomeBanner.swift) opts in.
Shared notification/Watch art, outcome sequencing, acknowledgement, XP,
sound and haptics retain their existing behaviour. The decorative layers do
not receive touches. The canonical Page and account/render identity key the
finite effect; per-run tokens reject an old finisher or cancellation.
The 15 October release note describes the visible decoration.
Welcome artwork, physical devices, APNs delivery and release/deployment remain
outside this qualification.

## Native evidence

- Signed simulator build-for-testing passed in 89.5 seconds. Source fingerprints
  stayed unchanged and the worktree was clean throughout build and test.
- The full host suite was freshly compiled against this worktree, including its
  current-source scan roots: 4,169 tests / 492 suites passed in 30.797 seconds
  (248.991 seconds overall), exit 0, with no capacity stop. All 2,385 source
  file hashes still match source `3085d59055f7d468b4f97334eb688a4fb542a2f2`.
  The exact command, hashes and result are retained in
  `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-final-three-20261015/pr410-final-full-host.json`
  (SHA-256 `92afb0c8ecc0020d4fb25ca3e46d8a3fb2e22a94acd427e6430cd4576462ce16`),
  alongside its `.log`. Subsequent changes are this receipt and capture
  provenance only; no app, test or package source changed.
- All three decoration state cases passed: finite geometry, real sequence
  advance with stale completion/cancellation, and canonical/account replacement.
- Both capture cases passed: deterministic component peak/rest and the actual
  foreground banner over `PhoneRootScreen` Home, with live animation.
- All fourteen `PhoneLevelUpSequenceTests` passed. Five existing banner cases
  passed for canonical copy/acknowledgement, a large level jump, the Power page,
  seen/stale-page behaviour, and dismissal into the next queued workout.
- Actual Home assertions retain Chest 30 after the effect settles; explicit
  dismissal exposes queued Chest 60. A stale prior dismissal cannot consume
  that workout, and normal inbox selection opens its canonical detail.
- The real inbox/root/banner are used; only external receipt transport is
  replaced with controlled synthetic outcomes. The hosted root explicitly has
  an active scene phase. This proves hosted callback entry points and sequence
  behaviour; it does not claim an actual screen tap or physical delivery.
- The first build exposed two wrapper properties incorrectly typed as the
  `LevelUpNotificationContent` factory enum. They now take the factory's actual
  `LevelUpNotificationPreview` payload. That failed build's log and receipt are
  retained; the subsequent native build and tests passed without weaker checks.

## Original native captures

| Capture | Observed result |
|---|---|
| [Component peak](captures/2026-10-15-level-up-banner/component-peak.png) | Partial filling ring, stepped rays and three sparks; canonical Chest 4 copy. |
| [Component rest](captures/2026-10-15-level-up-banner/component-rest.png) | Filled ring; rays and sparks gone. |
| [Actual Home running](captures/2026-10-15-level-up-banner/home-running.png) | Live decoration above the real Home shell; canonical Chest 30. |
| [Actual Home rest](captures/2026-10-15-level-up-banner/home-rest.png) | Same receipt remains visible with a filled ring after the effect finishes. |
| [Queued workout](captures/2026-10-15-level-up-banner/home-next-workout.png) | Explicit dismissal reveals canonical Chest 60. |

The ring is thin, rays remain clear of the real safe-area boundary, and no
clipping or obstruction of the canonical copy/icon/dismiss geometry was
observed. These images show the app's actual current shell, font and assets.
[Provenance](captures/2026-10-15-level-up-banner/provenance.json) records the
source commit, simulator, exact PNG hashes, original attachment paths and
retained raw result receipts. The five PNGs are copied byte-for-byte without
resizing or edits: 9,915,808 bytes within the declared 12 MiB copy budget.

## Resources and retained evidence

The writable SSD UUID was verified as
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. Own DerivedData, packages, module caches,
temporary files and raw results use
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-level-up-banner-decoration`.
The fresh build measured a 39.43 GiB transient peak under the 48 GiB cap;
Xcode pruned its temporary CAS allocation. The internal stop stayed at 30 GiB,
with a 1.5 GiB simulator-growth cap. No default internal build cache or new
simulator was created. Existing OS-managed simulator data remains internal.

Runtime used only the controller-transferred iPhone 17 Pro/iOS 26.5 simulator
`5B73210B-302B-461D-BF20-9272971D4B76`, and it is verified Shutdown after testing.
No QA server, physical Watch or additional simulator was started. Measured
free space after qualification was 79.90 GiB internal and 846.55 GiB external.

The original external xcresult has 97 files / 13,115,286 bytes, each retained
with size and streaming SHA-256. Attachments were exported from a bounded,
recorded mutable inspection copy; every original raw hash was rechecked
unchanged afterwards. Preserve raw and failed-build evidence through controller
acceptance; retain the small receipts for at least 90 days. Root controls the
final full-host result, roadmap release, publication, review, push and merge.
