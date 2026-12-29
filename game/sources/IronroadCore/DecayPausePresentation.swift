import Foundation

/// What the phone may claim from a decay-pause snapshot, independently of
/// whether the server's raw pause row is still open. This is presentation
/// only; it does not change any decay, import, reward or allowance rule.
public struct DecayPausePresentation: Equatable, Sendable {
    /// The last instant covered by this snapshot's current-year allowance.
    /// A new UTC year requires another read, never an inferred renewal.
    public let deadline: Date?
    public let isClosed: Bool
    public let isConfirmed: Bool

    public init(snapshot: DecayPauseStatePayload?, isLastKnown: Bool, now: Date) {
        deadline = Self.deadline(for: snapshot)
        isClosed = now.timeIntervalSinceReferenceDate.isFinite
            && deadline.map { now < $0 } == true
        isConfirmed = isClosed && !isLastKnown
    }

    private static func deadline(for snapshot: DecayPauseStatePayload?) -> Date? {
        guard let snapshot, let active = snapshot.active,
              snapshot.asOf.timeIntervalSinceReferenceDate.isFinite,
              active.startedAt.timeIntervalSinceReferenceDate.isFinite,
              active.startedAt <= snapshot.asOf,
              snapshot.allowanceSeconds.isFinite, snapshot.allowanceSeconds >= 0,
              snapshot.remainingSeconds.isFinite, snapshot.remainingSeconds >= 0,
              snapshot.remainingSeconds <= snapshot.allowanceSeconds,
              (1...9998).contains(snapshot.year) else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard utc.component(.year, from: snapshot.asOf) == snapshot.year,
              let yearEnd = utc.date(from: DateComponents(year: snapshot.year + 1, month: 1, day: 1))
        else { return nil }
        // The API has already deducted pause time through asOf. Its optional
        // cutoff is normally nil until allowance was actually exhausted.
        var end = min(snapshot.asOf.addingTimeInterval(snapshot.remainingSeconds), yearEnd)
        if let cutoff = active.endsByAllowanceAt {
            guard cutoff.timeIntervalSinceReferenceDate.isFinite,
                  cutoff >= active.startedAt else { return nil }
            end = min(end, cutoff)
        }
        return end
    }
}
