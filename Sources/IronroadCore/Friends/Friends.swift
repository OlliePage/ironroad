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

/// Everything one player may see of another (decision 26): the total level and
/// the grid. Nothing may be added here without Ollie's word and a change to the
/// privacy policy. It has no XP, because a rise of a few points tells a friend
/// that you trained today.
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

/// A friend as one player has them.
public struct FriendPayload: Codable, Sendable, Equatable, Identifiable {
    /// Names the friendship and not the friend: the two of them share it, and
    /// no account's id is ever sent to another player.
    public let linkID: String
    /// What this player calls them. Only this player ever sees it.
    public let name: String
    public let levels: FriendLevels

    public var id: String { linkID }

    public init(linkID: String, name: String, levels: FriendLevels) {
        self.linkID = linkID
        self.name = name
        self.levels = levels
    }
}

/// A code this player has made that nobody has used yet.
public struct FriendInvitationPayload: Codable, Sendable, Equatable, Identifiable {
    public let requestID: String
    /// What this player will call whoever uses it.
    public let name: String
    public let code: String
    public let expiresAt: Date

    public var id: String { requestID }

    public init(requestID: String, name: String, code: String, expiresAt: Date) {
        self.requestID = requestID
        self.name = name
        self.code = code
        self.expiresAt = expiresAt
    }
}

/// `GET /friends`, and the answer to every change made to them.
public struct FriendsPayload: Codable, Sendable, Equatable {
    /// What this player's friends see of them.
    public let you: FriendLevels
    /// In the order they became friends. `FriendsPresentation` ranks them.
    public let friends: [FriendPayload]
    public let invitations: [FriendInvitationPayload]

    public init(you: FriendLevels, friends: [FriendPayload], invitations: [FriendInvitationPayload]) {
        self.you = you
        self.friends = friends
        self.invitations = invitations
    }
}

/// `POST /friends/invitations`. Sent again with the same `requestID`, after an
/// answer that was lost, it makes no second code.
public struct FriendInvitationRequest: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["requestID", "name"]

    public let requestID: String
    public let name: String

    public init(requestID: String = UUID().uuidString.lowercased(), name: String) {
        self.requestID = requestID
        self.name = name
    }
}

/// `POST /friends/accept`.
public struct FriendAcceptRequest: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["code", "name"]

    public let code: String
    public let name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }
}

/// `PUT /friends/:linkID`.
public struct FriendRenameRequest: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["name"]

    public let name: String

    public init(name: String) { self.name = name }
}

/// What a player may call a friend.
public enum FriendName {
    /// In Unicode scalars, which is what SQLite counts.
    public static let length = 1...40

    /// The name as it is kept, or nil if it cannot be.
    public static func kept(_ typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOneLine = name.unicodeScalars.allSatisfy {
            ![.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
        }
        return isOneLine && length.contains(name.unicodeScalars.count) ? name : nil
    }
}

/// The code one player gives another to become friends. It opens nothing else,
/// and is no use to anybody who does not already play.
public struct FriendCode: Sendable, Equatable {
    public static let length = 8
    /// No vowels, so it spells nothing, and nothing that looks like another:
    /// no 0, 1, I, L or O.
    public static let alphabet: [Character] = Array("BCDFGHJKMNPQRSTVWXYZ23456789")
    /// How long one can be used for.
    public static let life: TimeInterval = 14 * 24 * 60 * 60

    /// As it is kept and sent: eight characters, in capitals.
    public let text: String

    /// Reads one typed in any case, with any spaces or dashes in it.
    public init?(typed: String) {
        let text = typed.uppercased().filter { !$0.isWhitespace && !"-\u{2010}\u{2011}\u{2013}\u{2014}".contains($0) }
        guard text.count == Self.length, text.allSatisfy(Self.alphabet.contains) else { return nil }
        self.text = text
    }

    private init(text: String) { self.text = text }

    public static func random() -> FriendCode {
        FriendCode(text: String((0..<length).map { _ in alphabet.randomElement()! }))
    }

    /// As it is shown: `K7QF-2MXD`.
    public var grouped: String { "\(text.prefix(4))-\(text.suffix(4))" }
}
