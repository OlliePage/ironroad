import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The morning Energy moment")
struct MorningEnergyMomentTests {
    /// 07:00 UTC on 16 January 2027.
    private let woke = Date(timeIntervalSince1970: 1_800_082_800)

    private func night(_ points: Int, at end: Date? = nil, seconds: Int? = 27_720, detail: String? = "7h 42m asleep") -> RecoveryEnergyEvent {
        .init(id: "sleep:v1:20833", kind: .sleep, effectiveAt: end ?? woke, requestedDelta: points, title: "Sleep recovery",
              detail: detail, sleepDurationSeconds: seconds)
    }
    private func topUp(_ points: Int) -> RecoveryEnergyEvent {
        .init(id: "sleep:v1:20833:deep-bonus", kind: .sleep, effectiveAt: woke, requestedDelta: points, title: "Deep sleep bonus",
              detail: "1h 35m Deep sleep · 1.1× recovery", sleepDurationSeconds: nil)
    }
    private var standardNight: RecoveryEnergyEvent {
        .init(id: RecoveryEnergyEvent.assumedNightIDPrefix + "2027-01-16", kind: .sleep, effectiveAt: woke, requestedDelta: 24,
              title: "Standard night", detail: "Standard 8-hour night", sleepDurationSeconds: nil)
    }
    private func workout(costing cost: Int, hoursAfterWaking hours: Double) -> RecoveryEnergyEvent {
        RecoveryEnergyWorkoutDebit(workoutID: "w\(hours)", occurredAt: woke.addingTimeInterval(hours * 3_600), title: "Push",
                                   cost: cost, formulaVersion: 1).event
    }
    /// Energy is at 65 before the night, unless `before` says otherwise.
    private func entries(_ events: [RecoveryEnergyEvent], before cost: Int = 35) throws -> [RecoveryEnergyLedgerEntry] {
        try RecoveryEnergyLedger.replay([workout(costing: cost, hoursAfterWaking: -12)] + events).entries
    }
    private func look(_ entries: [RecoveryEnergyLedgerEntry], readsSleep: Bool = true, shown: Date? = nil,
                      asOf: Date? = nil, minutesAfterWaking minutes: Double) -> MorningEnergyMoment? {
        let now = woke.addingTimeInterval(minutes * 60)
        return MorningEnergyMoment.latest(in: entries, readsSleep: readsSleep, lastShownAt: shown, asOf: asOf ?? now, now: now)
    }

    @Test("A measured night shows from an hour after waking until the morning is over")
    func settles() throws {
        let entries = try entries([night(27)])
        #expect(look(entries, minutesAfterWaking: 59) == nil)
        let moment = try #require(look(entries, minutesAfterWaking: 60))
        #expect(moment.balanceBefore == 65 && moment.balanceAfter == 92)
        #expect(MorningEnergyCopy.line(moment) == "7h 42m asleep · +27 Energy")
        #expect(MorningEnergyCopy.topUp(moment) == nil)
        #expect(MorningEnergyCopy.balance(moment) == "Energy: 65 → 92")
        #expect(look(entries, minutesAfterWaking: 12 * 60 - 1) != nil)
        #expect(look(entries, minutesAfterWaking: 12 * 60) == nil)
    }

    @Test("A standard night waits only while Apple Health may still send the real one")
    func standardNights() throws {
        let entries = try entries([standardNight])
        let moment = try #require(look(entries, readsSleep: false, minutesAfterWaking: 0))
        #expect(MorningEnergyCopy.line(moment) == "Standard night · +24 Energy")
        #expect(look(entries, readsSleep: true, minutesAfterWaking: 30) == nil)
        #expect(look(entries, readsSleep: true, minutesAfterWaking: 60) != nil)
    }

    @Test("The Deep sleep bonus has a line of its own and fills the ring too")
    func bonus() throws {
        let moment = try #require(look(try entries([night(27), topUp(3)]), minutesAfterWaking: 90))
        #expect(moment.restored == 27)
        #expect(MorningEnergyCopy.topUp(moment) == "+3 Deep sleep bonus")
        #expect(MorningEnergyCopy.balance(moment) == "Energy: 65 → 95")
    }

    @Test("What the limit at 100 kept back is not claimed, and a night into full Energy says nothing")
    func fullEnergy() throws {
        let clipped = try #require(look(try entries([night(27), topUp(3)], before: 12), minutesAfterWaking: 90))
        #expect(clipped.restored == 12 && clipped.topUp == nil && clipped.balanceAfter == 100)
        let full = try RecoveryEnergyLedger.replay([night(27)]).entries
        #expect(look(full, minutesAfterWaking: 90) == nil)
    }

