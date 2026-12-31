import Foundation

/// One tile of a player's grid: which skill, and its level.
public struct FriendSkillLevel: Codable, Sendable, Equatable {
    /// Its name as the server has it, so an app older than a skill can still
    /// read the rest.
    public let skill: String
    public let level: Int

    public init(skill: String, level: Int) {
        self.skill = skill
        self.level = level
    }
}

/// Public levels also determine the channels of the avatar. No XP, because
/// a rise of a few points tells the others that you trained today.
public struct FriendLevels: Codable, Sendable, Equatable {
    public let totalLevel: Int
    public let skills: [FriendSkillLevel]

    public init(totalLevel: Int, skills: [FriendSkillLevel]) {
        self.totalLevel = totalLevel
        self.skills = skills
    }

    /// All fifteen, in the grid's own order. One never trained is at level 1.
    public init(levelsBySkill: [Skill: Int]) {
        self.init(
            totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill),
            skills: Skill.allCases.map { FriendSkillLevel(skill: $0.rawValue, level: levelsBySkill[$0] ?? LevelCurve.minimumLevel) })
    }
}

/// Only the display slot and catalogue id. Never a specific copy, acquisition
/// date, durability, bag, source workout or any right to wager it.
public struct FriendOutfit: Codable, Sendable, Equatable {
    public let worn: [String: String]

    public init(worn: [String: String]) { self.worn = worn }
}

/// PUT /friends/outfit changes only the authenticated player's choice.
public struct FriendOutfitSharing: Codable, Sendable, Equatable {
    public let shared: Bool

    public init(shared: Bool) { self.shared = shared }
}

/// Somebody else who plays, as every player sees them. It has no id: the app
/// tells them apart by their place in the list.
public struct FriendPayload: Codable, Sendable, Equatable {
    /// What they have chosen to go by, or `FriendName.none`.
    public let name: String
    public let levels: FriendLevels
    /// Nil until this player chooses to show their gear to everybody.
    public let outfit: FriendOutfit?

    public init(name: String, levels: FriendLevels, outfit: FriendOutfit? = nil) {
        self.name = name
        self.levels = levels
        self.outfit = outfit
    }
}

/// `GET /friends`: the player, and everybody else who has an account.
public struct FriendsPayload: Codable, Sendable, Equatable {
    /// What everybody else sees this player as. Nil until they have chosen.
    public let name: String?
    /// What Ollie let this player in as, to start them off. Only they are sent
    /// it, and only until they have chosen.
    public let suggestedName: String?
    public let you: FriendLevels
    /// In the order they joined. `FriendsPresentation` ranks them.
    public let friends: [FriendPayload]
    /// Only returned to the wearer. Both absent on older servers.
    public let yourOutfit: FriendOutfit?
    public let sharingOutfit: Bool?

    public init(name: String?, suggestedName: String? = nil, you: FriendLevels, friends: [FriendPayload],
                yourOutfit: FriendOutfit? = nil, sharingOutfit: Bool? = nil) {
        self.name = name
        self.suggestedName = suggestedName
        self.you = you
        self.friends = friends
        self.yourOutfit = yourOutfit
        self.sharingOutfit = sharingOutfit
    }
}

/// `PUT /friends/name`: what this player goes by. The answer is the same, as
/// the server kept it.
public struct FriendNamePayload: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["name"]

    public let name: String

    public init(name: String) { self.name = name }
}

/// What a player may be called.
public enum FriendName {
    /// In Unicode scalars, which is what SQLite counts.
    public static let length = 1...40
    /// Whoever has not chosen yet.
    public static let none = "New player"

    /// The name as it is kept, or nil if it cannot be. With an @ in it, it is
    /// an email address that a keyboard offered, and everybody would see it.
    public static func kept(_ typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFit = name.unicodeScalars.allSatisfy {
            $0 != "@" && ![.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
        }
        return isFit && length.contains(name.unicodeScalars.count) ? name : nil
    }
}
