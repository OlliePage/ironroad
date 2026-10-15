# Item collection tiles stay blank for items whose art exists → every item with art shows it, found or not
Status: implemented on this branch; free gate passes; app-hosted `ItemLogArtTests` (3 tests, 54 cases) and the Log > Collections simulator capture passed on 10 Oct 2026 (iOS 27.0, iPhone 17 Pro). Detail-sheet look not separately captured.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master). The relevant files are unchanged between build 3581's commit 40b5e6a3 and 9932471a.
Related PRs:
- #322 (OPEN draft, "Backlog: All 48 approved items can drop, and every item shows its picture", branch `claude/it-catalogue-drops-and-art`, opened 5 Oct 2026 under Ollie's account by a Claude Code backlog session; roadmap node `it-catalogue-drops-and-art`). **Parent.** Its stage 1 already names this exact fix (route `PhoneItemLogArt` through `ItemArtwork(itemID:)`), plus a Core item-to-picture table and two catalogue guards; it is unbuilt. This plan is a narrow child that ships the Log-grid fix ahead of the rest of #322 and does not edit #322. When #322 stage 1 is built it should tick its `PhoneItemLogArt` step off against this change and keep the Core table and guards.
- #286 (closed, reference branch `origin/claude/eloquent-mccarthy-pzms2x`): contains a one-line version of the same change, mixed into a larger Collections restructure; never compiled. Do not port the restructure.
- #308 (merged): fragment art and `AppsTests/Shared/FragmentArtTests.swift`, the test pattern reused below.
- #256 (merged): moved the collection into Log > Collections.

