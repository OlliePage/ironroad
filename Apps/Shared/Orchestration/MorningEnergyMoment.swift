import Foundation
import IronroadCore

/// Last night, as the moment that shows what it did to Energy: the moon gives
/// its light to the ring around the boot, once, on Home and on the Watch.
///
/// It comes after every night that was measured, the poor ones too, and says
/// which it was (Ollie, 28 December 2026: a loss is shown, and by how much). A
/// night nobody recorded is said to be just that. It is never called poor.
///
/// When a night is settled enough to show was question 51. The answer is the
/// rule Energy already keeps between two devices (`nightSettles`): an hour
/// after waking, when the Watch and iCloud have brought all of it. A standard
/// night with Sleep recovery off has nothing on its way, so it shows at once.
public struct MorningEnergyMoment: Sendable, Equatable, Identifiable {
    /// What the title says of the night.
    public enum Kind: Sendable, Equatable {
        case restored
        /// Worth far less than `usual`, what a usual night gives this player.
        /// Nil while too few have been measured to know.
        case poor(usual: Int?)
        /// Energy stood at 100, so the night had nothing to add.
        case alreadyFull
        /// Sleep recovery is on, and Apple Health has shown no sleep.
        case unrecorded
    }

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
    public let kind: Kind
    /// "7h 42m asleep". Nil for a night nobody measured, and on the Watch,
    /// which is never sent how long the player slept.
    public let slept: String?
    public let isStandardNight: Bool
    /// What the night gave after the limit at 100, without the top-up.
    public let restored: Int
    public let topUp: TopUp?
    public let balanceBefore: Int
    public let balanceAfter: Int

    public init(id: String, kind: Kind = .restored, slept: String?, isStandardNight: Bool = false, restored: Int,
                topUp: TopUp? = nil, balanceBefore: Int, balanceAfter: Int) {
        self.id = id
        self.kind = kind
        self.slept = slept
        self.isStandardNight = isStandardNight
        self.restored = restored
        self.topUp = topUp
        self.balanceBefore = balanceBefore
        self.balanceAfter = balanceAfter
    }

    /// All that the night gave.
    public var given: Int { restored + (topUp?.points ?? 0) }

    static let standardPoints = RecoveryEnergyRules.v3.assumedNightPoints
    /// Half a standard night. A sleep worth less is a poor night if it ended in
    /// the morning, and otherwise a nap: that counts, and the list of changes
    /// shows it, but nothing is made of it.
    static let leastPoints = standardPoints / 2
    /// The player's usual night is the middle one of this many before it.
    static let usualNights = 14
    static let fewestForUsual = 5
    /// After this the morning is over.
    public static let lasts = RecoveryEnergyRefreshOrchestration.sameNightWindow
    /// A night can move after it has been shown: a late one takes a standard
    /// one's place, and a lie-in lengthens it. One that ends this soon after a
    /// showing is still the night that was shown.
    public static let sameMorning: TimeInterval = 6 * 60 * 60
    private static let day: TimeInterval = 24 * 60 * 60
    /// This long after the last recorded sleep ended, last night was not
    /// recorded: a day, an hour for a lie-in, and the hour a night takes to
    /// arrive. It ends when the rules pay a standard night instead.
    static let unrecordedAfter: TimeInterval = day + 60 * 60 + RecoveryEnergyCarryOver.nightSettles
    static let unrecordedUntil = RecoveryEnergyRefreshOrchestration.missingNightWait

    /// The night to show now, if there is one. `entries` run from oldest to
    /// newest. `readsSleep`: Apple Health may still send a night.
    /// `sleepWasRead`: it was asked, and answered. `usual`: only for the Watch,
    /// which holds too few nights to know. `asOf`: when the entries were true,
    /// which on the Watch is when the iPhone sent them. A copy older than the
    /// settled night may hold only the first half of it.
    public static func latest(in entries: [RecoveryEnergyLedgerEntry], usual: Int? = nil, readsSleep: Bool, sleepWasRead: Bool,
                              shown: MorningEnergyMemory.Shown, asOf: Date, now: Date, timeZone: TimeZone) -> Self? {
        if sleepWasRead, let missing = missingNight(in: entries, shown: shown, asOf: asOf, now: now, timeZone: timeZone) { return missing }
        let nights = Self.nights(in: entries, timeZone: timeZone)
        // Once a workout has been paid for, Home has moved on to it.
        guard let night = nights.last, !entries[night.first...].contains(where: { $0.kind == .workout }) else { return nil }

        let end = entries[night.last].effectiveAt
        let settles = readsSleep || !night.isStandard ? RecoveryEnergyCarryOver.nightSettles : 0
        guard min(asOf, now).timeIntervalSince(end) >= settles, now.timeIntervalSince(end) < lasts else { return nil }

        let before = entries[night.first].balanceBefore, after = entries[night.last].balanceAfter
        let kind: Kind
        if night.isStandard {
            // With Sleep recovery off nobody meant to measure it, and one that
            // changed nothing is no news.
            guard sleepWasRead || after > before else { return nil }
            kind = sleepWasRead ? .unrecorded : .restored
        } else {
            let usual = usual ?? usualNight(before: nights)
            // Under three quarters of a usual night, or half of a standard one.
            let isPoor = night.isWhole && (night.worth * 4 < (usual ?? standardPoints) * 3 || night.worth < leastPoints)
            kind = isPoor ? .poor(usual: usual) : after > before ? .restored : .alreadyFull
        }
        guard !shown.covers(kind, endingAt: end) else { return nil }
        return Self(id: night.row.id, kind: kind, slept: night.row.sleepDurationSeconds == nil ? nil : night.row.detail,
                    isStandardNight: night.isStandard, restored: night.row.appliedDelta, topUp: night.topUp,
                    balanceBefore: before, balanceAfter: after)
    }

