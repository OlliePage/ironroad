# Selected lift artwork qualification

Qualified on 18 October 2026. Runtime, visual and cleanup evidence is recorded below; merge and deployment remain separate states.

Scope is the twelve exact AD-045 selections only. Production activation, welcome artwork, physical Watch acceptance and links/QR are excluded. Calf Press, Deadlift High Pull and other held neighbours remain unadopted.

ART means `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-approved-lift-art-12`. Current source is `b010daba0f099a4b0c282bcd620dc91f3444e17e`, branch `codex/approved-lift-art-12-20261016`. `ART/source-freeze-v9-committed.json` binds 1,882 inputs, SHA256 `1d76f574424081f9ce25aa258d7e0c524353fdf8aab38ec758e7982536ddb54a`. External adapters have separate exact-byte bindings.

## Current gates

| Gate | Actual evidence | Status |
|---|---|---|
| Approvals, exports and core coverage | Exact12 Git masters/prompts; deterministic RGBA64 hard-alpha exports; unchanged tests-first core tests | PASS |
| Host integration | 4,180 tests / 494 suites at `56436fd1`, reviewed equivalence to `b010daba` | PASS with stated reuse |
| Current source checks | Six steps at `b010daba`, all 1,882 inputs unchanged, CLEANED / exit 0 | PASS |
| Watch installed control | Actual1/1 test, complete v3 evidence, CLEANED / exit 0 | PASS at `75e30e79`, reused |
| Watch artwork/visuals | Exact24 originals; both independent visual reports complete | PASS at `75e30e79`, reused |
| Phone full32 contract | Both catalogue builds, bundle3/3, UI3/3, exact32 originals; complete independent visual review | PASS at `b010daba` |
| Combined native evidence/resources | Selected native proof12,270,233 bytes, index58,668 bytes; all owned native resources cleaned | PASS |

## Tests-first and source boundary

Actual RED is run `01fcf270-9772-4ee0-88b3-97ca089c1bec`, `ART/approved12-core-red-quiescence-20261016.json`: all three artwork tests ran, the two selected-coverage/gap checks failed as expected and held-neighbour protection passed. It ended CLEANED, primary/exit 1, no cleanup/evidence errors. The preceding infrastructure attempt ran no tests. Current `Tests/IronroadCoreTests/ApprovedHeldLiftArtworkTests.swift` still matches its RED SHA256 `967a6c9e0dfddc544a1bf6e64cac11e6bba9348a3558cf5ac64c7ea3d7a56a48`.

`ART/approved12-host-v7-20261018.json`, run `ef7043af-5323-4774-9198-8f26eb22e86e`, records 4,180 tests in 494 suites passing at `56436fd130458f0f9f7f9e5acdce8d5c9d496e4c`, including the unchanged artwork tests. Inputs remain unchanged; lifecycle is CLEANED, primary/exit 0, no cleanup/evidence errors. This is **not** a new full-host execution at `b010daba`.

`ART/host-watch-equivalence-v9.json` records independently reviewed reuse. Only `Tests/iOSUITests/IronroadApprovedLiftArtworkAcceptanceTests.swift` differs from the host-tested freeze; 1,881 of 1,882 inputs are identical. Its current SHA256 is `3fb4fe7a37aa4095e928513d6556faf8c1d4d8b175786b6663a5785af66a9909`. This test file is outside SwiftPM targets. App/package/compiler inputs and broad scan tokens are unchanged; branding is rechecked. Watch app/test/project/catalogue inputs are unchanged from actual execution at `75e30e79`, so no new Watch run at `b010daba` is claimed.

Actual source run `60075fe5-e892-4dd0-8e2f-ed15dc69a1e7`, `ART/approved12-source-v9-20261018-bcbd1c77b068490384c90ce0a48261f9.json`, passes all six steps: five generator regression tests, art validation, two normalised project regenerations, branding validation and whitespace checks. Every step preserves all 1,882 inputs/project bytes. Lifecycle is CLEANED, primary/exit 0, zero cleanup/evidence errors.

## Watch execution and visual acceptance

The committed `IronroadWatchUITests` target and shared `IronroadWatchUIAcceptance` scheme have been compiled and used by installed simulator tests. They include the level-up control and `IronroadApprovedLiftArtworkWatchAcceptanceTests`; they are no longer an external-only draft.

Qualified control run `38863293-68ed-48b5-b320-d9b853e22822`, `ART/approved12-watch-control-v3-20261018-01.json`, passes one actual test with complete evidence: CLEANED, primary/exit 0, zero cleanup/evidence errors, unchanged inputs.

