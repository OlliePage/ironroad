import Foundation
import IronroadCore

public enum DiaryStoreError: Error, Sendable, Equatable {
    case unavailable
    case notFound
    case invalid(String)
    case tierIncomplete
}

/// `GET /diaries`, `POST /diaries/outings`, `POST /diaries/seen` and
/// `POST /diaries/{diary}/{tier}/claim`.
public protocol DiaryStore: Sendable {
    func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload
    func recordOutings(_ submission: DiaryOutingSubmission, at date: Date, for user: UserID) async throws -> DiaryOutingReceipt
    func acknowledge(_ request: DiaryAcknowledgement, at date: Date, for user: UserID) async throws -> DiaryAcknowledgementReceipt
    func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date, for user: UserID) async throws -> DiaryRewardClaimReceipt
}
