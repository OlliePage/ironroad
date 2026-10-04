import IronroadCore

/// What the server confirmed for one spend. The reveal, the result card and
/// the Watch reply all read this, never the preview and never a parsed string.
public struct LampRitualOutcome: Sendable, Equatable, Identifiable {
    public let requestID: String
    public let skill: Skill
    public let grade: LampGrade?
    public let quantity: Int
    public let xp: Int
    public let levelBefore: Int
    public let levelAfter: Int
    public let duplicate: Bool

    public var id: String { requestID }
    public var crossedLevel: Bool { levelAfter > levelBefore }

    public init(response: LampSpendResponse) {
        requestID = response.requestID
        skill = response.skill
        grade = LampGrade(itemID: ItemID(rawValue: response.itemID))
        quantity = response.quantity
        xp = response.xp
        levelBefore = response.levelBefore
        levelAfter = response.levelAfter
        duplicate = response.duplicate
    }

    /// The payout the app worked out before sending, shown at once while the server confirms.
    /// It carries no request id; the server's outcome replaces it when the reply arrives.
    public init(predicted preview: LampSpend.Outcome, skill: Skill, grade: LampGrade, quantity: Int) {
        requestID = ""
        self.skill = skill
        self.grade = grade
        self.quantity = quantity
        xp = preview.xp
        levelBefore = preview.levelBefore
        levelAfter = preview.levelAfter
        duplicate = false
    }
}

/// Why a spend did not produce an outcome, by what the app knows. Only the
/// `writeKeyMissing`, `notSent` and `refused` prove nothing was spent; the rest
/// leave an earlier rub unconfirmed.
public enum LampRitualFailure: Sendable, Equatable {
    case writeKeyMissing, notSent, refused, unconfirmed, recoveryBlocked, checkNeedsWriteKey

    public var message: String {
        switch self {
        case .writeKeyMissing: LampSpendPresentation.failureWriteKey
        case .notSent: LampRitualCopy.notSent
        case .refused: LampSpendPresentation.failureNotApplied
        case .unconfirmed: LampRitualCopy.unconfirmed
        case .recoveryBlocked: LampRitualCopy.recoveryBlocked
        case .checkNeedsWriteKey: LampRitualCopy.checkNeedsWriteKey
        }
    }

    public var needsCheckResult: Bool { self == .unconfirmed || self == .recoveryBlocked || self == .checkNeedsWriteKey }
}
