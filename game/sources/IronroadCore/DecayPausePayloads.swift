import Foundation

/// Atrophy's manual pause: the wire shapes for `GET /decay/pause`,
/// `POST /decay/pause` and `POST /decay/pause/end`. Mirrors
/// `BodyMassPayloads.swift`: the same date coding (`APIJSONCoding`'s RFC 3339
/// strategy applies to every `Date` field here through the shared
/// encoder/decoder), the same doc-comment style.
public struct DecayPauseStatePayload: Codable, Sendable, Equatable {
    /// The one pause open right now, if any.
    public let active: ActivePause?
    /// UTC calendar year of `asOf` -- the year `remainingSeconds` is left in.
    public let year: Int
    /// Server time this state was resolved at.
    public let asOf: Date
    public let allowanceSeconds: Double
    /// What remains of `year`'s allowance, after truncation.
    public let remainingSeconds: Double
    /// Every effective (already-truncated) interval touching `year`.
    public let pausesThisYear: [PauseSummary]

    public init(
        active: ActivePause?,
        year: Int,
        asOf: Date,
        allowanceSeconds: Double,
        remainingSeconds: Double,
        pausesThisYear: [PauseSummary]
    ) {
        self.active = active
        self.year = year
        self.asOf = asOf
        self.allowanceSeconds = allowanceSeconds
        self.remainingSeconds = remainingSeconds
        self.pausesThisYear = pausesThisYear
    }

    public struct ActivePause: Codable, Sendable, Equatable {
        public let pauseID: String
        public let startedAt: Date
        /// When the running year's allowance would truncate this pause, if
        /// it would at all before it is ended by hand.
        public let endsByAllowanceAt: Date?

        public init(pauseID: String, startedAt: Date, endsByAllowanceAt: Date?) {
            self.pauseID = pauseID
            self.startedAt = startedAt
            self.endsByAllowanceAt = endsByAllowanceAt
        }
    }

    public struct PauseSummary: Codable, Sendable, Equatable {
        public let startedAt: Date
        public let endedAt: Date?

        public init(startedAt: Date, endedAt: Date?) {
            self.startedAt = startedAt
            self.endedAt = endedAt
        }
    }
}
