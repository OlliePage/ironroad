import IronroadCore
import Observation

/// STUB for the failing tests: it never opens anything.
@MainActor
@Observable
public final class SealedRewardOpening {
    public private(set) var reveal: SealedRewardReveal
    public private(set) var newItemIDs: Set<String> = []
    public private(set) var freshOpenID: String?

    public init(_ reveal: SealedRewardReveal) { self.reveal = reveal }

    public func leave() {}

    @discardableResult
    public func open<Connection: Equatable & Sendable>(
        connection: @escaping @MainActor () -> Connection,
        request: @escaping @MainActor (String) async throws -> OpenDropsResponse,
        failureMessage: @escaping @MainActor (any Error) -> String,
        newItems: @escaping @MainActor (OpenDropsResponse, Connection) -> Set<String>,
        isOnScreen: @escaping @MainActor () -> Bool,
        celebrate: @escaping @MainActor (CelebrationSize) -> Void,
        opened: @escaping @MainActor () async -> Void,
        refreshItemLog: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never>? { nil }
}
