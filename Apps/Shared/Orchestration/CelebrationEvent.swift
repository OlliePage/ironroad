import IronroadCore

/// A causal reward identity and its approved intensity. This model grants
/// nothing, acknowledges nothing and never starts presentation or feedback.
public struct CelebrationEvent: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case xp, equipped, commonDrop
        case levelUp(Skill), casket, diaryTier, equipmentFound, fightWon
        case level99(Skill), petWon(Skill), wholeDiary, returnAfterGap
        case lamp(LampGrade)
    }

    public struct ID: Sendable, Hashable {
        public let sourceID: String
        public let kind: String
    }

    public let sourceID: String
    public let kind: Kind
    public init(sourceID: String, kind: Kind) { self.sourceID = sourceID; self.kind = kind }

    public var size: CelebrationSize {
        switch kind {
        case .xp, .equipped, .commonDrop: .small
        case .levelUp, .casket, .diaryTier, .equipmentFound, .fightWon: .medium
        case .level99, .petWon, .wholeDiary, .returnAfterGap: .large
        case .lamp(let grade): CelebrationSize.forLamp(grade)
        }
    }

    public var id: ID { .init(sourceID: sourceID, kind: kind.identity) }
}

private extension CelebrationEvent.Kind {
    var identity: String {
        switch self {
        case .xp: "xp"
        case .equipped: "equipped"
        case .commonDrop: "commonDrop"
        case .levelUp(let skill): "levelUp:\(skill.rawValue)"
        case .casket: "casket"
        case .diaryTier: "diaryTier"
        case .equipmentFound: "equipmentFound"
        case .fightWon: "fightWon"
        case .level99(let skill): "level99:\(skill.rawValue)"
        case .petWon(let skill): "petWon:\(skill.rawValue)"
        case .wholeDiary: "wholeDiary"
        case .returnAfterGap: "returnAfterGap"
        case .lamp(let grade): "lamp:\(grade.rawValue)"
        }
    }
}
