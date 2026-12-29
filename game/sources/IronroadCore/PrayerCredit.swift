import Foundation

/// Turns a mindful session, and the day's running total, into the credited
/// minutes and XP decision 8's curve describes: the first
/// `CardioXP.Constants.prayerDailyMinuteCap` minutes of a day count in full,
/// the next `prayerHalfRateMinutes` at half, nothing beyond that.
///
/// Pure: no HealthKit, no clock of its own, no I/O. The phone reads sessions
/// and sleep intervals through `HealthKitMindfulClient` and
/// `HealthKitSleepClient`, then calls in here to size each session's award.
public enum PrayerCredit {

    /// One mindful session, as read from Health. `id` is the sample's own
    /// UUID (lowercased), matching the convention every other HealthKit
    /// adapter in the app uses for a derived award's identity.
    public struct Session: Sendable, Equatable, Identifiable {
        public let id: String
        public let start: Date
        public let end: Date

        public init(id: String, start: Date, end: Date) {
            self.id = id
            self.start = start
            self.end = end
        }
    }

    /// Minutes not overlapping sleep or a previously processed mindful range.
    /// All exclusions are unioned together so overlapping sleep and duplicate
    /// Health records never subtract the same minute twice.
    public static func creditableMinutes(
        of session: Session,
        excludingSleep sleep: [DateInterval],
        previouslyProcessed: [DateInterval] = []
    ) -> Double {
        guard session.start.timeIntervalSince1970.isFinite,
              session.end.timeIntervalSince1970.isFinite,
              session.end > session.start else { return 0 }
        let totalSeconds = session.end.timeIntervalSince(session.start)

        let clippedToSession: [DateInterval] = (sleep + previouslyProcessed).compactMap { interval in
            let start = max(interval.start, session.start)
            let end = min(interval.end, session.end)
            guard end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
        let overlapSeconds = union(clippedToSession)
            .reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }

        return max(0, totalSeconds - overlapSeconds) / 60
    }

    /// Merges overlapping or touching intervals into disjoint ones, sorted
    /// by start. `intervals` need not already be sorted or disjoint.
    public static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        guard !intervals.isEmpty else { return [] }
        let sorted = intervals.sorted { $0.start < $1.start }
        var merged: [DateInterval] = [sorted[0]]
        for interval in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(
                    start: last.start, end: max(last.end, interval.end)
                )
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// `"yyyy-MM-dd"` of `date` in `calendar`. The phone passes
    /// `Calendar.current`, so this is the phone's local calendar day; a
    /// fixed `Calendar` with an explicit `TimeZone` pins a boundary in
    /// tests. No `DateFormatter` and no `String(format:)` — the latter has
    /// unreliable formatting behaviour on Linux for some `Foundation`
    /// builds (see `IronroadQA/QACredentials.swift`) — so the components are
    /// read straight from the calendar and zero-padded by hand, and this
    /// runs identically on Darwin and Linux.
    public static func dayKey(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = zeroPadded(components.year ?? 0, width: 4)
        let month = zeroPadded(components.month ?? 0, width: 2)
        let day = zeroPadded(components.day ?? 0, width: 2)
        return "\(year)-\(month)-\(day)"
    }

    private static func zeroPadded(_ value: Int, width: Int) -> String {
        let text = String(value)
        guard text.count < width else { return text }
        return String(repeating: "0", count: width - text.count) + text
    }

    /// The award for one session: the increase in decision 8's curve between
    /// the day's credited minutes before this session and after it. Never
    /// negative — the curve is non-decreasing in its input — and zero once
    /// the day is already at or past its ceiling (75 credited minutes under
    /// v5's constants).
    public static func awardXP(
        sessionMinutes: Double,
        dayMinutesBefore: Double,
        constants: CardioXP.Constants
    ) throws -> Double {
        guard sessionMinutes.isFinite, sessionMinutes >= 0 else {
            throw CardioXP.Error.invalidDuration
        }
        let before = try CardioXP.prayerXP(mindfulMinutes: dayMinutesBefore, constants: constants)
        let after = try CardioXP.prayerXP(
            mindfulMinutes: dayMinutesBefore + sessionMinutes, constants: constants
        )
        return max(0, after - before)
    }
}

