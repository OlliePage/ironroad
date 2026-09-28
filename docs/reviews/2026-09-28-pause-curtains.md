# Pause curtain prototype — 28 September 2026

Status: artwork and animation are **unapproved**, prepared for owner review in an isolated branch. Nothing merged, deployed or installed on a physical phone.

Ollie commissioned a working curtain and explicitly clarified that the artwork must be seen working before approval. AD-037 records a proposed candidate, not appearance acceptance.

Ollie reviewed the first native video: the movement was liked, but the notice was too large and wordy, and the two leaves needed a visible natural parting. The revision reduces the notice to a small tag with a local day/month and adds distinct, slightly uneven inner edges. Final appearance acceptance remains pending.

The current v4 motion study uses a flat 1024 × 1536 midnight-blue pinprick texture, with a different half mapped onto each curtain leaf. This is a provisional material for demonstrating motion; Ollie has not selected a star treatment. The previous burgundy source and all eight star concepts remain archived. Native linen-tag text and controls remain independent of the artwork.

The Metal renderer projects the flat material into increasingly narrow folds rather than uniformly scaling a pleated photograph. Stars stay bound to the material coordinates; fold lighting deepens during gathering. A 14% gathered bundle slips beyond the outer edge near the end. Opening takes 2.15 seconds and closing 1.90 seconds, with a 60 ms stagger. The 236 pt tag, short local date and uneven narrow centre gap remain. There is no idle animation; Reduce Motion, backgrounding and Low Power settle directly. This is an illustrated material projection, not a physical cloth solver.

The integration responds only to confirmed pause/resume mutations. Cached, foreground and account-restored states settle without replay. Expiry uses remaining allowance and the UTC year boundary. Last-known data is labelled unconfirmed. Failed Resume retains the last-known closed presentation without claiming the server accepted it. Workouts and rewards continue; only skill decay pauses.

The DEBUG display fixture launches with `--ironroad-pause-curtain-proof`, isolated from authentication, Health and live mutations. Add `--pause-curtain-sequence` for opening/closing, or `--pause-curtain-largest-text`, `--pause-curtain-reduce-motion`, `--pause-curtain-error` and `--pause-curtain-saving` for edge states. The tap target and counter are enabled only by `--pause-curtain-interaction-test`; ordinary visual previews have no test notice over the world.

## Validation

- Pure presentation policy: 7 focused tests, including malformed allowance, expiry, cache trust and year boundary, passed after failing first.
- Independent source review found a misleading error-fixture assurance; aligned the fixture with the real unconfirmed failure state.
- Native iPhone simulator build passed. All 8 store tests, 3 native fixture UI tests and an existing root navigation smoke test passed after reconciling current master. The account-switch test now exercises the real saved connection transition; no production change was needed for that test correction. UI checks cover covered-world tap blocking, Resume restoring world taps, navigation above the closed curtain, and largest Dynamic Type with reduced motion.
- Native v2 motion and closed/open captures are retained in the archive. The smaller tag and actual seam were visually inspected. This is the exact SwiftUI component in an isolated fixture, not a live account or physical-device demonstration.
- Physical-device appearance, VoiceOver and owner artwork approval: pending.

## Storage and provenance

Exact prompt and runtime-byte SHA-256: `docs/art/pause-curtains/`. Original retained under `/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/pause-curtains/2026-09-28/`.

Builds, dependency downloads, module caches, temporary files and recordings are under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pause-curtains-20260928/`, budget 12 GiB. External UUID verified. Internal free space before work: 219 GiB; external: 180 GiB. Disposable build/cache folders excluded from Time Machine; unique source and media retained.

CoreSimulator refused an external device set with NSCocoaErrorDomain 513 / NSPOSIXErrorDomain 1. Reused the existing generic iPhone 17 Pro simulator at `/Users/olliepage/Library/Developer/CoreSimulator/Devices/129905DB-3F59-4F09-9A40-3AB5D96E3C85`; no runtime installed. Estimated additional app/test sandbox storage: 200 MiB. Device data remains OS-managed; captures are external.

## Final evidence

- Preview: `/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/pause-curtains/2026-09-28/curtain-preview-v4.mp4`
- Original native capture and SHA-256 receipt: `curtain-motion-v4.mp4`, `capture-receipt-v4.json` in the same archive. The first candidate is preserved separately.
- Focused native result: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pause-curtains-20260928/pause-tests-postmerge.xcresult`.
- Art pipeline passes. Xcode project regeneration reproduced byte-for-byte; its 5 script tests pass. Release JSON dates and note lengths pass.
- Build output 1.70 GiB; own initial package fetch/cache about 378 MiB combined; screenshots and original recording about45MiB. Exact pinned dependencies reused from the existing external `ironroad-spm-packages` cache. Internal free space remains219GiB. Detailed ownership/retention in the adjacent scratch storage receipt.
- CoreSimulator also refused direct SSD media capture and screenshot stdout. Task-specific files under `/private/tmp/ironroad-pause-curtains-20260928-*` were used briefly, copied and byte-verified externally, then removed. Largest temporary recording27,876,922 bytes. No generated media remains internally.

Merge and deployment remain on hold for owner appearance approval.

The combined root view separates layout and lifecycle into two opaque expressions to stay within SwiftUI type-checking limits. Modifier order and state ownership are preserved; independent source review found no issues. The renderer and captured appearance are unchanged by the upstream reconciliation.

The v3 preview removes the DEBUG-only “The world waits” tap target and counter from owner review. It was never a fading player notice. Artwork, tag and movement are unchanged. Closed and reopened native captures confirm the visual preview is clear; prior candidates remain archived.

For the v3 fixture correction, the native build and all 3 curtain UI checks passed again (`pause-tests-preview-clean.xcresult` in the task scratch directory). Art validation and whitespace checks pass. No player release note is added for this DEBUG-only preview change.

## V4 folding motion verification

- Owner direction: fully extended cloth should have few folds; the animation should create the folds as it gathers and run more slowly. Pinprick artwork remains provisional, not owner-selected.
- Native build-for-testing passed, including the new Metal shader. All 4 curtain UI tests passed in `pause-tests-folding.xcresult`, including opening interrupted by closing without stale overlay removal, then Resume restoring world taps.
- Six portable numerical tests exercise the exact header used by the Metal renderer: flat identity, monotonic projection, nonuniform compression, inverse round-trip, full viewport clearance, and bounded progress. The nonuniform test failed against uniform compression before implementation; red/green logs are in task scratch. Run with external `TMPDIR`: `python3 tools/art/tests/test_curtain_fold_math.py`.
- Native recording inspected across opening, gathering, closed and reopened frames. Independent integration review found no blockers. Shader sampling is bounded to each leaf, with alpha preserved at the animated edge.
- The inverse projection uses 12 bounded steps per visible pixel. Physical-device frame pacing, thermal cost, VoiceOver and owner appearance/motion acceptance remain unverified. No claim of physical-device qualification is made.
- V4 media and SHA-256 capture receipt live in the existing external archive. Original generated material and exact prompt are retained there, with `night-flat-study.provenance.json` recording provisional status in the repository.
