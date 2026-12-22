# Inventory and Log placement — 30 September 2026

## Owner correction and implementation

Inventory must contain only the inventory. The owner rejected the Bag/Pets/Log strip and directed pet and item records into the existing main Log. The prior code explicitly treated placement beside the inventory as an assumption; that wrapper and those comments are removed, and the current app spec is corrected.

[ASSUMPTION] The chosen grouping is Log → Workouts / Lifts / Collections, with Item Collection and Pets links inside Collections. This was the recommended optional layout offered during implementation; no contrary answer was received. The owner’s explicit requirement is inventory-only Inventory and records under the main Log.

Inventory now directly hosts `PhoneInventoryScreen`. Collections links to the existing `PhoneItemLogScreen` (which already includes pet discoveries) and `PhonePetsScreen` (which retains active-pet selection). This moves access, not data. The root owns the same store instances and all existing initial refresh, foreground activation, account-cache isolation and stale-response guards. The Log NavigationStack still resets on configuration version changes; pushed collection views and their detail sheets belong to that stack. The established first-push modifier supplies Back. Pull-to-refresh on Collections refreshes the two collection stores; workout/lift refresh behaviour is unchanged.

Update, 22 December 2026 (`sh-detail-screens`): Collections is now one page, the item log with the pets below it (`PhoneLogCollections`). An item or a pet opens in place of that page, inside the same panel, and nothing is pushed or presented as a sheet. `PhoneItemLogScreen` and `PhonePetsScreen` no longer exist; their files keep the tiles, cards and detail pages.

This PR also includes the identical root navigation-bar correction from PR #255, to keep the new Log controls out of the redundant native bar. Neither PR needs the other’s branch. The SSD path/UUID correction in the paired instruction files is identical to PRs #254/#255. Release notes dated 30 September should be combined into one date entry when integrating these concurrent PRs.

## Original source-only verification

- `IronroadCore`: native iPhone Simulator SDK module compilation passed for all 141 source files, targeting iOS 18 with Swift 6.
- `Ironroad`: native iPhone Simulator SDK module compilation passed for all 178 app/shared source files, with DEBUG and testability enabled. This confirms source type checking; it is not an Xcode app build, resource/link/signing test or runtime acceptance.
- The app compile emits an existing actor-isolation warning in unchanged `AvatarProofConfiguration.swift`; no compiler errors remain.
- Updated `IronroadUISmokeTests.swift` type-checks against the same SDK and XCTest Swift overlay. It asserts all 28 inventory slots are hittable and old tabs absent, then exercises Collections → item record/Pets → Back, Workouts/Lifts and reopening Inventory/Log.
- The native tests have not executed. No red/green behavioral result or visual acceptance is claimed. Xcode’s first-launch check exits 69 on this host; no setup/runtime installation was attempted.
- Art, brand, release-log shape/order/length, roadmap and whitespace validation passed.
- Independent source review found no blocking navigation/account-isolation issue. Its test-coverage note was addressed by checking every inventory slot, rather than just the endpoints.
- Shared domain/store source and shared Swift tests are unchanged from the previous task’s verified revision `b70bf976` (3,360 shared tests passed). That result is background evidence, not qualification of these new native routes, so the unrelated suite was not repeated.

Initial compiler setup attempts are retained: the first app check correctly refused a source edited while compilation was running; the stable-source rerun passed. The first UI-test check lacked the platform XCTest Swift overlay search path; adding the installed SDK’s supported `Developer/usr/lib` include path resolved it. No source was changed to work around those tool invocation issues.

Merge hold: run the updated native smoke test, verify readable Collections controls at narrow width and accessibility sizes, item and pet screens/Back, active-pet selection, account switching while a collection detail is open, pull refresh and inventory item interactions. Confirm all slots fit now the tab strip is gone. No merge, installation or Watch navigation changes occurred.

## Original source-only artifact receipt

Owner: this Codex inventory-log-placement task; branch `Codex/inventory-log-placement`, base `d76d4a07`.
Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/inventory-log-placement`.
Scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-inventory-log-placement`.
The verified mounted volume is writable with UUID `F4A058E2-EB97-4268-A3B0-E4D8147C3AD2`. Initially 908 GiB external and 75 GiB internal free. Expected peak growth: about 1 GiB checkout plus up to 1 GiB native compiler output. Compiler output/module cache and per-process TMPDIR are explicitly external. `native/` is excluded through tmutil; the worktree and unique evidence remain included.

Exact commands, source counts and exit codes are in `native-checks.json` and `ui-test-check.json` in scratch. Logs are adjacent. No diagnostic source/state copies, new environments, packages, runtimes or generated media were created. The worktree creation log is a small control log retained in this thread’s preceding `sh-log-tab-blur` scratch directory; it contains no source data.

