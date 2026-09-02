import Foundation
import IronroadCore

/// Decides which account a request or an ingested workout belongs to.
///
/// This is the only place in Ironroad that answers that question. Every store
/// and every service receives a `UserID` rather than determining one, so adding
/// real accounts means writing a second conformance to this protocol and
/// changing nothing else.
public protocol CurrentUserResolving: Sendable {
    /// The account a request belongs to.
    ///
    /// `origin` is whatever the caller can offer about who is asking — a
    /// credential, a header, a webhook secret. The single-owner resolver
    /// ignores it entirely.
    func user(origin: CurrentUserOrigin) throws -> UserID
}

/// What a resolver is allowed to look at.
///
/// Deliberately small. A richer origin is a change to make when accounts exist
/// and there is something real to inspect; inventing fields now would be
/// speculative, and every one of them would be an opportunity for a client to
/// choose which rows it reads.
public enum CurrentUserOrigin: Sendable, Equatable {
    /// An authenticated API request from the phone or the Watch.
    case apiRequest
    /// A Hevy webhook delivery. One webhook secret means one account today.
    case webhookDelivery
    /// Server-initiated work with no request behind it, such as the
    /// neutral-deadline finaliser or failed-ingest retry.
    case backgroundService
}

/// The resolver for the current single-account deployment.
///
/// It ignores the origin entirely, and that is the point. A future resolver
/// will read a verified credential; until one exists, nothing a client sends
/// may influence which rows it reads, because the shared read key
/// authenticates the deployment rather than a person.
public struct SingleOwnerUserResolver: CurrentUserResolving {
    public init() {}

    public func user(origin: CurrentUserOrigin) throws -> UserID {
        .owner
    }
}
