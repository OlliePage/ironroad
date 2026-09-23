import Foundation
import IronroadCore

public enum DiaryStoreError: Error, Sendable, Equatable {
    case unavailable
    case notFound
    case invalid(String)
    case tierIncomplete
    /// `strike`: the task named is not currently ticked.
    case taskNotDone
    /// `restore`: the task named has no strike on record.
    case taskNotStruck
}

/// `GET /diaries`, `POST /diaries/outings`, `POST /diaries/seen`,
/// `POST /diaries/{diary}/{tier}/claim` and the two strike routes.
public protocol DiaryStore: Sendable {
    func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload
    func recordOutings(_ submission: DiaryOutingSubmission, at date: Date, for user: UserID) async throws -> DiaryOutingReceipt
    func acknowledge(_ request: DiaryAcknowledgement, at date: Date, for user: UserID) async throws -> DiaryAcknowledgementReceipt
    func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date, for user: UserID) async throws -> DiaryRewardClaimReceipt
    /// `POST /diaries/tasks/:taskID/strike`: strikes the task's current
    /// evidence. `.notFound` for an unknown task, `.taskNotDone` when the
    /// task is not currently ticked.
    func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload
    /// `POST /diaries/tasks/:taskID/restore`: removes the task's most recent
    /// strike. `.notFound` for an unknown task, `.taskNotStruck` when the
    /// task has no strike on record.
    func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload
}
