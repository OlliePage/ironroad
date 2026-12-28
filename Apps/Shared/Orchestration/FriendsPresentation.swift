import Foundation
import IronroadCore

/// The player and their friends, highest total level first. It is the total as
/// it is today, so somebody whose levels are fading can be passed.
struct FriendsPresentation: Equatable {
    struct Row: Equatable, Identifiable {
        /// Nil for the player's own row.
        let linkID: String?
        let name: String
        let levels: FriendLevels
        /// From 1. Equal totals share one, and the next place is left out.
        let place: Int

        var id: String { linkID ?? "you" }
        var isYou: Bool { linkID == nil }
    }

    struct Tile: Equatable {
        let skill: Skill
        let level: Int
    }

    let rows: [Row]
    let invitations: [FriendInvitationPayload]

    init(_ friends: FriendsPayload) {
        // The player comes first among equals, then friends from A to Z.
        let sorted = friends.friends.sorted { a, b in
            if a.levels.totalLevel != b.levels.totalLevel { return a.levels.totalLevel > b.levels.totalLevel }
            let names = a.name.localizedStandardCompare(b.name)
            return names == .orderedSame ? a.linkID < b.linkID : names == .orderedAscending
        }
        let you = friends.you.totalLevel, above = sorted.prefix { $0.levels.totalLevel > you }
        let everybody: [(linkID: String?, name: String, levels: FriendLevels)] =
            above.map { ($0.linkID, $0.name, $0.levels) } + [(nil, "You", friends.you)]
            + sorted.dropFirst(above.count).map { ($0.linkID, $0.name, $0.levels) }
        rows = everybody.map { one in
            Row(linkID: one.linkID, name: one.name, levels: one.levels,
                place: 1 + everybody.filter { $0.levels.totalLevel > one.levels.totalLevel }.count)
        }
        invitations = friends.invitations
    }

    /// The grid, in the Skills page's order. A skill this app does not know is
    /// left out, though it still counts in the total the server gives.
    static func tiles(_ levels: FriendLevels) -> [Tile] {
        Skill.allCases.map { skill in
            Tile(skill: skill, level: levels.skills.first { $0.skill == skill.rawValue }?.level ?? LevelCurve.minimumLevel)
        }
    }

    /// `K7QF-2MXD`.
    static func code(_ invitation: FriendInvitationPayload) -> String {
        FriendCode(typed: invitation.code)?.grouped ?? invitation.code
    }
}