    /// What a usual night gives this player, by the nights before the newest.
    /// Nil until enough have been measured.
    public static func usualNight(in entries: [RecoveryEnergyLedgerEntry], timeZone: TimeZone) -> Int? {
        usualNight(before: nights(in: entries, timeZone: timeZone))
    }

    private static func usualNight(before nights: [Night]) -> Int? {
        let worths = nights.dropLast().filter { !$0.isStandard }.suffix(usualNights).map(\.worth).sorted()
        return worths.count < fewestForUsual ? nil : worths[worths.count / 2]
    }

    /// A morning with no sleep to show for it, before the rules have paid
    /// anything in its place.
    private static func missingNight(in entries: [RecoveryEnergyLedgerEntry], shown: MorningEnergyMemory.Shown,
                                     asOf: Date, now: Date, timeZone: TimeZone) -> Self? {
        guard let balance = entries.last?.balanceAfter,
              let sleep = entries.last(where: { $0.kind == .sleep }), !sleep.isAssumedNight else { return nil }
        let morning = sleep.effectiveAt.addingTimeInterval(day)
        guard min(asOf, now).timeIntervalSince(sleep.effectiveAt) >= unrecordedAfter,
              now.timeIntervalSince(sleep.effectiveAt) < unrecordedUntil,
              hour(of: now, in: timeZone) >= 8, // As soon as a standard night of 07:00 would show, and not in the night itself.
              !entries.contains(where: { $0.kind == .workout && $0.effectiveAt >= morning }),
              !shown.covers(.unrecorded, endingAt: morning) else { return nil }
        return Self(id: "unrecorded-after:" + sleep.id, kind: .unrecorded, slept: nil, restored: 0,
                    balanceBefore: balance, balanceAfter: balance)
    }

    /// One night in the list, with the place of its row and of its top-up.
    private struct Night {
        let row: RecoveryEnergyLedgerEntry
        let first: Int
        var last: Int
        /// False if another sleep ended the same morning. A row ends at 12:00
        /// UTC, which in New York is while the player is still asleep, so each
        /// of the two may hold half a night, and half a night is not a poor one.
        let isWhole: Bool
        /// Before the limit at 100, with the top-up.
        var worth: Int
        var topUp: TopUp?
        var isStandard: Bool { row.isAssumedNight }
    }

    /// The nights in the list, oldest first, without the naps.
    private static func nights(in entries: [RecoveryEnergyLedgerEntry], timeZone: TimeZone) -> [Night] {
        var nights: [Night] = []
        var measured: Date?
        for (place, entry) in entries.enumerated() where entry.kind == .sleep {
            if isTopUp(entry) {
                guard var night = nights.last, entry.id.hasPrefix(night.row.id) else { continue }
                night.last = place
                night.worth += entry.requestedDelta
                night.topUp = entry.appliedDelta > 0 ? TopUp(points: entry.appliedDelta, title: entry.title) : nil
                nights[nights.count - 1] = night
                continue
            }
            var isWhole = true
            if !entry.isAssumedNight {
                isWhole = measured.map { entry.effectiveAt.timeIntervalSince($0) >= lasts } ?? true
                measured = entry.effectiveAt
                let endsInTheMorning = hour(of: entry.effectiveAt, in: timeZone) < 12
                guard entry.requestedDelta >= leastPoints || (isWhole && endsInTheMorning) else { continue }
            }
            nights.append(Night(row: entry, first: place, last: place, isWhole: isWhole, worth: entry.requestedDelta))
        }
        return nights
    }

    private static func hour(of instant: Date, in timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: instant)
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
    public struct Shown: Sendable, Equatable {
        public var night: Date?
        /// Kept apart: a night that arrives after its morning was called
        /// unrecorded has still not been shown.
        public var unrecorded: Date?

        public init(night: Date? = nil, unrecorded: Date? = nil) {
            self.night = night
            self.unrecorded = unrecorded
        }

        func covers(_ kind: MorningEnergyMoment.Kind, endingAt end: Date) -> Bool {
            [night, kind == .unrecorded ? unrecorded : nil].compactMap { $0 }
                .contains { end < $0.addingTimeInterval(MorningEnergyMoment.sameMorning) }
        }
    }