Artwork run `c4f1d2f5-cfdc-4cf1-b50f-fe2561eae68b`, `ART/approved12-watch-art-v3-20261018-01.json`, passes its one method: twelve real workout-row/detail navigations and exact 24 original PNG/provenance pairs, no failures/skips. It is bound to the same approved source as the qualified control. Lifecycle is CLEANED, primary/exit 0, zero cleanup/evidence errors and unchanged inputs. Exact owned Watch UUID: `192633C0-19CA-4D5F-A8A7-64910AADC781`, watchOS26.5/build23T570/arm64; summary model Apple Watch SE, with separate registration proof of the assessed SE40mm second-generation type.

Original 324×394 PNGs show the actual 162×197pt viewport, 26pt row pictures and 34pt detail heroes. `ART/evidence/c4f1d2f5-cfdc-4cf1-b50f-fe2561eae68b/watch-art-capture-manifest.json` has no errors. `ART/watch-visual-review-first6.json` and `ART/watch-visual-review-last6.json` together cover all 24 originals and verified hashes/provenance. All selected pictures, equipment/support and limbs survive without artwork clipping or visible alpha matte/fringe. No artwork blocker was found.

Existing compact hero-label limits remain recorded: Burpee Broad Jumps shows `BURPEE / BROAD JU...`; Burpee Over the Bar shows `BURPEE / OVER THE...`. Their workout rows retain full names. The over-bar figure is optically smallest because its equipment spans the frame, but the action remains distinguishable. These existing layout limits do not block artwork acceptance. The last-six reviewer passes all 12 images without actionable issues. Static simulator acceptance does not establish physical-device, motion or sustained-performance qualification.

## Phone execution and visual acceptance

Run `0e054ae7-b389-4e28-bca7-500ee38f4804`, `ART/approved12-phone-v9-readiness-20261018-01.json`, passed at `b010daba`/v9 in359.520 seconds. Both IronroadWatch catalogue build and Ironroad build-for-testing passed. The actual image-bundle suite passed3/3; the installed-app UI suite passed3/3, with no failures or skipped tests. All32 full original1206×2622 PNGs came from the same owned iPhone17Pro, UUID `8240FFCD-EBE6-4245-9AC8-6A451DB8EBCF`, iOS26.5/build23F77/arm64.

The two exact16-name partition manifests have no errors: twelve workout row/detail pairs, both legitimate Log row/record pairs and both legitimate skill row/record pairs. Real taps reached the matching record/detail destinations. The corrected skill test selects the visible unique lift-name button after bounded reveal; all app and artwork bytes remain unchanged. No synthetic lifting skill was assigned to the other ten templates.

`ART/phone-visual-review-A-v9.json` and `ART/phone-visual-review-B-v9.json` cover all32 original PNGs, hashes, provenance and geometry. Both reviewers found no actionable artwork, equipment/support, limb, clipping, alpha-fringe, label or destination-content issue. Root directly reviewed eight representative originals, including all four previously missing skill views. This is static simulator artwork acceptance, without a physical-device or sustained-performance claim.

The exact source identity and all1,882 inputs remained unchanged. The common lifecycle ended CLEANED, primary/exit0, zero cleanup/evidence errors; all28 owned process groups stopped, eight disposable paths and the owned Phone profile were deleted.

Exact-owned supported `simctl bootstatus UUID -b` ran before bundle/UI phases, each followed by fresh Booted inventory. It is a controlled readiness qualification; the underlying cause of earlier preflight Busy failures remains unproven. No arbitrary sleep, runtime substitution or automatic UI retry was introduced.

## Current evidence accounting

`ART/accepted-proof-v9-index.json` enumerates exact paths, bytes and SHA256s. Phone native exports are8,441,759 bytes; Watch native exports1,468,489 bytes. Diagnostics, control and selected native source/provenance/review receipts total2,359,985 bytes. The selected native proof totals12,270,233 bytes; its58,668-byte index brings this to12,328,901 bytes, within all unchanged112/16/4/132MiB category/aggregate caps. Final small metadata receipts fit the remaining provenance allowance.

The current three runtime/control export directories alone total10,444,151 bytes, including all56 artwork originals and two control images. Host/source/RED evidence retains its separately executed lifecycle export bounds and is hash-referenced by the index; it is not recopied as native screenshot evidence. Historical failed capture sets do not supply acceptance.

