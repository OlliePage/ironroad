# Inventory and Log placement — 30 September 2026

## Owner correction and implementation

Inventory must contain only the inventory. The owner rejected the Bag/Pets/Log strip and directed pet and item records into the existing main Log. The prior code explicitly treated placement beside the inventory as an assumption; that wrapper and those comments are removed, and the current app spec is corrected.

[ASSUMPTION] The chosen grouping is Log → Workouts / Lifts / Collections, with Item Collection and Pets links inside Collections. This was the recommended optional layout offered during implementation; no contrary answer was received. The owner’s explicit requirement is inventory-only Inventory and records under the main Log.

Inventory now directly hosts `PhoneInventoryScreen`. Collections links to the existing `PhoneItemLogScreen` (which already includes pet discoveries) and `PhonePetsScreen` (which retains active-pet selection). This moves access, not data. The root owns the same store instances and all existing initial refresh, foreground activation, account-cache isolation and stale-response guards. The Log NavigationStack still resets on configuration version changes; pushed collection views and their detail sheets belong to that stack. The established first-push modifier supplies Back. Pull-to-refresh on Collections refreshes the two collection stores; workout/lift refresh behaviour is unchanged.

This PR also includes the identical root navigation-bar correction from PR #255, to keep the new Log controls out of the redundant native bar. Neither PR needs the other’s branch. The SSD path/UUID correction in the paired instruction files is identical to PRs #254/#255. Release notes dated 30 September should be combined into one date entry when integrating these concurrent PRs.

## Verification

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

## Artifact receipt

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