    public static let key = "energy.morning.shownAt.v1"
    public static let unrecordedKey = "energy.morning.unrecordedAt.v1"

    public static func shown(account: String, in defaults: UserDefaults) -> Shown {
        func at(_ key: String) -> Date? {
            (defaults.dictionary(forKey: key)?[account] as? Double).map(Date.init(timeIntervalSince1970:))
        }
        return Shown(night: at(key), unrecorded: at(unrecordedKey))
    }

    public static func record(_ kind: MorningEnergyMoment.Kind, at instant: Date, account: String, in defaults: UserDefaults) {
        let list = kind == .unrecorded ? unrecordedKey : key
        var shown = defaults.dictionary(forKey: list) ?? [:]
        shown[account] = instant.timeIntervalSince1970
        defaults.set(shown, forKey: list)
    }
}

/// How the moment moves, by the seconds since it came up. Each mote of light
/// leaves the moon in turn, and the ring fills as they arrive.
public enum MorningEnergyTimeline {
    /// One for each point the night gave, up to this many.
    static let mostMotes = 10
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

    public static func motes(of moment: MorningEnergyMoment) -> Int { min(mostMotes, max(0, moment.given)) }

    /// Where one of `count` motes is: 0 at the moon, 1 at the boot. Nil when it
    /// is not in flight.
    public static func place(ofMote mote: Int, of count: Int, at elapsed: TimeInterval) -> Double? {
        let leaves = Double(mote) * filling / Double(count)
        let through = (elapsed - leaves) / flight
        return (0..<1).contains(through) ? through : nil
    }
}

public enum MorningEnergyCopy {
    public static func title(_ moment: MorningEnergyMoment) -> String {
        switch moment.kind {
        case .restored: "Energy restored"
        case .poor: "A poor night: \(moment.given) Energy"
        case .alreadyFull: "Energy already full"
        case .unrecorded: "No sleep recorded"
        }
    }

    /// "7h 42m asleep · +27 Energy", or only the points where nobody can say
    /// how long, as on the Watch. A poor night has its points in the title.
    public static func line(_ moment: MorningEnergyMoment) -> String? {
        if case .poor = moment.kind { return moment.slept }
        let night: String? = moment.isStandardNight ? "Standard night" : moment.kind == .unrecorded ? "Last night" : moment.slept
        return [night, "+\(moment.restored) Energy"].compactMap { $0 }.joined(separator: " · ")
    }

    /// "+3 Deep sleep bonus", as the Energy card says it. Under a poor night,
    /// what it fell short of.
    public static func note(_ moment: MorningEnergyMoment) -> String? {
        guard case .poor(let usual) = moment.kind else { return moment.topUp.map { "+\($0.points) \($0.title)" } }
        return usual.map { "A usual night gives you \($0)" } ?? "A standard night gives \(MorningEnergyMoment.standardPoints)"
    }

    /// "Energy: 61 → 91", or "Energy: 61" where the night changed nothing.
    public static func balance(_ moment: MorningEnergyMoment) -> String {
        moment.balanceBefore == moment.balanceAfter ? "Energy: \(moment.balanceAfter)"
            : "Energy: \(moment.balanceBefore) → \(moment.balanceAfter)"
    }

    /// Registers every line under `morningEnergy`, with sample figures.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "morningEnergy") {
            MorningEnergyMoment.samples.flatMap { [title($0)] + [line($0), note($0)].compactMap { $0 } + [balance($0)] }
        }
    }
}

extension MorningEnergyMoment {
    /// Every kind of morning, for the register and for looking at.
    public static let samples = [good, poor, poorSoFar, full, standard, unrecorded, standIn]
    public static let good = Self(id: "sample:good", slept: "7h 42m asleep", restored: 27,
                                  topUp: .init(points: 3, title: "Deep sleep bonus"), balanceBefore: 61, balanceAfter: 91)
    public static let poor = Self(id: "sample:poor", kind: .poor(usual: 26), slept: "1h 20m asleep", restored: 4,
                                  balanceBefore: 61, balanceAfter: 65)
    /// Before enough nights have been measured to know a usual one.
    static let poorSoFar = Self(id: "sample:poor-so-far", kind: .poor(usual: nil), slept: "1h 20m asleep", restored: 4,
                                balanceBefore: 61, balanceAfter: 65)
    public static let full = Self(id: "sample:full", kind: .alreadyFull, slept: "7h 42m asleep", restored: 0,
                                  balanceBefore: 100, balanceAfter: 100)
    /// Sleep recovery off.
    public static let standard = Self(id: "sample:standard", slept: nil, isStandardNight: true, restored: 24,
                                      balanceBefore: 70, balanceAfter: 94)
    public static let unrecorded = Self(id: "sample:unrecorded", kind: .unrecorded, slept: nil, restored: 0,
                                        balanceBefore: 61, balanceAfter: 61)
    /// Unrecorded for so long that standard nights count again.
    public static let standIn = Self(id: "sample:stand-in", kind: .unrecorded, slept: nil, isStandardNight: true, restored: 24,
                                     balanceBefore: 61, balanceAfter: 85)
}
