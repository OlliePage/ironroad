import Foundation
import IronroadCore

/// Last night, as the moment that shows it refilling Energy: the moon gives
/// its light to the ring around the boot, once, on Home and on the Watch.
///
/// When a night is settled enough to show was question 51. The answer is the
/// rule Energy already keeps between two devices (`nightSettles`): an hour
/// after waking, when the Watch and iCloud have brought all of it. A standard
/// night with Sleep recovery off has nothing on its way, so it shows at once.
public struct MorningEnergyMoment: Sendable, Equatable, Identifiable {
    /// The small extra a night with enough Deep sleep brings.
    public struct TopUp: Sendable, Equatable {
        public let points: Int
        public let title: String

        public init(points: Int, title: String) {
            self.points = points
            self.title = title
        }
    }

    public let id: String
    /// "7h 42m asleep". Nil for a standard night, which nobody measured, and
    /// on the Watch, which is never sent how long the player slept.
    public let slept: String?
    public let isStandardNight: Bool
    /// What the night gave after the limit at 100, without the top-up.
    public let restored: Int
    public let topUp: TopUp?
    public let balanceBefore: Int
    public let balanceAfter: Int

    public init(id: String, slept: String?, isStandardNight: Bool, restored: Int, topUp: TopUp?,
                balanceBefore: Int, balanceAfter: Int) {
        self.id = id
        self.slept = slept
        self.isStandardNight = isStandardNight
        self.restored = restored
        self.topUp = topUp
        self.balanceBefore = balanceBefore
        self.balanceAfter = balanceAfter
    }

    /// Half a standard night. A sleep worth less is a nap: it counts, and the
    /// list of changes shows it, but nothing is made of it.
    public static let leastPoints = RecoveryEnergyRules.v3.assumedNightPoints / 2
    /// After this the morning is over.
    public static let lasts = RecoveryEnergyRefreshOrchestration.sameNightWindow
    /// A night can move after it has been shown: a late one takes a standard
    /// one's place, and a lie-in lengthens it. One that ends this soon after a
    /// showing is still the night that was shown.
    public static let sameMorning: TimeInterval = 6 * 60 * 60

    /// The night to show now, if there is one. `entries` run from oldest to
    /// newest. `readsSleep`: Apple Health may still send a night. `asOf`: when
    /// the entries were true, which on the Watch is when the iPhone sent them.
    /// A copy older than the settled night may hold only the first half of it.
    public static func latest(in entries: [RecoveryEnergyLedgerEntry], readsSleep: Bool,
                              lastShownAt: Date?, asOf: Date, now: Date) -> Self? {
        guard let place = entries.lastIndex(where: { $0.kind == .sleep && !isTopUp($0) }) else { return nil }
        let night = entries[place]
        let since = entries[(place + 1)...]
        // A workout has been paid for since, and Home has moved on to it.
        guard !since.contains(where: { $0.kind == .workout }), night.requestedDelta >= leastPoints else { return nil }

        let age = now.timeIntervalSince(night.effectiveAt)
        let settles = readsSleep || !night.isAssumedNight ? RecoveryEnergyCarryOver.nightSettles : 0
        guard min(asOf, now).timeIntervalSince(night.effectiveAt) >= settles, age < lasts else { return nil }
        if let lastShownAt, night.effectiveAt < lastShownAt.addingTimeInterval(sameMorning) { return nil }

        let extra = since.first.flatMap { isTopUp($0) && $0.id.hasPrefix(night.id) ? $0 : nil }
        let after = extra?.balanceAfter ?? night.balanceAfter
        // Energy was full already, so there is nothing to see.
        guard after > night.balanceBefore else { return nil }
        return Self(
            id: night.id,
            slept: night.sleepDurationSeconds == nil ? nil : night.detail,
            isStandardNight: night.isAssumedNight,
            restored: night.appliedDelta,
            topUp: extra.flatMap { $0.appliedDelta > 0 ? TopUp(points: $0.appliedDelta, title: $0.title) : nil },
            balanceBefore: night.balanceBefore,
            balanceAfter: after)
    }

