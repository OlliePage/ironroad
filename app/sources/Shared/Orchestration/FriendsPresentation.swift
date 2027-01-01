import Foundation
import IronroadCore

/// Who stood ahead of the player and who behind them, by name, because the
/// server's list has nothing else to know somebody by.
struct FriendsOrder: Codable, Equatable {
    let ahead: [String]
    let behind: [String]

    /// The player comes first among equals, so nobody level with them is ahead.
    var place: Int { ahead.count + 1 }

    /// Where the player stood `before` and stands now, if that is lower down:
    /// somebody passed them, or joined above them.
    func fall(since before: FriendsOrder) -> (place: Int, was: Int)? {
        place > before.place ? (place, before.place) : nil
    }

    /// Those who were behind the player and are now ahead of them. A name that
    /// several go by counts as often as it moved, and somebody new, or with a
    /// new name, has passed nobody.
    func passed(since before: FriendsOrder) -> [String] {
        func count(_ name: String, in names: [String]) -> Int { names.filter { $0 == name }.count }
        var told: [String: Int] = [:]
        return ahead.filter { name in
            let moved = min(count(name, in: ahead) - count(name, in: before.ahead), count(name, in: before.behind) - count(name, in: behind))
            guard told[name, default: 0] < moved else { return false }
            told[name, default: 0] += 1
            return true
        }
    }
}

/// Everybody who plays, highest total level first. It is the total as it is
/// today, so somebody whose levels are fading can be passed.
struct FriendsPresentation: Equatable {
    struct Row: Equatable, Identifiable {
        /// Their place in the list as the server gave it, which is all that
        /// tells two players by one name apart.
        let id: Int
        let name: String
        let levels: FriendLevels
        /// From 1. Equal totals share one, and the next place is left out.
        let place: Int
        var isYou: Bool { id == FriendsPresentation.you }
        var isRival: Bool { id == FriendsPresentation.rival }
        /// An empty list means nothing equipped. Older servers may omit the outfit entirely.
        let equipped: [String]?

        var figure: OwnBody {
            var skills = [Skill: Int]()
            for entry in levels.skills {
                if let skill = Skill(rawValue: entry.skill) { skills[skill] = entry.level }
            }
            var worn = [WornSlot: ItemID]()
            for piece in equipped ?? [] {
                let id = ItemID(rawValue: piece)
                if let slot = ItemCatalog.item(id)?.slot { worn[slot] = id }
            }
            if let weapon = worn[.weapon], ItemCatalog.isTwoHanded(weapon) { worn[.shield] = nil }
            return OwnBody(levels: skills, worn: worn)
        }
    }

    struct Tile: Equatable {
        let skill: Skill
        let level: Int
    }

    /// The player's own row, which is not in the server's list. It has the name they chose, or "You" until then.
    static let you = -1
    static let rival = -2

    let rows: [Row]
    /// What the others see this player as, or nil until they have chosen.
    let name: String?
    /// What to start them off with, if there is anything.
    let suggestedName: String?

    init(_ friends: FriendsPayload, rival: (name: String, levels: FriendLevels, equipped: [String])? = nil) {
        name = friends.name
        suggestedName = friends.suggestedName
        // The player comes first among equals, then the others from A to Z.
        func pieces(_ outfit: FriendOutfit?) -> [String]? {
            outfit.map { kit in WornSlot.allCases.compactMap { kit.worn[$0.rawValue] } }
        }
        var everybody: [(id: Int, name: String, levels: FriendLevels, equipped: [String]?)] = friends.friends.enumerated().map {
            ($0.offset, $0.element.name, $0.element.levels, pieces($0.element.outfit))
        }
        if let rival { everybody.append((Self.rival, rival.name, rival.levels, rival.equipped)) }
        everybody.sort { a, b in
            if a.levels.totalLevel != b.levels.totalLevel { return a.levels.totalLevel > b.levels.totalLevel }
            let names = a.name.localizedStandardCompare(b.name)
            return names == .orderedSame ? a.id < b.id : names == .orderedAscending
        }
        let own = friends.you.totalLevel
        let place = everybody.firstIndex { $0.levels.totalLevel <= own } ?? everybody.count
        everybody.insert((Self.you, friends.name ?? FriendsCopy.you, friends.you, pieces(friends.yourOutfit)), at: place)
        rows = everybody.map { one in
            Row(id: one.id, name: one.name, levels: one.levels,
                place: 1 + everybody.filter { $0.levels.totalLevel > one.levels.totalLevel }.count,
                equipped: one.equipped)
        }
    }

    var order: FriendsOrder {
        // Private rivals must never end up in the persisted human pass history.
        let rows = self.rows.filter { !$0.isRival }
        let you = rows.firstIndex(where: \.isYou) ?? 0
        return FriendsOrder(ahead: rows[..<you].map(\.name), behind: rows[(you + 1)...].map(\.name))
    }

    /// Another player's row, or nil if there is none.
    func other(_ id: Int?) -> Row? { rows.first { $0.id == id && !$0.isYou } }

    /// The grid, in the Skills page's order. A skill this app does not know is
    /// left out, though it still counts in the total the server gives.
    static func tiles(_ levels: FriendLevels, across columns: Int = 3) -> [Tile] {
        Skill.grid(across: columns).map { skill in
            Tile(skill: skill, level: levels.skills.first { $0.skill == skill.rawValue }?.level ?? LevelCurve.minimumLevel)
        }
    }
}
