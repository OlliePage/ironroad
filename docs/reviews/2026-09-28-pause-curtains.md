# Pause curtain prototype — 28 September 2026

Status: artwork and animation are **unapproved**, prepared for owner review in an isolated branch. Nothing merged, deployed or installed on a physical phone.

Ollie commissioned a working curtain and explicitly clarified that the artwork must be seen working before approval. AD-037 records a proposed candidate, not appearance acceptance.

Ollie reviewed the first native video: the movement was liked, but the notice was too large and wordy, and the two leaves needed a visible natural parting. The revision reduces the notice to a small tag with a local day/month and adds distinct, slightly uneven inner edges. Final appearance acceptance remains pending.

The candidate uses one 1024 × 1536 burgundy velvet panel mirrored into two native SwiftUI leaves. Native linen-tag text and controls remain independent of the artwork. The panels compress towards the edges with weighted timing and a 60 ms stagger. The 236 pt tag shows only the title, a local day/month, and Resume. Each inner hem has a different subtle resting curve, leaving a narrow real gap onto the underlying world. There is no idle animation; Reduce Motion, backgrounding and Low Power settle directly.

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

- Preview: `/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/pause-curtains/2026-09-28/curtain-preview-v3.mp4`
- Original native capture and SHA-256 receipt: `curtain-motion-v3.mp4`, `capture-receipt-v3.json` in the same archive. The first candidate is preserved separately.
- Focused native result: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pause-curtains-20260928/pause-tests-postmerge.xcresult`.
- Art pipeline passes. Xcode project regeneration reproduced byte-for-byte; its 5 script tests pass. Release JSON dates and note lengths pass.
- Build output 1.70 GiB; own initial package fetch/cache about 378 MiB combined; screenshots and original recording about45MiB. Exact pinned dependencies reused from the existing external `ironroad-spm-packages` cache. Internal free space remains219GiB. Detailed ownership/retention in the adjacent scratch storage receipt.
- CoreSimulator also refused direct SSD media capture and screenshot stdout. Task-specific files under `/private/tmp/ironroad-pause-curtains-20260928-*` were used briefly, copied and byte-verified externally, then removed. Largest temporary recording27,876,922 bytes. No generated media remains internally.

Merge and deployment remain on hold for owner appearance approval.

The combined root view separates layout and lifecycle into two opaque expressions to stay within SwiftUI type-checking limits. Modifier order and state ownership are preserved; independent source review found no issues. The renderer and captured appearance are unchanged by the upstream reconciliation.

The v3 preview removes the DEBUG-only “The world waits” tap target and counter from owner review. It was never a fading player notice. Artwork, tag and movement are unchanged. Closed and reopened native captures confirm the visual preview is clear; prior candidates remain archived.

For the v3 fixture correction, the native build and all 3 curtain UI checks passed again (`pause-tests-preview-clean.xcresult` in the task scratch directory). Art validation and whitespace checks pass. No player release note is added for this DEBUG-only preview change.
