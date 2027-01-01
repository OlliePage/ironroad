import Foundation

/// OSRS-style "what have I obtained?" log (`it-collection-log`, re-briefed
/// 2026-09-22). Not to be confused with `CollectionLog.swift`, the per-lift
/// record screen the product doc renamed `sh-skill-records` — that route and
/// its types keep the old "collection log" name on purpose (the route is not
/// worth a protocol change), so this feature uses a distinct `ItemLog` prefix
/// throughout and its own `/item-log` route.
///
/// Every obtainable item from the catalogue, plus a slot per skill pet, is
/// grouped by where it comes from. `coins` is deliberately absent: every
/// fight's drop table still rolls it, but nothing downstream ever delivers
/// it (`DropRoll.swift`, Ollie's 24 Sep decision to retire coins) — an
/// unobtainable, retired catalogue row the log must not show as a phantom
/// entry nobody can ever tick. The Preservation Potion stopped dropping on
/// 22 December 2026, but players had found some by then, so its slot stays
/// for whoever has one and is hidden from everyone else (the content file's
/// `log_when_found`). What mixing takes or makes waits the same way while
/// mixing is switched off, because nobody can come by it then.
public enum ItemLogGroup: String, Codable, Sendable, CaseIterable {
    case workouts
    case monsters
    case clues
    case visitors
    case pets

    public var displayName: String {
        switch self {
        case .workouts: "Workouts"
        case .monsters: "Monsters"
        case .clues: "Clues"
        case .visitors: "Visitors"
        case .pets: "Pets"
        }
    }

    /// Fixed display order, independent of `CaseIterable`'s declaration
    /// order (which happens to already match, but a payload should not
    /// depend on that coincidence surviving a future reorder).
    static let displayOrder: [ItemLogGroup] = [.workouts, .monsters, .clues, .visitors, .pets]
}

/// One slot the log tracks: a real catalogue item (`itemID` set) or a
/// bridged pet slot (`petSkill` set). Pets are keyed by `Skill`, not
/// `ItemID` — `it-pets` never put them in `ItemCatalog` — so the log gives
/// each skill a synthetic id (`pet_<skill>`) rather than pretending they are
/// ordinary items.
public struct ItemLogSlot: Sendable, Equatable {
    public let id: String
    public let name: String
    public let assetName: String
    public let group: ItemLogGroup
    /// Left out of the log until the player has one.
    public let hiddenUntilFound: Bool
    public let itemID: ItemID?
    public let petSkill: Skill?

    fileprivate init(id: String, name: String, assetName: String, group: ItemLogGroup,
                      hiddenUntilFound: Bool = false, itemID: ItemID? = nil, petSkill: Skill? = nil) {
        self.id = id
        self.name = name
        self.assetName = assetName
        self.group = group
        self.hiddenUntilFound = hiddenUntilFound
        self.itemID = itemID
        self.petSkill = petSkill
    }
}

/// The manifest: every loggable slot, in catalogue order within its group.
/// An item's group is its `log_group` in the content file, and the content
/// check refuses an item with a `gear_drop` or `diary_reward` row that has
/// none. `ItemLogTests` holds the shape rules (every skill has exactly one pet
/// slot, no id repeats, coins is absent).
///
/// What each group holds:
/// - monsters: the fight drop table (`SpeciesRegistry`/`fight_drop`), so
///   weapons, armour, food, fight-side potions and the one boss-only
///   cosmetic. `wood_axe`, `leather_hood` and `plate_cuirass` also roll from
///   the workout-side Equipment Pilot; they stay grouped here, their
///   catalogue home, and the store sums both ledgers into one lifetime count
///   [ASSUMPTION: a dual-sourced item keeps a single group rather than
///   appearing twice].
/// - workouts: everything a workout itself pays, so the Barbell's own roll,
///   the gear and mixing ingredients in `gear_drop` and the shakes mixed from
///   them, the Equipment Pilot's
///   three exclusive slots, the session-drop table's lamps and ledger
///   potions, and every diary's Elite cosmetic — a diary tracks a training
///   regimen, so its one-off reward reads as a workout reward too
///   [ASSUMPTION: the product doc's five groups name no separate "Diaries"
///   bucket].
/// - clues: the three fragments, one of which a clue scroll always pays
///   (`ClueScrollGenerator.generate`). The session-drop table can also roll
///   one by chance, so the store's count for a fragment sums both sources,
///   same rule as the dual-sourced monster items above.
/// - visitors: signature pieces, the smith’s cuirasses and Rook’s permanent
///   keepsakes. The rival’s keepsakes live in the reward ledger alone.
/// - pets: one slot per skill, which are not items at all.
public enum ItemLogCatalogue {
    public static let all: [ItemLogSlot] = itemSlots(from: ItemCatalog.allDetails) + petSlots

