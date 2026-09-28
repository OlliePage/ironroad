import Foundation
import IronroadCore

/// `POST /content` (the route and its publishing key are Task 7): publishes
/// a whole content document as the next numbered version, or answers with
/// the version already stored when the document is byte-for-byte identical
/// to it. Built whether or not diaries are enabled, so Ollie can publish and
/// rehearse a list before `DIARIES_ENABLED` is ever flipped on.
public enum ContentStoreError: Error, Sendable, Equatable {
    case invalid([ContentProblem])
}

public protocol ContentStore: Sendable {
    func publish(_ document: ContentDocument, at date: Date) async throws -> ContentPublishReceipt
}
