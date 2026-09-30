# Approved pause curtain integration — 28 September 2026

Status: **Ollie approved native v7 artwork and motion** ("Yeah that looks great") and requested full app implementation. The real Settings/store/root flow has passed native simulator checks; no physical-phone install or deployment is implied. See [the final integration receipt](2026-09-28-pause-curtains-integration.md).

The approved v7 preview includes the selected celestial tapestry, broad folds, continuous movement and a separate placard entrance 0.5 seconds after closure. AD-037 and the material provenance now record that approval.

Ollie reviewed the first native video: the movement was liked, but the notice was too large and wordy, and the two leaves needed a visible natural parting. The accepted revision reduces the notice to a small tag with a local day/month and adds distinct, slightly uneven inner edges.

The current v7 uses the owner-selected B-v2 celestial tapestry direction: gold compass stars, dotted celestial paths and a navy woven texture. A material rendition extracted from the selected concept completes the pattern under the notice and removes UI. Exact selected reference, owner quote, source attachment, prompt and hashes are retained. Pattern selection and subsequent v7 material/motion approval are recorded separately in provenance.

The renderer gives each closed leaf two broad resting folds, with nonuniform material projection and asymmetric shoulder/valley lighting. The same two folds deepen throughout the pull. Gathering and withdrawal happen together, removing the earlier velocity trough between two separate movement stages. Opening takes 2.60 seconds and closing 2.35 seconds, staggered by 60 ms. Material orientation is preserved across the centre seam. After the trailing curtain finishes closing, the cloth holds for 0.5 seconds before the linen placard fades in over 0.32 seconds. The short local date, narrow natural gap and native controls remain. There is no idle animation; Reduce Motion, backgrounding and Low Power settle directly. This is an illustrated material projection, not a physical cloth solver.

The integration responds only to confirmed pause/resume mutations. Cached, foreground and account-restored states settle without replay. Expiry uses remaining allowance and the UTC year boundary. Last-known data is labelled unconfirmed. Failed Resume retains the last-known closed presentation without claiming the server accepted it. Workouts and rewards continue; only skill decay pauses.

The DEBUG display fixture launches with `--ironroad-pause-curtain-proof`, isolated from authentication, Health and live mutations. Add `--pause-curtain-sequence` for opening/closing, or `--pause-curtain-largest-text`, `--pause-curtain-reduce-motion`, `--pause-curtain-error` and `--pause-curtain-saving` for edge states. The tap target and counter are enabled only by `--pause-curtain-interaction-test`; ordinary visual previews have no test notice over the world.

## Initial implementation validation (historical)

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

- Preview: `/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/pause-curtains/2026-09-28/curtain-preview-v7.mp4`
- Original native capture and SHA-256 receipt: `curtain-motion-v7.mp4`, `capture-receipt-v7.json` in the same archive. The first candidate is preserved separately.
- Focused native result: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pause-curtains-20260928/pause-tests-postmerge.xcresult`.
- Art pipeline passes. Xcode project regeneration reproduced byte-for-byte; its 5 script tests pass. Release JSON dates and note lengths pass.
- Build output 1.70 GiB; own initial package fetch/cache about 378 MiB combined; screenshots and original recording about45MiB. Exact pinned dependencies reused from the existing external `ironroad-spm-packages` cache. Internal free space remains219GiB. Detailed ownership/retention in the adjacent scratch storage receipt.
- CoreSimulator also refused direct SSD media capture and screenshot stdout. Task-specific files under `/private/tmp/ironroad-pause-curtains-20260928-*` were used briefly, copied and byte-verified externally, then removed. Largest temporary recording27,876,922 bytes. No generated media remains internally.

Owner appearance approval was subsequently received for v7. Integration checks and separate physical-device qualification are recorded below.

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

## V5 selected celestial tapestry verification

- Owner selected B-v2 in an attached screenshot, rejecting the pinprick study as too flat with insufficiently visible folds. Selection, exact reference hash and original screenshot are retained with `celestial-tapestry.provenance.json`.
- Closed material now projects into two broad waves per leaf rather than a flat identity. Four wider gathered folds retain a 22% bundle before withdrawing. Six tests pass against the shared shader header; the new closed-fold requirement failed on v4 first (`celestial-fold-red.log`), then passed (`celestial-fold-green.log`).
- Native build and all 4 interaction tests passed in `pause-tests-celestial.xcresult`, covering reversal, tap shielding, restored world taps, navigation and reduced motion with large text. Final lighting-only refinement was rebuilt and recaptured; interaction code stayed unchanged.
- Independent source review found no blockers. Visual review identified even shading in the first pass; the final rendition adds a narrow asymmetric shoulder beside each valley. Native closed and transitional frames were inspected against the selected reference; final owner motion review is still required.
- Art validation, whitespace checks and reproducible project generation (including its 5 tests) pass. Physical-device frame time and VoiceOver remain pending. The projection now uses two sine terms per inverse step; simulator correctness is not device performance qualification.
- Final v5 recording and closed capture are retained in the external archive with `capture-receipt-v5.json`. The first native celestial lighting pass remains in task scratch as `captures/celestial-first-pass.mp4` for comparison. No live pause mutation or deployment occurred.

## V6 continuous pull verification

- Owner reported stuttering, stiffness and excessive waves. Root cause in the geometry: gathering eased to a stop near progress 0.88, then a separately eased offset restarted movement. This compounded the SwiftUI timing curve. Both width and offset now follow the already-eased progress continuously, with no handoff.
- The two broad resting folds persist and deepen; they no longer crossfade into four waves. Lighting remains attached to those same crests. The accepted tapestry material, closed appearance, tag, duration and 60 ms leaf stagger remain unchanged. The inverse solver now evaluates one sine per step instead of two; physical-device performance is still unqualified.
- Eight portable tests passed after the new velocity-trough and persistent-fold requirements failed on v5. Existing monotonicity, inverse accuracy, coverage and material compression checks pass. Red/green logs: `logs/fluid-fold-{red,green}.log` in the task scratch directory.
- Native build-for-testing and all 4 curtain UI tests passed (`pause-tests-fluid.xcresult`). Independent source review found no endpoint, projection or lifecycle blockers. Art validation and whitespace checks pass.
- Recorded the full native sequence without concurrent screenshots, then inspected closed, opening, gathering and reopened frames. Raw variable-rate capture has long gaps at settled states and an initial timestamp discontinuity; the 60 fps review encoding is not physical-device frame-time evidence. Unique v6 raw footage, preview and closed screenshot are retained in the archive with their SHA-256 receipt. Final owner motion review remains pending; nothing merged or deployed.

## V7 separate placard entrance

- Owner asked for the curtain to close first, with the placard put up half a second later. The closing task now waits the trailing leaf's full duration plus 0.5 seconds before the existing 0.32-second placard fade. Opening, curtain motion, artwork and settled/Reduce Motion behaviour are unchanged.
- The cancellable wait prevents a reversed opening from putting the placard up late. The reversal UI check now waits for the deliberately deferred placard to become hittable.
- Native build-for-testing and all 4 curtain UI tests passed (`pause-tests-placard.xcresult`); art validation and whitespace checks pass. Final native appearance and physical-device qualification remain pending owner review.
- Native v7 recording inspected across the fully closed hold and subsequent placard fade. Raw video, review encoding and stable closed capture are preserved with `capture-receipt-v7.json`; prior versions remain retained.
