import IronroadCore
import Logging

/// The players a background service works for, one after another.
///
/// The server's own player is always first, and is served even when the list of
/// accounts cannot be read. The list is read again on every pass, so a player let
/// in this minute needs no restart and one whose account is closed is left alone.
public struct EveryPlayer: Sendable {
    private let first: UserID
    private let open: (@Sendable () async throws -> [UserID])?
    private let meter: UsageMeter?

    /// `open` lists the accounts that are open. Without it there is one player.
    public init(_ first: UserID, open: (@Sendable () async throws -> [UserID])? = nil, meter: UsageMeter? = nil) {
        self.first = first
        self.open = open
        self.meter = meter
    }

    /// Does `work` for each player in turn, counted as that player's. What fails
    /// for one is logged as `failure`, and the next has their turn all the same.
    /// Throws only when the server is shutting down.
    func each(
        _ failure: Logger.Message, _ logger: Logger, isolation: isolated (any Actor)? = #isolation,
        _ work: (UserID) async throws -> Void
    ) async throws {
        var players = [first]
        do {
            players += try await open?().filter { $0 != first } ?? []
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            logger.error("Could not read the list of players", metadata: ["error": .string(String(describing: error))])
        }
        for player in players {
            try Task.checkCancellation()
            do {
                try await meter.job(for: player) { try await work(player) }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.error(failure, metadata: [
                    "player": .string(player.rawValue), "error": .string(String(describing: error))
                ])
            }
        }
    }
}