    static func itemSlots(from details: [ItemDetails]) -> [ItemLogSlot] {
        details.compactMap { entry in
            guard let group = entry.logGroup else { return nil }
            return ItemLogSlot(id: entry.item.id.rawValue, name: entry.item.name, assetName: entry.item.assetName,
                               group: group, hiddenUntilFound: entry.logWhenFound, itemID: entry.item.id)
        }
    }

    private static let petSlots: [ItemLogSlot] = Skill.allCases.map { skill in
        ItemLogSlot(id: "pet_\(skill.rawValue)", name: "\(skill.displayName) pet",
                    assetName: "", group: .pets, petSkill: skill)
    }

    private static let byID: [String: ItemLogSlot] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func slot(withID id: String) -> ItemLogSlot? { byID[id] }
}

public struct ItemLogEntryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let assetName: String
    public let obtained: Bool
    public let timesFound: Int

    public init(id: String, name: String, assetName: String, obtained: Bool, timesFound: Int) {
        self.id = id
        self.name = name
        self.assetName = assetName
        self.obtained = obtained
        self.timesFound = timesFound
    }
}

public struct ItemLogGroupPayload: Codable, Sendable, Equatable {
    public let group: ItemLogGroup
    public let name: String
    public let obtainedCount: Int
    public let totalCount: Int
    public let entries: [ItemLogEntryPayload]

    public init(group: ItemLogGroup, name: String, obtainedCount: Int, totalCount: Int,
                entries: [ItemLogEntryPayload]) {
        self.group = group
        self.name = name
        self.obtainedCount = obtainedCount
        self.totalCount = totalCount
        self.entries = entries
    }
}

public struct ItemLogPayload: Codable, Sendable, Equatable {
    public let obtainedCount: Int
    public let totalCount: Int
    public let groups: [ItemLogGroupPayload]

    public init(obtainedCount: Int, totalCount: Int, groups: [ItemLogGroupPayload]) {
        self.obtainedCount = obtainedCount
        self.totalCount = totalCount
        self.groups = groups
    }
}

/// Turns lifetime find-counts (however the store assembled them, across
/// whichever ledgers a slot's item actually drops from) into the payload the
/// phone reads. Pure: nothing here touches a database, matching `DiaryBook`.
public enum ItemLogBook {

    /// `counts` is keyed by `ItemLogSlot.id` — a raw `ItemID.rawValue` for an
    /// item, or `pet_<skill>` for a pet — mapped to the number of times it
    /// has ever been found. A missing key, or a non-positive count, reads as
    /// never obtained. An id the catalogue does not recognise is ignored
    /// rather than thrown: a store reading a stale or foreign id should not
    /// crash the whole log over one bad row (`DiaryBook`'s own "bad data is
    /// skipped, never thrown" rule).
    ///
    /// `mixingAvailable` is the server's one switch for mixing. While it is on,
    /// everybody can come by what mixing takes and makes, so its places are
    /// open to all.
    public static func payload(counts: [String: Int], mixingAvailable: Bool = false) -> ItemLogPayload {
        let opened = mixingAvailable ? ItemRecipeBook.builtIn.itemIDs : []
        let groups = ItemLogGroup.displayOrder.map { group -> ItemLogGroupPayload in
            let entries = ItemLogCatalogue.all.filter { $0.group == group }.compactMap { slot -> ItemLogEntryPayload? in
                let found = max(0, counts[slot.id] ?? 0)
                guard found > 0 || !slot.hiddenUntilFound || slot.itemID.map(opened.contains) == true else { return nil }
                return ItemLogEntryPayload(id: slot.id, name: slot.name, assetName: slot.assetName,
                                           obtained: found > 0, timesFound: found)
            }
            let obtained = entries.count { $0.obtained }
            return ItemLogGroupPayload(group: group, name: group.displayName, obtainedCount: obtained,
                                       totalCount: entries.count, entries: entries)
        }
        return ItemLogPayload(obtainedCount: groups.reduce(0) { $0 + $1.obtainedCount },
                              totalCount: groups.reduce(0) { $0 + $1.totalCount }, groups: groups)
    }

    /// True when `slotID` has never been found before this grant, i.e. its
    /// pre-grant count is zero or absent. `before` is the snapshot taken
    /// immediately before whatever just granted the item — the caller's
    /// responsibility, same as `DiaryBook.noticeUpdates` trusts its caller's
    /// `states` snapshot.
    public static func isNewEntry(_ slotID: String, before: [String: Int]) -> Bool {
        (before[slotID] ?? 0) <= 0
    }

    /// The subset of a workout's opened drop (`OpenedWorkoutDrop.items`)
    /// that enters the log for the first time, in the drop's own order —
    /// the shape the reveal screen's new-item banner needs. An id the
    /// catalogue does not recognise (a coin stack, say) is never "new".
    public static func newEntries(in stacks: [ItemStack], before: [String: Int]) -> [String] {
        stacks.map(\.itemID.rawValue)
            .filter { ItemLogCatalogue.slot(withID: $0) != nil }
            .filter { isNewEntry($0, before: before) }
    }
}