Retain the worktree and compilation outputs pending native qualification, review by 14 October 2026; owner resumes native checks when Xcode is available. Retain small receipts and this report for at least 90 days. Roadmap state travels in the PR, not direct to master; legacy Claude artifact publication is unavailable.

Final measured storage:

```text
938M	/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/inventory-log-placement
218M	/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-inventory-log-placement
Filesystem        Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s1s1   228Gi    13Gi    74Gi    15%    484k  775M    0%   /
/dev/disk5s1     931Gi    24Gi   907Gi     3%    404k  9.5G    0%   /Volumes/1TB_SSD_Storage
```

Internal free space moved from about 75 to 74 GiB during the run. The internal SwiftPM cache and Xcode DerivedData were checked and both remain 0 bytes; no task output fallback was identified. The remaining system-wide free-space variation is unattributed.


## Native qualification follow-up

The original Xcode first-launch hold above has been superseded: the parent backlog qualification executed `testCollectionsAndPetsBelongToLogAndReturnToTheirSection` on the unchanged app revision `23d39777` on iPhone 17e / iOS 27, with one test and zero failures. The result bundle is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-native-20260930/pr256-checked.xcresult`.

The follow-up uses the existing branch in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/Codex/collections-native-qualification/ironroad` and adds focused UI tests for the Collections routes with the largest preferred accessibility content-size launch setting and inventory equipment-menu availability/cancellation. Production behaviour and the existing fixture seams are unchanged. The paired `AGENTS.md` and `CLAUDE.md` now again require the currently authorised 2 TB SSD and UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`; the original receipt above describes a different historical host and does not authorise present writes to that drive.

An independent read-only reviewer found no concrete blocker in the added tests. The reviewer correctly noted that a preferred content-size launch argument is not an assertion of the effective content-size category and non-overlapping frames do not alone prove unclipped labels. Simulator captures must be reviewed separately, and neither UI assertions nor a screenshot establish physical-device or VoiceOver acceptance.

Scratch and exact invocation: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/collections-native-qualification/`, `run.py` and `receipt.json`. The assigned simulator is iPhone Air / iOS 27 (`531DEA4C-553E-45AE-8F78-CCFC2459151E`). All DerivedData, package checkouts/cache, module cache and process temporary files are explicit external paths. The first dependency-resolution attempt failed with a partial swift-nio download (`early EOF`) before compilation and was stopped. Its log and result remain retained. A bounded private copy of the parent's already resolved package directory (758 MiB, budget below 1 GiB) is recorded in the receipt; the retry disables automatic package resolution and uses resolved package versions only. No real account, remote application endpoint, HealthKit data or production mutation is used by the selected tests.


### Observed native results

- `collections-v2.xcresult`: 18 tests, 17 passed and one failed. All 13 native store tests passed (`PhonePetStoreTests` 3; `PhoneItemLogStoreTests` 10). Four UI tests passed: normal Collections navigation, preferred accessibility XXXL navigation, item-menu actions/Cancel, and inventory drag/swap/outside-grid cancellation.
- The remaining grid test timed out at the unchanged Skills prayer accessibility query (`IronroadUISmokeTests.swift:120`), before opening Inventory; it did not fail a grid assertion. Xcode then started a 600-second `simctl diagnose` collection. After more than five minutes and 30 GiB external free space, only that owned diagnostic child was terminated; Xcode finalized the result with exit 65. The failing result and logs are retained.
- `grid-retry.xcresult`: the unchanged grid test reran alone using `test-without-building -collect-test-diagnostics never`, passing with one test, zero failures and exit 0 (45.461 seconds Xcode test timing). All 28 slots were hittable, old inventory tabs absent, and grid-height assertions passed. No test or application code was changed between the timeout and retry.
- Thus 18 unique selected native tests have passing evidence across the initial run and isolated retry; this was not an entirely green single batch. `result-v2.json` and `grid-retry.json` retain the exact commands, elapsed times and exit codes. The tested production app is unchanged from `23d39777`; this follow-up changes only two UI-test files, paired instructions and qualification/roadmap records.
- Exported captures are in `captures/` and `grid-captures/` with manifests. Visual inspection confirms all seven inventory rows fit, the equipment menu is readable with all four actions, and Item Collection/Pets cards remain readable and separate with the XXXL preference. The existing outer shell's Adventure Log heading and several navigation labels truncate under that preference; whole-shell accessibility acceptance remains open. iPhone Air is not a narrow-width qualification device.
- Art, brand, generated-roadmap freshness, paired-instruction parity and whitespace checks pass. Independent review found no blocking issue in the two added tests. Shared/server suites were not repeated because their source is unchanged.