## Evidence
Submission markers and content hashes: `testflight:local-apple:6817876444:ADDM7dQhvSw8NmGXKp2mNLM`, evidence_sha256 `e3e82400f634d2175ecd9fb0e3d07674b488e6550c57beef58768bd123926fe0`.
Affected build, device, date, surface: build 3581, iPhone (iPhone18_1, iOS 27.0.1), 8 Oct 2026, Log > Collections (item collection, `PhoneItemLogScreen`).
Observed symptom: the tester wrote that asset images are missing in the logs. Screenshot: the Adventure Log collection screen reads "5 / 69 COLLECTED"; the Workouts group shows 2/17. The two collected tiles, Ironbound Barbell (×1) and Lesser Lamp (×4), each show an empty dark picture box above their names. Of the uncollected "??" tiles, the second, third and fourth (Wayfarer's Boots, Shield, Road Amulet) show faint darkened silhouettes, while the rest show nothing.
Reproduction: reported only; not reproduced on simulator or device (phase 1 is plan-only). The code path below explains the screenshot exactly.
Coverage limitations: one screenshot of the Workouts group; other groups inferred from the code.

## Investigation and proposed change
Verified source:
- `Apps/iOS/PhoneItemLogScreen.swift:107-121` `PhoneItemLogArt` draws `Image(entry.assetName)` (line 115) for every non-pet slot. `entry.assetName` comes from the server payload (`Sources/IronroadCore/ItemLog.swift:192-196`), which copies `ItemLogSlot.assetName`, which is `ItemCatalog`'s `assetName` (`ItemLog.swift:122-127`), which `ItemCatalog` builds as `"Item_\(id)"` for every item (`Sources/IronroadCore/ItemCatalog.swift:27-86`).
- No imageset `Item_ironbound_barbell` or `Item_lamp_lesser` exists. The real pictures are `EquipmentIronboundBarbell` (`Apps/Shared/SkillAssets.xcassets`) and `RoadwardenLampLesser` (`Apps/iOS/RoadwardenAssets.xcassets`). `Image("missing name")` draws nothing, hence the empty boxes.
- The rest of the app asks `ItemArtwork(itemID:)` (`Apps/Shared/ItemArtwork.swift:57-81`), whose `ItemArtworkAsset.name(for:imageExists:)` (`:35-53`) maps the Barbell, Roadwarden boots and four lamps to their real imagesets and falls back to a bronze box (`:76`) when no art exists.
- Inventory confirms the art exists and only the Log lookup is wrong: bag stacks such as lamps draw through `PhoneBagItemArt` → `ItemArtwork(itemID:)` (`Apps/iOS/PhoneBagItemDetail.swift:9-14`, used at `Apps/iOS/PhoneInventoryScreen.swift:271`); the Barbell, an equipment copy, draws `ItemSlotArtwork(assetName: item.item.assetName)` (`PhoneInventoryScreen.swift:277`), where that `assetName` is `EquipmentCatalog`'s `"EquipmentIronboundBarbell"` (`Sources/IronroadCore/Equipment.swift:193`).
- Count across the 54 item slots (pets are separate and fine via `SkillIcon`): 9 resolve today by the `Item_<id>` name (wood axe, leather hood, plate cuirass, wayfarer boots and shield, road amulet via `Item_road_amulet_compact`, three fragments); 6 more have art only through `ItemArtwork` (Barbell, Roadwarden boots, four lamps) and are blank in the Log today; 39 have no art anywhere in the app. Those 39 are #322's job (stage 2 and the art pipeline), not this fix.

Hypotheses: single cause, confirmed in code: the Log is the one item screen that bypasses `ItemArtwork`.

Expected behaviour: #322's acceptance line, "Every tile in the item collection that has art shows it, found or not (darkened until found), including the Barbell." Items with no art at all show the app's existing bronze-box placeholder: in full when found, darkened like any other silhouette when not, so the grid stays uniform.

Change steps:
- [x] In `PhoneItemLogArt`, keep the pet branch; for any slot with `ItemLogCatalogue.slot(withID:)?.itemID`, draw `ItemArtwork(itemID:fit:)` instead of `Image(entry.assetName)`; keep the existing `.colorMultiply`/opacity silhouette treatment unchanged. Leave the server payload's `assetName` field alone (wire compatibility; #322 owns retiring it).
- [x] Grid tiles use `ItemArtwork(itemID:fit: .slot)`, trimmed to the item like Inventory tiles; the detail sheet (`PhoneItemLogDetail`, 110×110) keeps `.contained`.
- [x] Items with no art fall through to `ItemArtwork`'s bronze box, which takes the same darkening as every other unfound tile; no special case.
- [x] Add an app test (pattern of `AppsTests/Shared/FragmentArtTests.swift`, e.g. `AppsTests/iOS/ItemLogArtTests.swift`): for every `ItemLogCatalogue.all` item slot, `ItemArtworkAsset.name(for:imageExists: UIImage(named:))` returns a real name, or the slot is in an explicit in-test gap list of the 39 known no-art ids. It must name the Barbell and all four lamps as resolving. This fails today only if the Log ignores the lookup, so also add a view-level assertion that `PhoneItemLogArt` takes its picture from `ItemArtworkAsset` (e.g. expose the resolved name as a small helper the view and the test share), so the test fails on today's code.
- [x] Release-log line in `Apps/Shared/releases.json` (implementer adds): e.g. "Your item collection now shows the Barbell and lamp pictures." [ASSUMPTION: wording; #322 reserves "Every item in your collection now shows its picture." for when all art exists].
- [x] No accessibility additions; keep the existing `accessibilityIdentifier`s only.
- [x] Leave for #322: the Core `ItemArt.swift` table, `CatalogueArtTests` file allowlist on disk, `ApprovedArmouryRegisterTests`, and the 39 missing pictures.

Acceptance:
- The new test fails on 9932471a (Log path does not consult `ItemArtworkAsset`) and passes after.
- Simulator, Log > Collections with a seeded log where the Barbell and Lesser Lamp are found: both tiles show their pictures; Wayfarer's Boots/Shield/Amulet still show darkened silhouettes when not found; Standard/Greater/Radiant lamps and Roadwarden boots now show darkened silhouettes too; a found no-art item shows the bronze box and an unfound one a darkened bronze box. Detail sheet shows the full picture.
- Inventory and the lamp ritual unchanged.

Decisions (10 Oct 2026, taken by the coordinating session on the planner's recommendations; not put to Ollie directly, so he can override any of them on the PR):
1. Ship this narrow Log-grid fix now as a child of #322; #322 keeps the Core picture table, the catalogue guards and the missing art.
2. Items with no picture yet show the bronze box when found and a darkened bronze box when not.
3. Grid pictures are trimmed to the item (`.slot`), like Inventory tiles.

Open questions: none.


Simulator results (10 Oct 2026): `xcodebuild test -only-testing:IronroadTests/ItemLogArtTests` passed. Capture with `--ironroad-ui-smoke --ironroad-demo-item-log` (DEBUG-only demo screen added for this check): Barbell and Lesser Lamp show pictures; unfound boots, shield, lamps show darkened silhouettes; found Moor Cudgel (no art) shows the bronze box; unfound no-art tiles show a darkened bronze box.