// MARK: - A day's finds

extension PrayerCredit {
    /// How much of a sitting's draw its day has not had yet, from 0 to 1. All
    /// of a London day's sittings share one set of finds, so that three of ten
    /// minutes find no more than one of thirty. `drawnXP` is what the day's
    /// other sittings were already drawn for.
    ///
    /// Every row of the chest and the clue scroll grows with the XP and stops
    /// at `GearDropTable.fullSizeBaseXP`, so a sitting's share of the way there
    /// is its share of every chance. The Barbell and the pilot's gear grow far
    /// beyond a day of sitting, and a pet goes by all the XP a skill has had:
    /// for those, short sittings never found more.
    public static func undrawnShare(ofSittingXP xp: Double, afterDrawing drawnXP: Double) -> Double {
        let full = GearDropTable.fullSizeBaseXP
        guard xp > 0, drawnXP.isFinite, drawnXP >= 0 else { return xp > 0 ? 1 : 0 }
        return (min(drawnXP + xp, full) - min(drawnXP, full)) / min(xp, full)
    }
}

// MARK: - Every device's sittings together

extension PrayerCredit {
    /// One mindful award already stored, as far as pricing the next one goes.
    public struct Paid: Sendable, Equatable {
        /// The time it covered, whether or not all of it was paid.
        public let interval: DateInterval
        /// The minutes it put towards the day's curve, or 0 when it is outside the day.
        public let dayMinutes: Double
        /// What it was paid, in minutes at the full rate, or 0 when it is outside the day.
        public let dayFullRateMinutes: Double

        public init(interval: DateInterval, dayMinutes: Double, dayFullRateMinutes: Double) {
            self.interval = interval
            self.dayMinutes = dayMinutes
            self.dayFullRateMinutes = dayFullRateMinutes
        }
    }

    /// What one sitting is paid, and the minutes it puts towards the day's curve.
    public struct Payable: Sendable, Equatable {
        public let xp: Double
        public let minutes: Double

        public init(xp: Double, minutes: Double) {
            self.xp = xp
            self.minutes = minutes
        }
    }

    /// Two devices can read one sitting a moment apart. When no more than this
    /// is new, and the device claims more, it has read one already paid for.
    public static let leftoverSeconds: Double = 5

    /// XP this close is the same figure, worked out in another order.
    private static let xpRounding: Double = 1e-6

    /// What a sitting is worth once every device's sittings are counted
    /// together: no minute is paid twice, and the day's curve runs once for the
    /// player. Never more than `asked`, the figure the device worked out from
    /// the sittings it had read itself.
    ///
    /// The day is priced on all its minutes at once, less what they were paid
    /// already, so the order in which sittings arrive takes nothing away.
    public static func payable(
        asked: Double, creditedMinutes: Double, startedAt: Date, endedAt: Date,
        paid: [Paid], constants: CardioXP.Constants
    ) throws -> Payable {
        let nothing = Payable(xp: 0, minutes: 0)
        guard endedAt > startedAt else { return nothing }
        let uncovered = creditableMinutes(of: Session(id: "", start: startedAt, end: endedAt),
                                          excludingSleep: [], previouslyProcessed: paid.map(\.interval))
        guard uncovered * 60 > leftoverSeconds || creditedMinutes <= uncovered + 1e-6 else { return nothing }
        let minutes = min(creditedMinutes, uncovered)
        let day = try CardioXP.prayerXP(
            mindfulMinutes: paid.reduce(minutes) { $0 + $1.dayMinutes }, constants: constants)
        let worth = day - paid.reduce(0) { $0 + $1.dayFullRateMinutes } * constants.prayerXPPerMinute
        // One device alone is paid the very figure it sent, never a rounding of it.
        guard worth < asked - xpRounding else { return Payable(xp: asked, minutes: minutes) }
        return worth > xpRounding ? Payable(xp: worth, minutes: minutes) : nothing
    }
}
