import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// `pl-xp-history`: the two XP logs of each account, set side by side by
/// themselves (`docs/product/2026-12-29-xp-history.md`). They only look: no XP,
/// level, loot or notice comes of them.
public protocol XPLogStore: Sendable {
    /// Adds a line to the history for every change to a skill's XP since the
    /// last time. True if there was one.
    func keep(at now: Date, for user: UserID) async throws -> Bool
    /// Keeps the XP the phone was sent, if the history has gained a line since
    /// the last set or the day has none.
    func keepSent(_ totals: [SkillTotals], at now: Date, for user: UserID) async throws
    /// Works both figures out for the same second and keeps them, skill by
    /// skill. It costs one replay of the account's history, half of what
    /// `GET /skills` does. Returns the skills that differ.
    func compare(_ occasion: XPCheckOccasion, at now: Date, for user: UserID) async throws -> [XPDifference]
    /// Speaks whenever a row that XP is added up from has changed.
    func changes() -> AsyncStream<Void>
}

public enum XPCheckOccasion: String, Sendable, CaseIterable {
    /// The server started, or the day turned: the books have just had their
    /// fading written for this very second, so that is compared as well.
    case start, day
    /// A workout, a correction, a grant or a deletion. The books get their
    /// fading at night, so until then it is not a difference.
    case change

    public var comparesFading: Bool { self != .change }
}

/// One skill in which the two logs do not agree.
public struct XPDifference: Sendable, Equatable {
    /// They must agree to within this.
    public static let allowed = 1.0

    public let skill: Skill
    public let booksXP: Double
    public let phoneXP: Double
    /// When the first entry was in which they part.
    public let partedAt: Date?

    public init(skill: Skill, booksXP: Double, phoneXP: Double, partedAt: Date?) {
        self.skill = skill
        self.booksXP = booksXP
        self.phoneXP = phoneXP
        self.partedAt = partedAt
    }
}

extension XPLogStore {
    /// Never throws: what fails here is logged, and nothing else fails with it.
    func keepAndCompare(_ occasion: XPCheckOccasion, at now: Date, for user: UserID, logger: Logger) async {
        do {
            let gained = try await keep(at: now, for: user)
            guard gained || occasion != .change else { return }
            for found in try await compare(occasion, at: now, for: user) {
                logger.error("The two XP logs differ", metadata: [
                    "player": .string(user.rawValue), "skill": .string(found.skill.rawValue),
                    "difference": .stringConvertible((found.phoneXP - found.booksXP).rounded()),
                    "firstEntryAt": .string(found.partedAt?.formatted(.iso8601) ?? "unknown")
                ])
            }
        } catch is CancellationError {
        } catch {
            logger.error("Could not keep the XP logs", metadata: [
                "player": .string(user.rawValue), "error": .string(String(describing: error))
            ])
        }
    }
}

/// Keeps the logs after each workout, correction, grant and deletion. The start
/// of the server and each new day are `SkillDecayService`'s, which has just
/// brought the books up to the second.
public struct XPLogService: Service {
    private let store: any XPLogStore
    private let players: EveryPlayer
    private let settle: Duration
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger: Logger

    /// - Parameter settle: One save is written in several steps. This long after
    ///   the first, they are read together.
    public init(
        store: any XPLogStore, players: EveryPlayer, settle: Duration = .seconds(5),
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        logger: Logger = Logger(label: "ironroad.xp-logs")
    ) {
        self.store = store
        self.players = players
        self.settle = settle
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    for await _ in store.changes() {
                        try await sleep(settle)
                        try await players.each("Could not keep the XP logs", logger) { player in
                            await store.keepAndCompare(.change, at: now(), for: player, logger: logger)
                        }
                    }
                    // Only a database that cannot be watched ends the stream.
                    try Task.checkCancellation()
                    try await sleep(.seconds(60))
                }
            }
        } catch is CancellationError {
            // Shutting down ends the service.
        }
    }
}
