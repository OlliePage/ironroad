# Wear and wield owned kit Implementation Plan

> **Status 14 Oct 2026:** built and reviewed task by task. Changes from the plan: `BagWearAction.action(for:)` takes only the item id; the bag menu reports refusals through `wearAndCatchUp` and a "Kit not changed" alert; a worn bag shield hides a two-handed Barbell record; Barbell equip/unequip re-reads the bag.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** A player can put on any owned bag item that has a worn slot from the bag's item menu, see it in its slot on the Equipment screen, and take it off there; refusals show the server's plain reason.

**Architecture:** The server route (`PUT /bag/worn/:slot` → `bagWear`) and `SkillsAPIClient.wear` already exist and judge requirements by best-ever level. This plan adds the phone's write (`PhoneBagStore.wear`), a pure projection of what is worn and what action an item offers (`BagInventoryProjection`), refusal decoding in the API client, the bag menu entry, and an Equipment screen that shows the union of the Barbell's equipment-store record and the bag's worn list.

**Tech Stack:** Swift 6.4, SwiftUI (iOS app target `Ironroad`), Swift Testing, `Tests/IronroadAppOrchestrationTests` (SwiftPM) for pure app logic, `AppsTests/iOS` (Xcode) for phone types.

**Spec:** `docs/superpowers/specs/2026-10-05-it-wear-armour.md` (the brief, with "Answers (14 October 2026)"). Code map facts below are from 14 Oct, HEAD 8f7c768f.

## Global Constraints

- Work only in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-wear-armour`; `cd` there in every shell command. Branch `claude/it-wear-armour`; roadmap node `it-wear-armour` is claimed.
- SwiftPM: `--scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-wear-armour/swiftpm --cache-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/swiftpm`. Xcode: `-derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-wear-armour/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-wear-armour/packages`, on your own cloned simulator (iPhone 17 Pro, iOS 27.0), deleted at the end.
- Menu verbs: "Wield" for kind `weapon`, "Wear" for every other slotted item (armour, cosmetic). The Ironbound Barbell's menu (equipment-store item) also says "Wield". Accessibility identifiers stay `phone.inventory.menu.equip` etc. so UI tests keep working.
- The server decides; the phone never pre-checks requirements. Show the server's refusal message verbatim when it has one ("Needs Endurance 25.", "That item is not in your inventory.").
- Shield and two-handed: the server swaps (a shield takes off a two-handed weapon, the Barbell included; a two-handed weapon takes off the shield). The phone reflects the returned bag and refreshes the equipment store; it never refuses.
- No change to the drawn character (`liveWornItems` stays weapon-only); no Watch change; no server change.
- No accessibility code (labels, hints, Dynamic Type); `.accessibilityIdentifier` only. Comments explain why. No Co-Authored-By trailers.
- Release line (exact): "You can now wear boots, shields and other kit you've found."

## Review Focus

1. The player switches account or server while a wear is in flight: the old response must not overwrite the new account's bag. Task 3.
2. A wear succeeds while a background bag refresh is running: the refresh's older payload must not overwrite the wear's result. Task 3.
3. Wearing the Wayfarer's Shield while the Ironbound Barbell is wielded: afterwards the Equipment screen shows the shield and an empty weapon slot (Barbell back in the bag), with no stale Barbell. Task 5.
4. A 409 refusal shows the server's sentence, never the Energy XP conflict text. Task 2.
5. A single owned copy, once worn, leaves the bag grid and reappears in a free slot when taken off. Task 4.

---

### Task 1: What is worn, and what each item offers

**Files:**
- Modify: `Apps/Shared/Orchestration/BagInventoryProjection.swift`
- Test: `Tests/IronroadAppOrchestrationTests/BagInventoryProjectionTests.swift`

**Interfaces (produces):**

```swift
extension BagInventoryProjection {
    /// Every worn slot in the bag payload, by slot. Unknown slot strings are dropped
    /// (rows(...) already refuses a payload that has them).
    static func worn(_ payload: BagPayload) -> [WornSlot: ItemID]
}