    @Test("Rest since waking changes nothing; a workout since ends the morning")
    func since() throws {
        let rest = RecoveryEnergyEvent(id: "passive:v1:x:4", kind: .passiveRest, effectiveAt: woke.addingTimeInterval(3_600),
                                       requestedDelta: 1, title: "Passive recovery", detail: nil, sleepDurationSeconds: nil)
        #expect(look(try entries([night(27), rest]), minutesAfterWaking: 120)?.balanceAfter == 92)
        #expect(look(try entries([night(27), workout(costing: 20, hoursAfterWaking: 1)]), minutesAfterWaking: 120) == nil)
    }

    @Test("A nap is worth less than half a standard night and gets no moment")
    func naps() throws {
        #expect(look(try entries([night(11)]), minutesAfterWaking: 90) == nil)
        #expect(look(try entries([night(12)]), minutesAfterWaking: 90) != nil)
        #expect(look([], minutesAfterWaking: 90) == nil)
    }

    @Test("A night is shown once, even if it is lengthened or replaced after; the next one is new")
    func once() throws {
        let shown = woke.addingTimeInterval(65 * 60)
        #expect(look(try entries([night(27)]), shown: shown, minutesAfterWaking: 90) == nil)
        let lieIn = try entries([night(28, at: woke.addingTimeInterval(3 * 3_600))])
        #expect(look(lieIn, shown: shown, minutesAfterWaking: 5 * 60) == nil)
        #expect(look(try entries([night(27)]), shown: shown.addingTimeInterval(-86_400), minutesAfterWaking: 90) != nil)
        // Shown as late as it can be, and the player up early the next day.
        #expect(look(try entries([night(27)]), shown: woke.addingTimeInterval(-11 * 3_600), minutesAfterWaking: 90) != nil)
    }

    @Test("What the iPhone sends the Watch still makes a moment, without how long or how deep")
    func onTheWatch() throws {
        let sent = RecoveryEnergyDeviceSnapshot(storeInstanceID: "phone", revision: 1, balance: 95, band: .energized,
            entries: try entries([night(27), topUp(3)]), sleepState: .active, refreshedAt: woke)
        let moment = try #require(look(sent.entries, minutesAfterWaking: 90))
        #expect(moment.slept == nil)
        #expect(MorningEnergyCopy.line(moment) == "+27 Energy")
        #expect(MorningEnergyCopy.topUp(moment) == "+3 Sleep bonus")
        #expect(MorningEnergyCopy.balance(moment) == "Energy: 65 → 95")
    }

    @Test("The Watch waits for a copy sent after the night settled: an older one may hold half of it")
    func anOldCopy() throws {
        let entries = try entries([night(14)])
        #expect(look(entries, asOf: woke.addingTimeInterval(10 * 60), minutesAfterWaking: 240) == nil)
        #expect(look(entries, asOf: woke.addingTimeInterval(60 * 60), minutesAfterWaking: 240) != nil)
    }

    @Test("Each account has its own memory, of the showing and not of the waking")
    func memory() throws {
        let name = "morning-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(MorningEnergyMemory.lastShownAt(account: "a", in: defaults) == nil)
        MorningEnergyMemory.record(at: woke, account: "a", in: defaults)
        MorningEnergyMemory.record(at: woke.addingTimeInterval(60), account: "b", in: defaults)
        #expect(MorningEnergyMemory.lastShownAt(account: "a", in: defaults) == woke)
        #expect(MorningEnergyMemory.lastShownAt(account: "b", in: defaults) == woke.addingTimeInterval(60))
    }

    @Test("The ring starts where Energy was, only rises, and ends where it is before the moment goes")
    func timeline() throws {
        let moment = try #require(look(try entries([night(27)]), minutesAfterWaking: 90))
        let figures = stride(from: 0.0, through: MorningEnergyTimeline.stays, by: 0.05)
            .map { MorningEnergyTimeline.balance(of: moment, at: $0) }
        #expect(figures.first == 65 && figures.last == 92)
        #expect(zip(figures, figures.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(MorningEnergyTimeline.share(at: MorningEnergyTimeline.settles) == 1)
        #expect(MorningEnergyTimeline.share(at: .infinity) == 1)
        #expect(MorningEnergyTimeline.settles < MorningEnergyTimeline.stays)
        #expect(MorningEnergyTimeline.place(ofMote: 0, at: 0) == 0)
        #expect((0..<MorningEnergyTimeline.motes).allSatisfy {
            MorningEnergyTimeline.place(ofMote: $0, at: MorningEnergyTimeline.settles) == nil
                && MorningEnergyTimeline.place(ofMote: $0, at: .infinity) == nil
        })
    }

    @Test("Every line is registered and passes the app's speech rule")
    func registered() {
        MorningEnergyCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "morningEnergy" }.map(\.text)
        #expect(lines.count == 6)
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "morningEnergy").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }
}
