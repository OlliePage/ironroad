import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The morning Energy moment")
struct MorningEnergyMomentTests {
    /// 07:00 UTC on 16 January 2027.
    private let woke = Date(timeIntervalSince1970: 1_800_082_800)

    private func night(_ points: Int, at end: Date? = nil, row: Int = 20_833, seconds: Int? = 27_720,
                       detail: String? = "7h 42m asleep") -> RecoveryEnergyEvent {
        .init(id: "sleep:v1:\(row)", kind: .sleep, effectiveAt: end ?? woke, requestedDelta: points, title: "Sleep recovery",
              detail: detail, sleepDurationSeconds: seconds)
    }
    private func poorNight(_ points: Int) -> RecoveryEnergyEvent { night(points, seconds: 4_800, detail: "1h 20m asleep") }
    /// One for each morning before this one, the newest last.
    private func earlier(_ points: [Int]) -> [RecoveryEnergyEvent] {
        points.reversed().enumerated().map { back, points in
            night(points, at: woke.addingTimeInterval(Double(back + 1) * -86_400), row: 20_832 - back)
        }
    }
    private func topUp(_ points: Int) -> RecoveryEnergyEvent {
        .init(id: "sleep:v1:20833:deep-bonus", kind: .sleep, effectiveAt: woke, requestedDelta: points, title: "Deep sleep bonus",
              detail: "1h 35m Deep sleep · 1.1× recovery", sleepDurationSeconds: nil)
    }
    private func standardNight(daysLater days: Int = 0) -> RecoveryEnergyEvent {
        .init(id: RecoveryEnergyEvent.assumedNightIDPrefix + "2027-01-\(16 + days)", kind: .sleep,
              effectiveAt: woke.addingTimeInterval(Double(days) * 86_400), requestedDelta: 24,
              title: "Standard night", detail: nil, sleepDurationSeconds: nil)
    }
    private func workout(costing cost: Int, hoursAfterWaking hours: Double) -> RecoveryEnergyEvent {
        RecoveryEnergyWorkoutDebit(workoutID: "w\(hours)", occurredAt: woke.addingTimeInterval(hours * 3_600), title: "Push",
                                   cost: cost, formulaVersion: 1).event
    }
    /// Energy is at 65 before the night, unless `before` says otherwise.
    private func entries(_ events: [RecoveryEnergyEvent], before cost: Int = 35) throws -> [RecoveryEnergyLedgerEntry] {
        try RecoveryEnergyLedger.replay([workout(costing: cost, hoursAfterWaking: -12)] + events).entries
    }
    private func look(_ entries: [RecoveryEnergyLedgerEntry], usual: Int? = nil, readsSleep: Bool = true, wasRead: Bool? = nil,
                      shown: MorningEnergyMemory.Shown = .init(), asOf: Date? = nil, in zone: String = "UTC",
                      minutesAfterWaking minutes: Double) -> MorningEnergyMoment? {
        let now = woke.addingTimeInterval(minutes * 60)
        return MorningEnergyMoment.latest(in: entries, usual: usual, readsSleep: readsSleep, sleepWasRead: wasRead ?? readsSleep,
                                          shown: shown, asOf: asOf ?? now, now: now, timeZone: TimeZone(identifier: zone)!)
    }
    private func words(_ moment: MorningEnergyMoment) -> [String] {
        [MorningEnergyCopy.title(moment), MorningEnergyCopy.line(moment), MorningEnergyCopy.note(moment),
         MorningEnergyCopy.balance(moment)].compactMap { $0 }
    }

    @Test("A measured night shows from an hour after waking until the morning is over")
    func settles() throws {
        let entries = try entries([night(27)])
        #expect(look(entries, minutesAfterWaking: 59) == nil)
        let moment = try #require(look(entries, minutesAfterWaking: 60))
        #expect(moment.balanceBefore == 65 && moment.balanceAfter == 92)
        #expect(words(moment) == ["Energy restored", "7h 42m asleep · +27 Energy", "Energy: 65 → 92"])
        #expect(look(entries, minutesAfterWaking: 12 * 60 - 1) != nil)
        #expect(look(entries, minutesAfterWaking: 12 * 60) == nil)
    }