enum BagWearAction: Equatable {
    case wear(WornSlot)
    case remove(WornSlot)
    /// nil for an item with no worn slot (lamps, potions, food...).
    static func action(for itemID: ItemID, worn: [WornSlot: ItemID]) -> BagWearAction?
    /// "Wield" for weapons, "Wear" for everything else with a slot.
    static func verb(for itemID: ItemID) -> String?
}
```

`action(for:)` returns `.wear(slot)` for an owned spare copy (the bag grid only ever shows spares or unworn copies) — the reference branch's `.remove` case is used by the Equipment screen, not the bag.

- [x] **Step 1:** Port `worn(_:)` and `BagWearAction` from `git show origin/claude/eloquent-mccarthy-pzms2x:Apps/Shared/Orchestration/BagInventoryProjection.swift` (lines ~55-94), dropping its `refusal(for:levelsBySkill:)` (the server decides) and adding `verb(for:)`.
- [x] **Step 2: failing tests:** worn map from a payload with feet+shield; `action` is nil for `lamp_lesser`, `.wear(.feet)` for `wayfarer_boots`, `.wear(.weapon)` for `plate_flail`; `verb` is "Wield" for `plate_flail` and `ironbound_barbell`, "Wear" for `wayfarer_boots` and `llama_wool_scarf`, nil for `bread`. A guard test: every `ItemCatalog.all` item with a non-nil `slot` gets a non-nil `action` and `verb` (the brief's PC10 guard).
- [x] **Step 3:** run `swift test ... --filter BagInventoryProjectionTests`; PASS. Commit "Say what each bag item can be worn as".

### Task 2: Wear refusals carry the server's words

**Files:**
- Modify: `Apps/Shared/SkillsAPIClient.swift` (`wear` ~360, `sendAPI` ~604-640)
- Test: `AppsTests/iOS/` (the file that tests SkillsAPIClient requests with a transport recorder, e.g. `PhoneEquipmentViewModelTests.swift`'s `EquipmentHTTPRecorder` pattern; add a new `SkillsAPIClientWearTests.swift` if cleaner and register it in the Xcode project the way the repo adds test files — check `project.yml`/`scripts/regenerate-project.sh`)

**Interfaces (produces):**

```swift
struct WearRefusal: Error, Equatable, LocalizedError {
    let code: String      // "requirement_not_met", "item_not_owned", "wrong_slot", "item_not_found", "slot_not_found"
    let message: String   // the server's sentence; a plain fallback when the body has none
    var errorDescription: String? { message }
}
```

`wear(itemID:slot:)` throws `WearRefusal` for 400/404/409 bodies that decode as `{"error":{"code","message"}}` (`APIErrorEnvelope`, WebhookRouter ~3376), following the existing lamp refusal decoding (`identifiesLampRefusal` / `LampSpendErrorEnvelope`, ~75-78, ~619-626). Other failures keep today's `SkillsAPIError`. Fallback messages when `message` is empty: wrong_slot "That doesn't go in that slot.", item_not_found / slot_not_found "That item can't be worn."

- [x] **Step 1: failing tests** with a fake transport: 409 `requirement_not_met` "Needs Endurance 25." → `WearRefusal(code:, message: "Needs Endurance 25.")`; 409 `item_not_owned`; 400 `wrong_slot` with empty message → fallback; 200 → decoded `BagPayload`; 500 → existing `.server(status:)`.
- [x] **Step 2–4:** implement, run, PASS. Commit "Wear refusals carry the server's own words".

### Task 3: The phone's bag can be written

**Files:**
- Modify: `Apps/iOS/PhoneBagStore.swift`
- Test: `AppsTests/iOS/PhoneBagStoreTests.swift` (keep every existing test, including `readStartTimeIsRecordedOnlyByASuccessfulRead`)

**Interfaces (produces):**

```swift
typealias WearItem = @Sendable (URL, _ readKey: String, _ writeKey: String, ItemID?, WornSlot) async throws -> BagPayload
init(settings:cache:fetchBag:wearItem:)        // wearItem defaults to SkillsAPIClient(baseURL:readKey:appWriteKey:).wear
@Published private(set) var isUpdating: Bool
@Published private(set) var wearErrorMessage: String?
var worn: [WornSlot: ItemID]                    // BagInventoryProjection.worn(snapshot) or [:]
@discardableResult func wear(_ itemID: ItemID?, in slot: WornSlot) async -> Bool   // nil itemID takes the slot off
```

Port the write from the reference branch (`git show origin/claude/eloquent-mccarthy-pzms2x:Apps/iOS/PhoneBagStore.swift`, `wear(...)` ~117-153, `accept` ~157-167, `wearFailure` ~177-191) onto the CURRENT file, dropping the level pre-check: guard not preview, active, not updating, not cancelled; require `settings.configuration` and `settings.writeConfiguration` with the same URL (`PhoneEquipmentViewModel.mutate` ~156-228 is the house pattern; else `wearErrorMessage` = `SkillsAPIError.writeNotConfigured` text); bump `generation`; after the call accept only if `accepts(owner, scope:, configurationVersion:)` and the write URL and key are unchanged; on success replace the snapshot exactly as `refresh()` does (validate rows, set `lastSuccessfulReadStartedAt`, `cache.save`); `refresh()` skips while a same-configuration wear is in flight. `WearRefusal` → its message; other errors → "Couldn't change your kit. Try again."

- [x] **Step 1: failing tests:** wear lands the server's bag (worn map updated, cache saved); take-off (nil) lands; refusal sets `wearErrorMessage` to the server sentence and keeps the old snapshot; missing write key refuses without calling the server; scope change during the call discards the response (Review Focus 1); a refresh started before a wear does not overwrite the wear's result (Review Focus 2); a cancelled task discards the response.
- [x] **Step 2–4:** implement, run `xcodebuild test ... -only-testing:IronroadTests/PhoneBagStoreTests`; PASS. Commit "The phone's bag can put kit on and take it off".

### Task 4: Wear and wield from the bag

**Files:**
- Modify: `Apps/iOS/PhoneInventoryScreen.swift` (inputs ~5-17, tap ~312-318, `menuContent` ~53-63, `perform` ~379-387, `PhoneBagItemMenu.rows` ~465-476), `Apps/iOS/PhoneRootScreen.swift` (call site ~1103-1115)
- Test: `AppsTests/iOS/PhoneBagItemMenuTests.swift`; `Tests/iOSUITests/IronroadInventoryNotificationTests.swift` only if a verb assertion exists there

Behaviour: a bag stack whose item has an action (`BagWearAction.action`) opens the menu (not the read-only sheet) with rows [verb, Examine, Cancel]; Examine opens the existing `PhoneBagItemDetail` sheet. The Barbell's equipment menu keeps Equip/Drop/Examine/Cancel actions but its first row's label becomes "Wield". Choosing Wear/Wield calls the bag store's `wear` (passed in as a closure `onWear: (ItemID, WornSlot) async -> Bool` plus `wearErrorMessage` and `isUpdating`), then refreshes the equipment view model when the slot is `.weapon` or `.shield` (the server may have taken the Barbell off). A refusal shows `wearErrorMessage` in the screen's existing error style. Lamps keep their own menu.

- [x] **Step 1: failing tests:** `PhoneBagItemMenu` rows for a bag weapon are [Wield, Examine, Cancel] with ids `phone.inventory.menu.equip/examine/cancel`; for boots [Wear, Examine, Cancel]; the Barbell's equipment rows read Wield, Drop, Examine, Cancel; a stack with no slot gets no menu (sheet path unchanged).
- [x] **Step 2–4:** implement, run the menu tests and the inventory UI test that taps the Barbell menu; PASS. Commit "Wear and wield kit from the bag".

### Task 5: The Equipment screen shows everything worn

**Files:**
- Create: `Apps/Shared/Orchestration/WornLoadout.swift` (pure, SwiftPM-testable)
- Modify: `Apps/iOS/PhoneEquipmentScreen.swift` (slot loop ~24-39, `PhoneWornSlotCard` ~442-509, `PhoneShieldSlotBlock` ~514-521, `PhoneEquipmentBonusSummary` ~523-575), `Apps/iOS/PhoneRootScreen.swift` (~1120, pass the bag store; pull-to-refresh refreshes both)
- Test: `Tests/IronroadAppOrchestrationTests/WornLoadoutTests.swift`, `AppsTests/iOS/PhoneBagItemMenuTests.swift` (shield block)

**Interfaces:**

```swift
struct WornLoadout: Equatable {
    enum Occupant: Equatable { case barbell(OwnedEquipmentItemPayload), bagItem(ItemID) }
    let bySlot: [WornSlot: Occupant]
    /// The bag's worn weapon wins over the Barbell record if both claim the slot (the server
    /// clears the Barbell when a bag weapon goes on; a stale equipment read must not resurrect it).
    init(equipment: EquipmentStatePayload?, bagWorn: [WornSlot: ItemID])
    var totalDefence: Int                    // sum of ItemCatalog defence over bag items
    var twoHandedWeaponName: String?         // Barbell or a two-handed bag weapon, for the shield block
}
```

Each of the eleven slots draws its occupant: the Barbell as today; a bag item through `ItemArtwork(itemID:fit: .slot)`. Tapping an occupied slot takes it off: Barbell → existing `viewModel.unequip`; bag item → bag store `wear(nil, in: slot)`, then refresh the equipment model if weapon/shield. The shield slot's blocked state uses `twoHandedWeaponName`. The bonus summary keeps the Barbell skill grid and adds a "Defence N" line when `totalDefence > 0`.

- [x] **Step 1: failing tests (WornLoadout):** union of Barbell weapon + bag boots/shield; a bag weapon beats a Barbell record in the weapon slot (Review Focus 3); defence sums leather_hood 3 + wayfarer_shield 5 = 8; `twoHandedWeaponName` is "Ironbound Barbell" when the Barbell is worn, nil when a one-handed bag weapon is.
- [x] **Step 2–4:** implement the type and the screen, run the orchestration tests and `-only-testing:IronroadTests/PhoneBagItemMenuTests`; build the app. PASS. Commit "The Equipment screen shows every worn piece".

### Task 6: Proof and release line

**Files:** `Apps/Shared/releases.json` (today's entry, newest first: the exact line from Global Constraints); captures under `design/reviews/2026-10-03-app-audit/after/PC10/`.

- [x] **Step 1:** Add the release line; `swift test ... --filter ReleaseLogFileTests` PASS.
- [x] **Step 2:** On your simulator, in the app's review/preview mode (temporary, reverted edits as needed; `xcrun simctl io` cannot write to the SSD — write to `/private/tmp/claude-501/` and copy), capture: the bag menu on Wayfarer's Boots showing "Wear", and the Equipment screen with boots and shield worn. Read each PNG and confirm before saving. Revert temporary edits; `git diff Apps` shows only intended files.
- [x] **Step 3:** `./scripts/test.sh --scratch-path <swiftpm> --cache-path <cache>` once; all suites pass.
- [x] **Step 4:** Commit "Release line and proof: wear and wield owned kit"; delete the simulator.

## After the tasks

Release the node to `branch`, mark #323 ready, merge, `make update < /dev/null` (apps only; no server change), record the receipt, then teardown and release `live`.
