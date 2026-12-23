import IronroadCore
import Observation

/// One sealed drop, opened on one screen. The workout result, the bag's clue
/// casket and the Adventure Log all open through this, so the same rules hold
/// on each: one request at a time, nothing shown or celebrated once the
/// connection has changed, and a celebration only for an opening the server
/// has just made while the player is still looking at it.
@MainActor
@Observable
public final class SealedRewardOpening {
    public private(set) var reveal: SealedRewardReveal
    /// First finds among the opened items, as the server's answer named them.
    public private(set) var newItemIDs: Set<String> = []
    /// The drop's id while this screen may play the opening it has just made.
    /// Nil for a drop opened before, unseen, or left since.
    public private(set) var freshOpenID: String?
    /// How often the player has left. An answer that arrives on a later visit
    /// than its tap cannot celebrate.
    @ObservationIgnored private var visit = 0

    public init(_ reveal: SealedRewardReveal) { self.reveal = reveal }

    /// The player left the screen, or the app. An opening still on its way
    /// keeps its receipt but has lost its celebration for good.
    public func leave() {
        visit &+= 1
        freshOpenID = nil
    }

    /// Answers a tap on the chest. Returns nil and asks for nothing while the
    /// chest is already opening or open.
    ///
    /// - Parameters:
    ///   - connection: Who is being asked. An answer or an error that arrives
    ///     for anyone else is dropped whole.
    ///   - isOnScreen: Read when the answer arrives, never at the tap, and
    ///     before `answered`.
    ///   - answered: Runs once the answer, or the refusal, can be shown. A screen
    ///     the player has left may come back for it, without a celebration.
    ///   - opened: Runs for every opened drop, new or not, so whatever offered
    ///     it can let go of it.
    ///   - refreshItemLog: Runs last, after a failure too.
    @discardableResult
    public func open<Connection: Equatable & Sendable>(
        connection: @escaping @MainActor () -> Connection,
        request: @escaping @MainActor (String) async throws -> OpenDropsResponse,
        failureMessage: @escaping @MainActor (any Error) -> String,
        newItems: @escaping @MainActor (OpenDropsResponse, Connection) -> Set<String>,
        isOnScreen: @escaping @MainActor () -> Bool,
        celebrate: @escaping @MainActor (CelebrationSize) -> Void,
        answered: @escaping @MainActor () -> Void = {},
        opened: @escaping @MainActor () async -> Void,
        refreshItemLog: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never>? {
        guard reveal.beginOpening() else { return nil }
        newItemIDs = []
        freshOpenID = nil
        let owner = connection()
        let visit = visit
        let dropID = reveal.dropID
        return Task { @MainActor in
            guard !Task.isCancelled, connection() == owner else { return }
            do {
                let response = try await request(dropID)
                guard !Task.isCancelled, connection() == owner else { return }
                reveal.finish(response)
                newItemIDs = newItems(response, owner)
            } catch {
                guard !Task.isCancelled, connection() == owner else { return }
                reveal.fail(message: failureMessage(error))
            }
            let watching = visit == self.visit && isOnScreen()
            answered()
            // Only an open the server just performed; an already-opened or
            // empty answer is not a new reward.
            if watching, let event = OpenedDropCelebration.event(for: reveal) {
                freshOpenID = dropID
                celebrate(event.size)
            }
            if case .opened = reveal.state { await opened() }
            await refreshItemLog()
        }
    }
}