### Nonblocking release follow-ups after integration review

The current merge review treats these as nonblocking release follow-ups, not additional merge gates: verify narrow-width rendering, populated item/pet screens, selecting a pet through its sheet, pull-to-refresh through the Collections gesture, and switching accounts while a pushed collection screen/detail is open. Store tests prove model-level selection, refresh and isolation, not those combined native gestures. Item-menu presence, Cancel and drag are proved; Equip/Drop/Examine effects are not. No physical-device, VoiceOver, paired-Watch, install, merge or deployment acceptance is claimed.

### Follow-up storage and retention

Final task scratch is 2.5 GiB and the worktree 938 MiB. Final measured free space: external 141 GiB, internal 202 GiB. Xcode temporarily allocated about 37 GiB in external `DerivedData/CompilationCache.noindex` despite the disabled compilation-cache setting; that allocation was released by Xcode after the run. The lowest observed external headroom was 30 GiB. Other concurrent processes account for unassigned system-wide variation; no task output fallback to internal storage was identified.

Retain this run's failed and passing result bundles, captures, logs and dependency copy pending PR acceptance, review by 14 October 2026. No task artifacts or copied dependencies were removed. The receipt lists source, measured copy budget, owner, purpose and hold; small reports are retained for at least 90 days. The parent backlog task owns canonical roadmap publication; no direct master push occurs from this qualification worker.

Runtime warnings retained: the original `collections-v2.xcresult` summary contains two SwiftUI warnings, “Publishing changes from within view updates is not allowed, this will cause undefined behavior.” The isolated grid retry summary reports none. Their origin was not isolated or fixed in this qualification; absence in the retry does not establish resolution. This remains a recorded diagnostic follow-up; subsequent integration review found no blocking navigation defect. The follow-up merges roadmap-only master `7800e910`, retaining every node and the union of `go-prod-ready.depends`; no tested application or test source changes during that integration.


## Merge qualification after #254, #190 and #255

Normal merge `de5a69966226e780ef5dc5d6f21ca3618fa4e76f` incorporates master `a66da83935be736ca7fb6217c3f9e83a265db2e5` after the widget, reroll and Log fixes. The 30 September release entry preserves all three notes, all 456 roadmap nodes remain, and `go-prod-ready.depends` retains the combined dependencies. Independent read-only integration review found no blocker: the same root-owned stores and account identity reset remain; Inventory directly hosts its existing grid/callbacks; the Log has exactly one root navigation-bar hiding modifier.

The actual combined app was rebuilt and exercised on the same isolated iPhone Air / iOS 27 simulator, reusing external DerivedData and resolved packages with verbose diagnostics disabled. `combined-master.xcresult` reports six tests: five passed, one XCUITest accessibility-snapshot timeout. The passing checks are inventory drag/swap/cancellation, item menu/Cancel, #255's real-shell Workouts/Lifts switching/reopening test with Collections present, accessibility-XXXL Collections routes, and all 28 inventory slots. The normal Collections test completed both pushed pages/Back and Workouts/Lifts checks before the snapshot request for Inventory timed out. The unchanged test then passed alone against the same built app in `combined-route-retry.xcresult`: one passed, zero failed/skipped and zero runtime warnings. No test or app edit separates those runs. All six combined behaviours have passing evidence; the original failed batch remains retained rather than described as entirely green.

The combined initial result contains three SwiftUI publishing-during-view-update warnings. Legacy result metadata attributes them to the inventory drag test, inventory menu test and the #255 shell test, all using the existing inventory-review fixture. Collections tests have no attributed warning; no baseline equivalence or warning fix is claimed. These are recorded diagnostic follow-ups, with no navigation defect found by source review or the isolated rerun. The unchanged 13 store tests were not repeated; their preceding native pass remains applicable.

The required code-merge checks are now met. Physical-device, narrow-width, broader accessibility, populated selection/refresh gestures and real account-switch acceptance remain explicitly nonblocking release follow-ups under the current instruction to complete the merges. They do not reverse the already proved route/store/grid behaviour, and do not claim device or production acceptance. Brand, art, generated-roadmap freshness and whitespace validation passed after reconciliation. The parent owns the GitHub merge and serialized roadmap publication.

Exact invocation, source SHA and exits: `combined-master.json`, `combined-route-retry.json` in the existing task scratch. Final measured scratch is 2.6 GiB, external free 139 GiB and internal free 200 GiB. Both result bundles and logs remain retained with the existing 14 October review deadline; no new source copy, cache root or internal fallback was introduced.