    @Test("A poor night says so, with what it gave and what a standard or a usual one gives")
    func poorNights() throws {
        let first = try #require(look(try entries([poorNight(4)]), minutesAfterWaking: 90))
        #expect(words(first) == ["A poor night: 4 Energy", "1h 20m asleep", "A standard night gives 24", "Energy: 65 → 69"])

        let known = try #require(look(try entries(earlier([26, 27, 20, 26, 26]) + [workout(costing: 35, hoursAfterWaking: -11),
                                                                                    poorNight(4)]), minutesAfterWaking: 90))
        #expect(known.kind == .poor(usual: 26))
        #expect(words(known)[2] == "A usual night gives you 26")
    }

    @Test("Poor is under three quarters of a usual night, or under half a standard one", arguments: [
        ([], 17, true), ([], 18, false), ([26, 26, 26, 26, 26], 19, true), ([26, 26, 26, 26, 26], 20, false),
        ([10, 10, 10, 10, 10], 11, true), ([14, 14, 14, 14, 14], 12, false)
    ] as [([Int], Int, Bool)])
    func howPoorIsPoor(before: [Int], points: Int, isPoor: Bool) throws {
        let moment = try #require(look(try entries(earlier(before) + [night(points)]), minutesAfterWaking: 90))
        #expect((MorningEnergyCopy.title(moment) == "A poor night: \(moment.given) Energy") == isPoor)
    }

    @Test("The usual night is the middle one of the last fourteen measured, and unknown before there are five")
    func usualNight() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        func usual(_ points: [Int], and other: [RecoveryEnergyEvent] = []) throws -> Int? {
            MorningEnergyMoment.usualNight(in: try entries(earlier(points) + other + [night(4)]), timeZone: zone)
        }
        #expect(try usual([26, 26, 26, 26]) == nil)
        #expect(try usual([3, 28, 24, 20, 26]) == 24)
        #expect(try usual([Int](repeating: 5, count: 14) + [Int](repeating: 26, count: 14)) == 26)
        #expect(try usual([26, 26, 26, 26], and: [standardNight(daysLater: -9)]) == nil)
    }

    @Test("A standard night waits only while Apple Health may still send the real one, and is no recorded sleep")
    func standardNights() throws {
        let entries = try entries([standardNight()])
        let off = try #require(look(entries, readsSleep: false, minutesAfterWaking: 0))
        #expect(words(off) == ["Energy restored", "Standard night · +24 Energy", "Energy: 65 → 89"])
        #expect(look(entries, minutesAfterWaking: 30) == nil)
        let on = try #require(look(entries, minutesAfterWaking: 60))
        #expect(words(on) == ["No sleep recorded", "Standard night · +24 Energy", "Energy: 65 → 89"])
        // Apple Health did not answer, so nobody can say that it holds nothing.
        #expect(look(entries, wasRead: false, minutesAfterWaking: 60)?.kind == .restored)
    }

    @Test("A morning with no sleep recorded says that, and never calls the night poor")
    func unrecorded() throws {
        let entries = try entries([night(27), workout(costing: 20, hoursAfterWaking: 11)])
        #expect(look(entries, minutesAfterWaking: 26 * 60 - 1) == nil)
        let moment = try #require(look(entries, minutesAfterWaking: 26 * 60))
        #expect(words(moment) == ["No sleep recorded", "Last night · +0 Energy", "Energy: 72"])
        #expect(look(entries, minutesAfterWaking: 36 * 60 - 1) != nil)
        #expect(look(entries, minutesAfterWaking: 36 * 60) == nil)
        #expect(look(entries, wasRead: false, minutesAfterWaking: 27 * 60) == nil)
        #expect(look(entries, readsSleep: false, minutesAfterWaking: 27 * 60) == nil)
        // What the iPhone last sent the Watch is from the evening before.
        #expect(look(entries, asOf: woke.addingTimeInterval(14 * 3_600), minutesAfterWaking: 27 * 60) == nil)
        // Trained this morning: Home has moved on.
        let trained = try self.entries([night(27), workout(costing: 20, hoursAfterWaking: 25)])
        #expect(look(trained, minutesAfterWaking: 27 * 60) == nil)
        // The last sleep ended at 01:30, and it is still night.
        let early = try self.entries([night(27, at: woke.addingTimeInterval(-5.5 * 3_600))])
        #expect(look(early, minutesAfterWaking: 21 * 60 + 30) == nil)
        #expect(look(early, minutesAfterWaking: 25 * 60) != nil)
    }

    @Test("A night that arrives after its morning was called unrecorded is still shown; the empty morning is not said twice")
    func lateNights() throws {
        let said = MorningEnergyMemory.Shown(unrecorded: woke.addingTimeInterval(2 * 3_600))
        #expect(look(try entries([standardNight()]), shown: said, minutesAfterWaking: 180) == nil)
        #expect(look(try entries([night(27)]), shown: said, minutesAfterWaking: 180)?.kind == .restored)
        let yesterday = try entries([night(27, at: woke.addingTimeInterval(-86_400), row: 20_832)])
        #expect(look(yesterday, minutesAfterWaking: 180)?.kind == .unrecorded)
        #expect(look(yesterday, shown: said, minutesAfterWaking: 180) == nil)
        #expect(look(try entries([standardNight(), standardNight(daysLater: 1)]), shown: said, minutesAfterWaking: 25 * 60) != nil)
    }

    @Test("The Deep sleep bonus has a line of its own and fills the ring too")
    func bonus() throws {
        let moment = try #require(look(try entries([night(27), topUp(3)]), minutesAfterWaking: 90))
        #expect(moment.restored == 27 && moment.given == 30)
        #expect(words(moment) == ["Energy restored", "7h 42m asleep · +27 Energy", "+3 Deep sleep bonus", "Energy: 65 → 95"])
        // It counts towards the night, and a poor one has it in the title.
        #expect(look(try entries([night(16), topUp(2)]), minutesAfterWaking: 90)?.kind == .restored)
        let poor = try #require(look(try entries([night(14), topUp(1)]), minutesAfterWaking: 90))
        #expect(words(poor)[0] == "A poor night: 15 Energy" && !words(poor).contains("+1 Deep sleep bonus"))
    }

    @Test("What the limit at 100 kept back is not claimed, and a night into full Energy says that it was full")
    func fullEnergy() throws {
        let clipped = try #require(look(try entries([night(27), topUp(3)], before: 12), minutesAfterWaking: 90))
        #expect(clipped.restored == 12 && clipped.topUp == nil && clipped.balanceAfter == 100)
        let full = try #require(look(try RecoveryEnergyLedger.replay([night(27)]).entries, minutesAfterWaking: 90))
        #expect(words(full) == ["Energy already full", "7h 42m asleep · +0 Energy", "Energy: 100"])
        let poor = try #require(look(try RecoveryEnergyLedger.replay([poorNight(4)]).entries, minutesAfterWaking: 90))
        #expect(words(poor).first == "A poor night: 0 Energy" && words(poor).last == "Energy: 100")
        // With Sleep recovery off, a standard night that changed nothing is no news.
        let standard = try RecoveryEnergyLedger.replay([standardNight()]).entries
        #expect(look(standard, readsSleep: false, minutesAfterWaking: 90) == nil)
        #expect(look(standard, minutesAfterWaking: 90)?.kind == .unrecorded)
    }

    @Test("Rest since waking changes nothing; a workout since ends the morning")
    func since() throws {
        let rest = RecoveryEnergyEvent(id: "passive:v1:x:4", kind: .passiveRest, effectiveAt: woke.addingTimeInterval(3_600),
                                       requestedDelta: 1, title: "Passive recovery", detail: nil, sleepDurationSeconds: nil)
        #expect(look(try entries([night(27), rest]), minutesAfterWaking: 120)?.balanceAfter == 92)
        #expect(look(try entries([night(27), workout(costing: 20, hoursAfterWaking: 1)]), minutesAfterWaking: 120) == nil)
    }

    @Test("A nap is no poor night, and the night before it still shows")
    func naps() throws {
        let nap = night(3, at: woke.addingTimeInterval(8 * 3_600), row: 20_834, seconds: 3_600, detail: "1h asleep")
        #expect(look(try entries([nap]), minutesAfterWaking: 9 * 60 + 30) == nil)
        #expect(look(try entries([night(27), nap]), minutesAfterWaking: 9 * 60 + 30)?.balanceAfter == 92)
        #expect(look([], minutesAfterWaking: 90) == nil)
    }

    @Test("A night cut in two at 12:00 UTC is not called poor for its smaller half")
    func cutNights() throws {
        // In New York: until 06:58, and on until 08:10.
        let first = night(24, at: woke.addingTimeInterval(298 * 60))
        func rest(_ points: Int) -> RecoveryEnergyEvent { night(points, at: woke.addingTimeInterval(370 * 60), row: 20_834) }
        #expect(look(try entries([first, rest(3)]), in: "America/New_York", minutesAfterWaking: 440)?.restored == 24)
        #expect(look(try entries([first, rest(13)]), in: "America/New_York", minutesAfterWaking: 440)?.kind == .restored)
    }

    @Test("A night is shown once, even if it is lengthened or replaced after; the next one is new")
    func once() throws {
        let shown = MorningEnergyMemory.Shown(night: woke.addingTimeInterval(65 * 60))
        #expect(look(try entries([night(27)]), shown: shown, minutesAfterWaking: 90) == nil)
        let lieIn = try entries([night(28, at: woke.addingTimeInterval(3 * 3_600))])
        #expect(look(lieIn, shown: shown, minutesAfterWaking: 5 * 60) == nil)
        #expect(look(try entries([night(27)]), shown: .init(night: woke.addingTimeInterval(65 * 60 - 86_400)), minutesAfterWaking: 90) != nil)
        // Shown as late as it can be, and the player up early the next day.
        #expect(look(try entries([night(27)]), shown: .init(night: woke.addingTimeInterval(-11 * 3_600)), minutesAfterWaking: 90) != nil)
    }

    @Test("What the iPhone sends the Watch still makes a moment, without how long or how deep")
    func onTheWatch() throws {
        let sent = RecoveryEnergyDeviceSnapshot(storeInstanceID: "phone", revision: 1, balance: 95, band: .energized,
            entries: try entries([night(27), topUp(3)]), sleepState: .active, refreshedAt: woke)
        let moment = try #require(look(sent.entries, minutesAfterWaking: 90))
        #expect(moment.slept == nil)
        #expect(words(moment) == ["Energy restored", "+27 Energy", "+3 Sleep bonus", "Energy: 65 → 95"])
        // It holds too few nights to know a usual one, so the iPhone says it.
        let poor = RecoveryEnergyDeviceSnapshot(storeInstanceID: "phone", revision: 2, balance: 69, band: .ready,
            entries: try entries([poorNight(4)]), sleepState: .active, refreshedAt: woke, usualNight: 26)
        let morning = try #require(look(poor.entries, usual: poor.usualNight, minutesAfterWaking: 90))
        #expect(words(morning) == ["A poor night: 4 Energy", "A usual night gives you 26", "Energy: 65 → 69"])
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
        #expect(MorningEnergyMemory.shown(account: "a", in: defaults) == .init())
        MorningEnergyMemory.record(.poor(usual: 26), at: woke, account: "a", in: defaults)
        MorningEnergyMemory.record(.unrecorded, at: woke.addingTimeInterval(60), account: "b", in: defaults)
        #expect(MorningEnergyMemory.shown(account: "a", in: defaults) == .init(night: woke))
        #expect(MorningEnergyMemory.shown(account: "b", in: defaults) == .init(unrecorded: woke.addingTimeInterval(60)))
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
        #expect(MorningEnergyTimeline.place(ofMote: 0, of: 10, at: 0) == 0)
        for count in [1, 4, 10] {
            #expect((0..<count).allSatisfy {
                MorningEnergyTimeline.place(ofMote: $0, of: count, at: MorningEnergyTimeline.settles) == nil
                    && MorningEnergyTimeline.place(ofMote: $0, of: count, at: .infinity) == nil
            })
        }
    }

    @Test("The moon gives as much light as the night gave Energy, and none for nothing")
    func motes() {
        #expect(MorningEnergyTimeline.motes(of: .good) == 10)
        #expect(MorningEnergyTimeline.motes(of: .poor) == 4)
        #expect(MorningEnergyTimeline.motes(of: .unrecorded) == 0)
        #expect(MorningEnergyTimeline.balance(of: .unrecorded, at: 1) == 61)
    }

    @Test("Every line is registered and passes the app's speech rule")
    func registered() {
        MorningEnergyCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "morningEnergy" }.map(\.text)
        for sample in MorningEnergyMoment.samples { #expect(words(sample).allSatisfy { lines.contains($0) }, "\(sample.id)") }
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "morningEnergy").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }
}