Both Watch runs also ended CLEANED/exit0 with zero cleanup/evidence errors, all owned process groups stopped and both created pair profiles deleted. No build/test binary or owned simulator profile is retained. The index names the selected audit evidence and its90-day review date; borrowed SourcePackages and unknown legacy resource identities remain protected under their separate receipts.

## Small failure history

| Prior attempt | Actual result | Disposition |
|---|---|---|
| Phone `cf48b49d`, `5c19ae97` | Builds/bundle pass; preflight Busy, zero UI tests/captures; exit65/CLEANED_EVIDENCE_INCOMPLETE | Cause unproven; post-command NOTBOOTED also occurs after successful launch. |
| Phone `c49e9feb` | UI launches, 25 captures; internal canonical-key Log/skill selectors fail | Public-key selectors corrected; partial review cannot clear missing surfaces. |
| Phone `ca7c205e` | 28 captures; workout/detail and both Log pairs pass; four skill captures missing; UI 2/3, exit 65/CLEANED_EVIDENCE_INCOMPLETE | Remaining skill selector corrected for fresh v9; app behaviour unchanged. |
| Watch v2 `739425ca` | Actual1/1 passes; model-summary export binding fails; primary 0/final 1/CLEANED_EVIDENCE_INCOMPLETE | v3 separately qualifies complete evidence; v2 result is preserved. |

Listed terminal attempts have zero cleanup errors. Their original outcomes remain recorded; failure alone is not a hold on disposable profiles/builds.

## Fixtures and exact capture contract

The twelve approved IDs are BB792A36,115CC72C,86B00DDE,D3095577,0E4523F4,F51D9080,B3B1D947,062AB91A,7DA843A3,50C613D0,BE3615CF,F3717B0E. Unknown/missing IDs are refused. Approval remains for exact Git masters/prompts and deterministic shared exports; runtime images do not expand selection.

Both platforms use `--ironroad-selected-art ID`. Phone adds `--ironroad-diaries-review-lifts` and workout/log/skill surface. Shipping screens receive immutable sample requests, without replica artwork components. Only Wrist Roller/forearms and Seated Calf Raise/calves accept lifting Log/skill routes; the other ten receive no invented lifting skill. Real taps must reach their own record/detail. Fixtures use no stored credentials, live refresh or WatchConnectivity; injected `.invalid` reads are never saved, no write key exists and pause access returns nil. Sets are unscored; no account, reward or selection is written. Normal production construction/unselected review fixtures are unchanged. Farmers Walk retains carried-weight semantics without claiming a weight/repetitions payload.

Watch adds isolated `--watch-master-proof receipt`, matching the selected workout and shipping views. Phone requires 24 workout/detail + 4 Log/record + 4 skill/record = 32 originals; Watch requires 12 row/detail pairs = 24. Every full PNG retains exact ID, platform/surface, launch arguments, source/device/OS binding, dimensions/bytes and SHA256. No crop, resize or re-encoding. Source/contact sheets, bundles and level-up controls cannot replace these views.

## Resource and evidence limits

The existing common lifecycle owns exact run/path/device/PID-birth identities, leases, concurrent reservations and terminal cleanup. Phone keeps 64/60GiB internal and 130/110GiB external admission/poll floors, 12GiB assessed internal growth and48GiB external native envelope. Watch accounts for its pair plus outstanding Phone/foreign/protected reservations; conservative internal admission starts 76GiB plus additional assessment. Parallelism follows measured capacity.

Relocatable build/package/result data stays on verified SSD scratch. Record unavoidable internal simulator use. Every terminal path stops/verifies only owned groups, exports bounded useful evidence and deletes owned disposable profiles/build outputs. Borrowed/shared, active, unknown-owned and independent holds remain protected. Retain small receipts separately from disposable bulk.

Caps remain Phone 112MiB + Watch 16MiB = native 128MiB, derivative/provenance 4MiB, aggregate 132MiB. Diagnostics consume 256KiB inside that 4MiB, leaving 3.75MiB: at most 240KiB log + 16KiB total provenance, with readiness inside the same 16KiB. Phone-A/B each retain 16 fixed names/56MiB; Watch 24 names/16MiB. Core maximum 64MiB per callback stays unchanged. Enforce actual cumulative unique bytes; export selected evidence only, never a whole xcresult/profile/archive.

The final QA/roadmap commit must preserve all executable, test, project and catalogue hashes from these tested heads. Root records and independently reviews that metadata-only equivalence before exact-head merge. No production deploy, activation or TestFlight upload is authorised.