    /// The Watch's copy of a top-up has another ending than the iPhone's own.
    private static func isTopUp(_ entry: RecoveryEnergyLedgerEntry) -> Bool {
        entry.kind == .sleep && (entry.isDeepSleepBonus || entry.id.hasSuffix(":bonus"))
    }
}

/// When this device last showed each account a morning. It keeps the time of
/// the showing and never the time of waking, which comes from Apple Health and
/// must not reach a backup.
public enum MorningEnergyMemory {
    public static let key = "energy.morning.shownAt.v1"

    public static func lastShownAt(account: String, in defaults: UserDefaults) -> Date? {
        (defaults.dictionary(forKey: key)?[account] as? Double).map(Date.init(timeIntervalSince1970:))
    }

    public static func record(at instant: Date, account: String, in defaults: UserDefaults) {
        var shown = defaults.dictionary(forKey: key) ?? [:]
        shown[account] = instant.timeIntervalSince1970
        defaults.set(shown, forKey: key)
    }
}

/// How the moment moves, by the seconds since it came up. Each mote of light
/// leaves the moon in turn, and the ring fills as they arrive.
public enum MorningEnergyTimeline {
    public static let motes = 10
    /// From the moon to the boot.
    static let flight: TimeInterval = 0.5
    static let filling: TimeInterval = 1.6
    /// The ring is full, and nothing moves any more.
    public static let settles: TimeInterval = flight + filling
    /// It goes by itself, with time to read it.
    public static let stays: TimeInterval = 6

    /// How much of the night is in the ring, 0 to 1.
    public static func share(at elapsed: TimeInterval) -> Double {
        let through = min(1, max(0, (elapsed - flight) / filling))
        return through * through * (3 - 2 * through)
    }

    public static func balance(of moment: MorningEnergyMoment, at elapsed: TimeInterval) -> Int {
        let gained = Double(moment.balanceAfter - moment.balanceBefore) * share(at: elapsed)
        return moment.balanceBefore + Int(gained.rounded())
    }

    /// Where a mote is: 0 at the moon, 1 at the boot. Nil when it is not in flight.
    public static func place(ofMote mote: Int, at elapsed: TimeInterval) -> Double? {
        let leaves = Double(mote) * filling / Double(motes)
        let through = (elapsed - leaves) / flight
        return (0..<1).contains(through) ? through : nil
    }
}

public enum MorningEnergyCopy {
    public static let title = "Energy restored"
    private static let standardNight = "Standard night"

    public static func restored(_ moment: MorningEnergyMoment) -> String { "+\(moment.restored) Energy" }
    /// "7h 42m asleep · +27 Energy", or only the points where nobody can say
    /// how long, as on the Watch.
    public static func line(_ moment: MorningEnergyMoment) -> String {
        [moment.isStandardNight ? standardNight : moment.slept, restored(moment)].compactMap { $0 }.joined(separator: " · ")
    }
    /// "+3 Deep sleep bonus", as the Energy card says it.
    public static func topUp(_ moment: MorningEnergyMoment) -> String? {
        moment.topUp.map { "+\($0.points) \($0.title)" }
    }
    public static func balance(_ moment: MorningEnergyMoment) -> String {
        "Energy: \(moment.balanceBefore) → \(moment.balanceAfter)"
    }

    /// Registers every line under `morningEnergy`, with sample figures.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "morningEnergy") {
            let night = MorningEnergyMoment(id: "sample", slept: "7h 42m asleep", isStandardNight: false, restored: 27,
                topUp: .init(points: 3, title: "Deep sleep bonus"), balanceBefore: 61, balanceAfter: 91)
            let standard = MorningEnergyMoment(id: "sample", slept: nil, isStandardNight: true, restored: 24, topUp: nil,
                balanceBefore: 61, balanceAfter: 85)
            return [title, restored(night), line(night), line(standard), balance(night)] + [topUp(night)].compactMap { $0 }
        }
    }
}
