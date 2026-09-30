# Roadwarden completion handover — 24 September 2026

## Stop point and authority

Ollie requested a wrap-up at the next logical point because of token usage, with a durable handover and remote push. Stop expansion after the current native Roadwarden build/verification. Do not start the remaining visitors or activate production from this handover.

Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/roadwarden-completion`; branch `Codex/roadwarden-completion`; original base `53e9698d81e48c75652057a9f348df99f671ff20`. Primary checkout has unrelated untracked art/state and was not changed. Existing locked `roadwarden-native` worktree belongs to the earlier task and was not reused.

## Delivered on this branch

- Integrated the 24 September tactile art: road, near-road layer, front and farewell character, parchment, boots, closed/open caskets and four distinct lamp grades.
- Corrected continuity: anatomical **right hand holds the staff throughout**, farewell **left hand waves**. Older transfer notes are superseded. The source cutouts are separate generated extractions, not pixel-identical matches to their opaque plates.
- Exported 13 sRGB hero images and 15 actual 48/96/144-pixel inventory renditions, with alpha, source/export hashes and prompt provenance. Board rows use icon renditions; hero/Bag detail uses full images.
- Native four-plane staging (distant landscape, near road, traveller, motes), bounded cloak/left-hand shader motion, background pause, Reduce Motion, illustrated casket hinge transition, textured parchment and stamp. Sky/mountains share one plate; this is not a skeletal walk cycle or physical 3D casket.
- Fixed two issues found in real narrow-phone captures: cropped notice-board face, and arrival scene height crowding its greeting. The COMPLETE stamp now has visible space above the fold before Continue.
- Added a DEBUG-only isolated walkthrough using production views: 14 stops covering the thirteen requested narrative beats plus the closed casket control; pending/quiet/recovery, all lamp grades, maximum text and reduced-motion variants. No fixture grants, proof submission, live credentials or capability registration.
- Added `ROADWARDEN_ENABLED` to server and QA configuration, false by default, independently of `LIFTING_VISITORS_ENABLED`. Serving graphs forward it; administrative rescore deliberately does not. No secrets, deployment settings or production flags changed.
- Added strict configuration and canonical QA-store tests. A natural deterministic arrival still needs phone capability and a later accepted Health-source award; absent proof cannot pay, and duplicate completion cannot add a second Bag reward.
- Updated stale checkpoint/HANDOVER notes. PR #101 was freshly confirmed merged; PR #168 remained open when checked.

## Verification evidence and limits

See [the native review receipt](../../design/reviews/2026-09-24-roadwarden-native/README.md) for the final counts. Confirmed before wrap-up: portable suite **2,650 tests / 313 suites**, 77 focused server/configuration tests, signed native build-for-testing, **13 native XCTest + 4 Swift Testing checks**, 28 image export checks and the repository art validator. Independent source review found no P1/P2 issues. It did not approve native visuals or physical accessibility.

The initial full-suite run crashed when an old compiled consumer read the changed `ServerConfiguration` layout. The affected test object predated the new module; its fresh rebuild passed both parameter cases, then the full serial suite passed. No production workaround or test exclusion was added. An initial native failure was an existing stale assertion that Wayfarer's Boots was absent from the catalogue; updated to its actual current asset mapping.

The real simulator captures are in `design/reviews/2026-09-24-roadwarden-native/captures/`, with a browsable [gallery](../../design/reviews/2026-09-24-roadwarden-native/index.html). Fixtures demonstrate presentation, not a live phone/server/Health round trip. Static screenshots do not qualify timing. Three new `IronroadRoadwardenAcceptanceTests` compile but **have not been executed at this stop point**; do not report them green. No final Release build, motion recording, blind visual rubric, VoiceOver-device pass or physical-device performance/Health acceptance was completed. Docker daemon is unavailable (`~/.docker/run/docker.sock`), so current-source Linux/Docker qualification remains pending; do not substitute historical laptop evidence.

## Next steps, in order

1. Run the three new UI tests on the narrow simulator, correct any findings, and inspect their screenshots. Re-run focused native tests only after relevant changes. The first 17 tests already cover pending proof, cosmetic entitlement guards, grade mapping, isolation, background nonadvance and durable store recovery.
2. Record and inspect the complete interactive native flow, particularly the casket hinge seam, cloth/left-hand motion, stamp timing, skip and background/resume. Obtain independent visual review against the supplied art; capture a standard-size phone and perform actual VoiceOver navigation. The final stamp capture is retained and was visually checked; record its animation in the next pass.
3. Complete Release phone/embedded Watch build and current-source Linux/Docker gates with verified external storage. Then perform physical iPhone Health/proof, offline retry, permissions, Dynamic Type/Reduce Motion and performance acceptance. Keep native UI tests, fixture evidence, real integration and physical acceptance distinct.
4. Resolve review findings, update the roadmap evidence and PR readiness. **Do not enable production** merely because configuration exists; activation remains a deliberate release decision after acceptance. Never enable lifting visitors while the phone cannot show them.
5. Only after Roadwarden acceptance, reconcile PR #168's departure changes and the remaining visitor names/art. Floating Llama is retained; exact replacement names for Roadwarden/Stoker/Quarryman/Ironbelly/Willow were **not selected** in the current brief. Generalize phone presentation and durable progress/recovery; add Conditioning/Flexibility/Prayer Health evidence/capabilities and a Watch notice-board payload/glance. Quarryman calibration remains separately unresolved in PR #168.

## Commands and retained artifacts

All durable source is in the worktree. Build/test scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion`.

