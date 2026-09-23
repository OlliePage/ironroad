import Foundation

/// One diary's display identity: id, name, motto and icon, independent of
/// its tasks.
public struct DiaryDefinition: Sendable, Equatable, Identifiable {
    public let id: DiaryID
    public let name: String
    public let motto: String
    public let icon: String

    public init(id: DiaryID, name: String, motto: String, icon: String) {
        self.id = id
        self.name = name
        self.motto = motto
        self.icon = icon
    }
}

public struct DiaryRewardLine: Sendable, Equatable {
    public let itemID: ItemID
    public let quantity: Int

    public init(itemID: ItemID, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}

/// The runtime shape of a checked `ContentDocument`: the same kind of
/// 125-task catalogue `LegacyDiaryCatalogue` hard-codes, built instead from
/// rows Ollie edits. `init` refuses to build one from a document
/// `ContentChecker` rejects, so a bad row never reaches the judge.
public struct DiaryCatalogue: Sendable, Equatable {
    public let document: ContentDocument
    public let diaries: [DiaryDefinition]            // by position, then id
    public let tasks: [DiaryTask]                    // by diary position, tier, position, id
    public let movements: [String: DiaryLiftMatcher]

    public init(document: ContentDocument, knownItemIDs: Set<String> = ContentChecker.catalogueItemIDs) throws(ContentCheckFailure) {
        let problems = ContentChecker.problems(in: document, knownItemIDs: knownItemIDs)
        guard problems.isEmpty else { throw ContentCheckFailure(problems: problems) }

        self.document = document
        let movements = Dictionary(uniqueKeysWithValues: document.movements.map { ($0.id, $0.matcher()) })
        self.movements = movements

        self.diaries = document.diaries
            .sorted { $0.position != $1.position ? $0.position < $1.position : $0.id < $1.id }
            .map { DiaryDefinition(id: DiaryID(rawValue: $0.id)!, name: $0.name, motto: $0.motto, icon: $0.icon) }

        // Each diary's index in `diaries` (already tie-broken by id), not
        // its raw `position`: two diaries sharing a position would
        // otherwise compare equal on that key and fall through to sort
        // tasks tier-by-tier across diaries instead of diary-by-diary.
        let diaryRank = Dictionary(uniqueKeysWithValues: diaries.enumerated().map { ($1.id.rawValue, $0) })
        self.tasks = document.tasks
            .sorted { lhs, rhs in
                let leftRank = diaryRank[lhs.diaryID]!
                let rightRank = diaryRank[rhs.diaryID]!
                if leftRank != rightRank { return leftRank < rightRank }
                let leftTier = DiaryTier(rawValue: lhs.tier)!
                let rightTier = DiaryTier(rawValue: rhs.tier)!
                if leftTier != rightTier { return leftTier < rightTier }
                if lhs.position != rhs.position { return lhs.position < rhs.position }
                return lhs.id < rhs.id
            }
            .map { row in
                DiaryTask(row.id, DiaryID(rawValue: row.diaryID)!, DiaryTier(rawValue: row.tier)!, row.text,
                          detail: row.detail,
                          DiaryCheckKind(rawValue: row.checkKind)!.requirement(for: row, movements: movements))
            }
    }

    public func tasks(in diary: DiaryID, tier: DiaryTier) -> [DiaryTask] {
        tasks.filter { $0.diary == diary && $0.tier == tier }
    }

    public func task(_ id: String) -> DiaryTask? {
        tasks.first { $0.id == id }
    }

    public func definition(_ diary: DiaryID) -> DiaryDefinition? {
        diaries.first { $0.id == diary }
    }

    public func rewards(diary: DiaryID, tier: DiaryTier) -> [DiaryRewardLine] {
        document.rewards
            .filter { $0.diaryID == diary.rawValue && $0.tier == tier.rawValue }
            .map { DiaryRewardLine(itemID: ItemID(rawValue: $0.itemID), quantity: $0.quantity) }
    }
}
