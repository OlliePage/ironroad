import Foundation

/// A doubtful match (D4) asks "Same activity?"; the answer is final —
/// answered again is idempotent, the other answer afterwards is a conflict.
public enum ActivityAnswer: String, Codable, Sendable {
    case same
    case separate
}

public struct ActivityAnswerRequest: Codable, Sendable, Equatable {
    public let answer: ActivityAnswer

    public init(answer: ActivityAnswer) {
        self.answer = answer
    }
}

/// The route's response to an answer, recorded or repeated.
public struct ActivityAnswerReceiptPayload: Codable, Sendable, Equatable {
    public let recordID: String
    public let answer: ActivityAnswer
    /// One id for Same (the activity it joined); two for Separate (the
    /// activity it left pending on, then its own new one).
    public let activityIDs: [String]
    public let duplicate: Bool

    public init(recordID: String, answer: ActivityAnswer, activityIDs: [String], duplicate: Bool) {
        self.recordID = recordID
        self.answer = answer
        self.activityIDs = activityIDs
        self.duplicate = duplicate
    }
}