- `config/receipt.md`: exact external SwiftPM commands, 77-test red/green receipt.
- `config/full-serial.log`: 2,650-test full portable pass.
- `config/crash-investigation.md`: incremental-layout crash diagnosis and evidence.
- `native/run.py`: task-local stdlib runner for build/test/release with explicit external DerivedData/packages/module caches. It pins the narrow simulator and uses the isolated xctestrun for tests. Extend its test selection for the new UI class before running that suite.
- `native/DerivedData/Build/Products/Roadwarden-isolated.xctestrun`: test host has `--ironroad-ui-smoke`; new UI tests explicitly launch `--ironroad-roadwarden-proof`. Recreate the isolated descriptor after build-product path changes; do not run tests against a live configured app.
- `native/capture.py`: deterministic fixture captures, six-second settle, hash-verified transfer from approved simulator staging to SSD. It does not drive a real event or constitute a motion recording.
- `native/*.log` / `*.xcresult`: native build and focused execution evidence.
- Durable source pack: `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-24-roadwarden-finish`. `tools/art/roadwarden/export.py` takes that directory. `validate.py` checks delivered ICC/alpha/dimensions/hashes.

## Storage and cleanup

SSD UUID verified `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`; initial free space 416 GiB external / 32 GiB internal. Xcode/Swift outputs and caches are explicitly external; rebuildable directories only are excluded through Time Machine. Worktree, unique art and reports remain included.

CoreSimulator cannot create device data or screenshots directly on the SSD (Cocoa 513/POSIX 1). Ollie explicitly approved up to **4 GiB growth** under `/Users/olliepage/Library/Developer/CoreSimulator`. Baseline was **7,099,504 KiB**. The owned narrow device is `1FC27E2D-2106-497E-A951-2146F0F04FA8` (iPhone SE 3rd generation/iOS 26.5). Shut it down at handoff; do not shut down other tasks' Watch/phone devices. Every screenshot staging file is copied, hash checked and removed immediately. New ImageGen extracts (3,454,916 bytes total) were similarly moved to the durable SSD library under the earlier approved image staging exception; no new generated originals remain internally.

Internal free space fell below the 30 GiB warning threshold during compilation; macOS VM storage measured 15 GiB, while our simulator remained within its explicit cap. Do not clean other tasks' active state or infer deletion authority. Retain source, PR, captures and reports. Current build/cache output is reusable for the next pass; after accepted completion and no active users, successful rebuildable output may expire after 48 hours. Keep unresolved failure evidence until resolved and then 14 days, and small receipts at least 90 days. No whole-state diagnostic copies were made.

Final receipt: 26 capture hashes verified; final 17 native checks passed after the stamp change; owned SE shut down. Scratch 6.0 GiB, review pack 23 MiB, art catalogue 23 MiB. CoreSimulator 9,772,700 KiB (2.55 GiB growth from baseline, within the 4 GiB exception). Free space 403 GiB external / 24 GiB internal. See the review receipt for reproducible evidence.
