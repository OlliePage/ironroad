import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What a workout's page says")
struct LiveWorkoutPresentationTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private struct Lift {
        let id: String, kind: LiftEntryKind, name: String?, mark: String?, best: Double?, sets: [LoggedSet], last: [LoggedSet]
        var shares: [XPForecastScoringContextPayload.Share] = [.init(skill: "chest", share: 1)]
        var superset: Int?
        init(_ id: String, _ kind: LiftEntryKind = .weighted, name: String? = nil, mark: String? = nil, best: Double? = 100,
             sets: [LoggedSet], last: [LoggedSet] = []) {
            (self.id, self.kind, self.name, self.mark, self.best, self.sets, self.last) = (id, kind, name, mark, best, sets, last)
        }
    }

    private static func sets(_ count: Int, _ kilograms: Double? = 80, _ repetitions: Int? = 8, _ kind: String = "normal") -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions), count: count)
    }

    @Test("Only a lift with a plate on each side has a bar to load", arguments: [
        (Lift("A", mark: "BB", sets: []), true), (Lift("A", sets: []), true), (Lift("A", mark: "DB", sets: []), false),
        (Lift("A", mark: "SM", sets: []), false), (Lift("923874CA", mark: "BB", sets: []), false),
        (Lift("A", .weightedBodyweight, mark: "BB", sets: []), false),
    ])
    private func barLoads(lift: Lift, hasBar: Bool) throws {
        let page = try Self.page([lift]), block = page.workout.blocks[0]
        #expect((page.barLoad(block, 82.5) != nil) == hasBar)
        #expect(page.barLoad(block, nil) == nil)
    }

    private static func page(_ lifts: [Lift], bodyMass: Double? = 82, coreXP: Double? = nil, _ change: (inout LiveWorkout) throws -> Void = { _ in }) throws -> LiveWorkoutPresentation {
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "r", title: "Push A",
            exercises: lifts.map { .init(templateID: $0.id, title: "\($0.id) (Barbell)", notes: nil, supersetID: $0.superset, restSeconds: 90, targets: $0.sets) },
            figures: .init(player: TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: bodyMass,
                                                      energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil,
                                                      totalsBefore: coreXP.map { [.init(skill: "core", earned: $0, granted: 0, decayed: 0, muscleMemory: 0)] } ?? []),
                           exercises: lifts.map { lift in
                .init(templateID: lift.id, title: "\(lift.id) (Barbell)", shortName: lift.name, mark: lift.mark, entryKind: lift.kind, shares: lift.shares,
                      rollingBest: lift.best.map { .init(exerciseID: lift.id, peak: $0, referenceValue: $0, lastObservation: six.addingTimeInterval(-86_400)) },
                      lastSets: lift.last)
            }), lastXP: nil), id: UUID(), at: six)
        try change(&workout)
        let scorer = LiveWorkoutScorer(workout.figures)
        return LiveWorkoutPresentation(workout: workout, reading: try? scorer?.read(workout, at: six), road: try? scorer?.road(workout, at: six))
    }

    private static func log(_ workout: inout LiveWorkout, _ counts: Int...) throws {
        for (index, count) in counts.enumerated() { try workout.log(.repetitions(count), at: six.addingTimeInterval(Double(index + 1) * 60)) }
    }

    private static func rows(_ page: LiveWorkoutPresentation) -> [LiveWorkoutPresentation.Row] { page.rows(page.workout.blocks[0]) }

    @Test("The strip opens on the routine's repetitions, else last time's, else eight")
    func aims() throws {
        func aim(_ target: LoggedSet, last: [LoggedSet] = [], _ kind: LiftEntryKind = .weighted) throws -> Int {
            let page = try Self.page([Lift("a", kind, sets: [target], last: last)])
            return page.aim(try #require(page.workout.current))
        }
        #expect(try aim(Self.sets(1)[0], last: Self.sets(1, 80, 11)) == 8)
        #expect(try aim(Self.sets(1, 80, nil)[0], last: Self.sets(1, 80, 11)) == 11)
        #expect(try aim(Self.sets(1, 80, nil)[0]) == 8)
        // Fives of seconds, and never past the end of the strip.
        #expect(try aim(LoggedSet(kind: "normal", durationSeconds: 45), .timed) == 9)
        #expect(try aim(Self.sets(1, 80, 400)[0]) == 30 && aim(Self.sets(1, nil, 400)[0], .bodyweight) == 100)
    }

    @Test("A count changed on the Lock Screen is what the strip opens on, whatever the routine or last time says")
    func changedAims() throws {
        for target in [Self.sets(1), Self.sets(1, 80, nil)] {
            var page = try Self.page([Lift("a", sets: target, last: Self.sets(2, 80, 11))])
            let row = try #require(page.workout.current), before = page.aim(row)
            page = try Self.page([Lift("a", sets: target, last: Self.sets(2, 80, 11))]) { workout in
                if let row = workout.current { workout.setRepetitions(before + 1, row) }
            }
            #expect(page.aim(try #require(page.workout.current)) == before + 1)
        }
    }

    @Test("A weight is typed with a comma or a full stop, and a quarter of a kilogram is the finest")
    func weights() {
        #expect(LoadEntry.parse("82.5") == 82.5 && LoadEntry.parse("82,5") == 82.5 && LoadEntry.parse("82.6") == 82.5)
        #expect(LoadEntry.parse("") == nil && LoadEntry.parse("8,2.5") == nil && LoadEntry.parse("1001") == nil)
        #expect(LoadEntry.stepped(28, by: LoadEntry.step(mark: "DB")) == 30 && LoadEntry.stepped(28, by: LoadEntry.step(mark: nil)) == 30.5)
        #expect(LoadEntry.stepped(1, by: -2.5) == 0 && LoadEntry.stepped(nil, by: 2.5) == 2.5 && LoadEntry.stepped(999, by: 2.5) == 1_000)
    }

    @Test("The total counts up to the workout's own figure and never past it", arguments: [(10.6, 5.5), (0, 0.6), (3_760.7, 1_746.6), (12.4, 0)])
    func countsUp(total: Double, gain: Double) {
        let shown = stride(from: 0, through: 1.4, by: 0.01).map { SetHitMotion.total(total, gain: gain, at: $0) }
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 <= $1 }, "It fell on the way up")
        #expect(shown[0] == total && shown.last == total + gain)
        // What a set cost goes the same way down.
        let fallen = stride(from: 0, through: 1.4, by: 0.01).map { SetHitMotion.total(total, gain: -gain, at: $0) }
        #expect(zip(fallen, fallen.dropFirst()).allSatisfy { $0 >= $1 } && fallen.last == total - gain)
    }

    @Test("The words under a weight say whose it is")
    func captions() {
        #expect(LoadEntry.caption(kind: .weighted, mark: nil) == nil && LoadEntry.caption(kind: .weighted, mark: "DB") == "each hand")
        #expect(LoadEntry.caption(kind: .weightedBodyweight, mark: nil) == "added" && LoadEntry.caption(kind: .assisted, mark: "MC") == "of help")
    }

    @Test("A time is typed as on a kitchen timer")
    func times() {
        #expect(DistanceEntry.seconds("135") == 95 && DistanceEntry.seconds("95") == 95 && DistanceEntry.seconds("1:35") == 95)
        #expect(DistanceEntry.seconds("10203") == 3_723 && DistanceEntry.seconds("") == nil && DistanceEntry.seconds("0") == nil)
        #expect(DistanceEntry.shown("") == "0:00" && DistanceEntry.shown("5") == "0:05" && DistanceEntry.shown("135") == "1:35")
        #expect(DistanceEntry.shown("10203") == "1:02:03" && DistanceEntry.shown("0135") == "1:35")
        #expect(DistanceEntry.metres("400") == 400 && DistanceEntry.metres("0") == nil && DistanceEntry.metres("0,5") == 0.5)
    }

    @Test("A row has last time's set, or by how much this one beat it or fell short of it, and its XP once it is logged")
    func aRow() throws {
        let lift = Lift("a", sets: Self.sets(1, 40, 10, "warmup") + Self.sets(3), last: Self.sets(1, 40, 10, "warmup") + Self.sets(2) + Self.sets(1, 80, 7))
        let page = try Self.page([lift]) { try Self.log(&$0, 10, 8, 9) }
        let short = try Self.rows(Self.page([lift]) { try Self.log(&$0, 8, 6, 8) })
        #expect(short.map(\.last) == ["40 × 10", "\u{2212}2 reps", "80 × 8", "80 × 7"])
        #expect(short.map(\.fallsShort) == [false, true, false, false] && !short.contains(where: \.beatsLast))
        let rows = Self.rows(page)
        #expect(rows.map(\.mark) == ["W", "1", "2", "3"] && rows.map(\.last) == ["40 × 10", "80 × 8", "+1 rep", "80 × 7"])
        #expect(rows.map(\.beatsLast) == [false, false, true, false] && rows.map(\.state) == [.logged, .logged, .logged, .current])
        #expect(rows[3].xp == .blank && rows[3].load == "80" && rows[3].count == "8")
        guard case .figure = rows[1].xp else { Issue.record("no figure"); return }
    }

    @Test("A lift never done before says so and has no figure, before its sum and after it")
    func firstTime() throws {
        for logged in [[10], [10, 10, 10]] {
            let page = try Self.page([Lift("a", best: nil, sets: Self.sets(3, 60, 10))]) { for count in logged { try Self.log(&$0, count) } }
            #expect(Self.rows(page).allSatisfy { $0.last == "First time" && $0.xp == .blank })
        }
    }

    @Test("Only XP that nobody can work out says it is waiting")
    func waiting() throws {
        #expect(try Self.rows(Self.page([Lift("a", sets: Self.sets(1))], bodyMass: nil) { try Self.log(&$0, 8) })[0].xp == .waiting)
        #expect(try Self.rows(Self.page([Lift("a", best: nil, sets: Self.sets(1))], bodyMass: nil) { try Self.log(&$0, 8) })[0].xp == .waiting)
        var custom = Lift("a", best: nil, sets: Self.sets(1))
        custom.shares = []
        #expect(try Self.rows(Self.page([custom]) { try Self.log(&$0, 8) })[0].xp == .waiting)
        #expect(try Self.rows(Self.page([Lift("a", sets: Self.sets(1))], bodyMass: nil))[0].xp == .blank)
    }

    @Test("Each sort of exercise has its own columns")
    func columns() throws {
        func page(_ kind: LiftEntryKind, _ set: LoggedSet) throws -> (LiveWorkoutPresentation.Heads, LiveWorkoutPresentation.Row) {
            let page = try Self.page([Lift("a", kind, sets: [set], last: [set])])
            return (page.heads(page.workout.blocks[0]), Self.rows(page)[0])
        }
        let (heads, body) = try page(.bodyweight, LoggedSet(kind: "normal", repetitions: 15))
        #expect(heads == .init(load: nil, count: "reps") && body.last == "15" && body.load == nil && body.count == "15")
        let (seconds, hold) = try page(.timed, LoggedSet(kind: "normal", durationSeconds: 45))
        #expect(seconds == .init(load: nil, count: "seconds") && hold.last == "45" && hold.count == "45")
        let (metres, sprint) = try page(.distance, LoggedSet(kind: "normal", durationSeconds: 91, distanceMetres: 400))
        #expect(metres == .init(load: "m", count: "time") && sprint.last == "400 m 1:31" && sprint.load == "400" && sprint.count == nil)
        #expect(try page(.weightedBodyweight, Self.sets(1, 10)[0]).1.last == "+10 × 8" && page(.assisted, Self.sets(1, 20)[0]).1.load == "−20")
        // Nothing added is a plain body-weight set.
        #expect(try page(.weightedBodyweight, Self.sets(1, 0)[0]).1.last == "8" && page(.weightedBodyweight, Self.sets(1, 0)[0]).1.load == "0")
    }

    @Test("A run shows the rounds done and the next, and says which of how many it is")
    func rounds() throws {
        let round = LoggedSet(kind: "normal", distanceMetres: 400)
        let page = try Self.page([Lift("a", .distance, sets: Array(repeating: round, count: 6))]) {
            try $0.log(.distance(metres: 400, seconds: 90), at: Self.six)
        }
        #expect(Self.rows(page).map(\.state) == [.logged, .current])
        #expect(page.facts(page.workout.blocks[0]) == "2 of 6")
    }

    @Test("Two versions of one movement keep their marks, and an exercise with no short name its whole title")
    func names() throws {
        let twins = try Self.page([Lift("a", name: "Bench Press", mark: "BB", sets: Self.sets(1)), Lift("b", name: "Bench Press", mark: "DB", sets: Self.sets(1)),
                               Lift("c", name: "Row", mark: "CB", sets: Self.sets(1)), Lift("d", sets: Self.sets(1))])
        let names = twins.workout.blocks.map { twins.name($0) }
        #expect(names == ["Bench Press BB", "Bench Press DB", "Row", "d (Barbell)"])
    }

    @Test("The others say how many sets they have left and what of, and an exercise half done comes back first")
    func others() throws {
        let page = try Self.page([Lift("a", sets: Self.sets(1, 40, 10, "warmup") + Self.sets(2)), Lift("b", sets: Self.sets(3, 28, 10)), Lift("c", sets: Self.sets(3, 45)), Lift("d", sets: Self.sets(1) + Self.sets(1, 85))]) {
            try Self.log(&$0, 10, 8, 8)
            $0.bringForward($0.blocks[1].id)
            try Self.log(&$0, 10)
            $0.bringForward($0.blocks[2].id)
        }
        let blocks = page.workout.blocks
        #expect(page.stillToCome.map(\.templateID) == ["b", "d"])
        let facts = blocks.map { page.facts($0) }
        #expect(facts == ["2 sets, 80 kg", "Set 2 of 3, 28 kg", "Set 1 of 3", "2 sets"])
        // Paid, still to come, and nothing yet for the one in hand but what is to come.
        #expect(page.paidOrToCome(blocks[1]) == page.toCome(blocks[1]) && page.paidOrToCome(blocks[2]) == page.toCome(blocks[2]))
        #expect(page.toCome(blocks[0]) == nil && page.paidOrToCome(blocks[0]) != nil)
    }

    @Test("The one offered next is not listed again")
    func offeredNext() throws {
        let page = try Self.page([Lift("a", sets: Self.sets(1)), Lift("b", sets: Self.sets(1)), Lift("c", sets: Self.sets(1))]) { try Self.log(&$0, 8) }
        #expect(page.workout.next == page.workout.blocks[1].id && page.stillToCome.map(\.templateID) == ["c"])
    }

    @Test("The partner in a superset stays in the list with all its sets done, or a mistake in its last could not be reached")
    func supersetPartner() throws {
        var pair = [Lift("a", sets: Self.sets(1)), Lift("b", sets: Self.sets(1))]
        pair[0].superset = 0
        pair[1].superset = 0
        let page = try Self.page([Lift("z", sets: Self.sets(1))] + pair + [Lift("c", sets: Self.sets(1))]) {
            try Self.log(&$0, 8)
            $0.bringForward($0.blocks[1].id)
            try Self.log(&$0, 8)
        }
        #expect(page.workout.inHand == page.workout.blocks[2].id)
        // The exercise before them is done and gone from it.
        #expect(page.stillToCome.map(\.templateID) == ["a", "c"])
        // On iPhone both are with the finished ones, by the one rule.
        #expect(page.toDo.map(\.templateID) == ["c"] && page.finished.map(\.templateID) == ["z", "a"])
    }

    @Test("A finished exercise says what it was paid, one of the player's own too, and opened again its set is the one in the panel")
    func finishedAgain() throws {
        let lifts: [Lift] = [
            Lift("a", sets: Self.sets(2), last: Self.sets(2, 80, 7)), Lift("own-0d0a3b52", best: nil, sets: Self.sets(2, 40, 10)),
            Lift("hold", .timed, sets: [LoggedSet(kind: "normal", durationSeconds: 45)]), Lift("c", sets: Self.sets(1)),
        ]
        func done(_ workout: inout LiveWorkout) throws {
            try Self.log(&workout, 8, 9, 10, 10)
            try workout.log(.hold(seconds: 60), at: Self.six.addingTimeInterval(300))
            workout.bringForward(workout.blocks[3].id)
        }
        let before = try Self.page(lifts, done), blocks = before.workout.blocks
        #expect(before.finished.map(\.id) == blocks.prefix(3).map(\.id) && before.toDo.isEmpty)
        for block in blocks.prefix(2) { #expect(before.paidOrToCome(block) != nil, "\(block.templateID)") }

        func opened(_ block: Int) throws -> LiveWorkoutPresentation {
            try Self.page(lifts) { workout in
                try done(&workout)
                workout.bringForward(workout.blocks[block].id)
                workout.correct(.init(block: workout.blocks[block].id, row: workout.blocks[block].rows[0].id))
            }
        }
        var page = try opened(0)
        let row = try #require(Self.rows(page).first)
        #expect(Self.rows(page).map(\.state) == [.current, .logged] && row.last == "80 × 7" && page.aim(row.id) == 8)
        // What the Lock Screen and the Watch name as next is still next, and the list has it back.
        #expect(page.nextUp?.name == before.nextUp?.name && page.nextUp?.place == before.nextUp?.place)
        #expect(page.toDo.map(\.templateID) == ["c"] && page.finished.map(\.templateID) == ["own-0d0a3b52", "hold"])
        // A hold opens on what was held, not on what was planned.
        page = try opened(2)
        #expect(page.aim(try #require(page.rows(page.workout.blocks[2]).first).id) == 12)
    }

    // MARK: - A set logged, moment by moment

    @Test("The plate rises straight to the total, is just under it at 820 ms and gone at 1,050")
    func plate() throws {
        #expect(SetHitMotion.plate(0, rise: 360)?.opacity == 0)
        let whole = try #require(SetHitMotion.plate(0.105, rise: 360))
        #expect(whole.opacity > 0.99 && abs(whole.rise - 6) < 0.5)
        let middle = try #require(SetHitMotion.plate(0.5, rise: 360))
        #expect(middle.opacity == 1 && middle.rise > 120 && middle.rise < 260)
        let under = try #require(SetHitMotion.plate(0.819, rise: 360))
        #expect(under.opacity > 0.99 && abs(under.rise - 326) < 1)
        #expect(SetHitMotion.plate(1.05, rise: 360) == nil && SetHitMotion.plate(-1, rise: 360) == nil)
        let path = stride(from: 0, to: 1.05, by: 0.01).compactMap { SetHitMotion.plate($0, rise: 360)?.rise }
        #expect(zip(path, path.dropFirst()).allSatisfy { $0 <= $1 })
    }

    @Test("The total waits for the plate, then counts up and is still by 1,270 ms")
    func total() {
        #expect(SetHitMotion.counted(0.82) == 0 && SetHitMotion.counted(0.889) == 0)
        #expect(SetHitMotion.counted(1) > 0.1 && SetHitMotion.counted(1) < 0.9 && SetHitMotion.counted(1.27) == 1)
        #expect(SetHitMotion.swell(0.82) == 1 && SetHitMotion.swell(0.95) > 1.02 && SetHitMotion.swell(1.31) == 1)
        #expect(SetHitMotion.road(0.88) == 0 && SetHitMotion.road(1.49) == 1)
    }

    @Test("The row is bright at the tap and settled at 900 ms")
    func flash() {
        #expect(SetHitMotion.flash(0) == 1 && SetHitMotion.flash(0.4) > 0.1 && SetHitMotion.flash(0.4) < 0.7 && SetHitMotion.flash(0.9) == 0)
    }

    // MARK: - Under a hold's ring

    private static func plank(_ sets: Int) -> Lift {
        var lift = Lift("plank", .timed, name: "Plank", sets: Array(repeating: LoggedSet(kind: "normal", durationSeconds: 45), count: sets))
        lift.shares = [.init(skill: "core", share: 1)]
        return lift
    }

    @Test("The level counts down as the workout earns, and is not raised before Save")
    func holdLevel() throws {
        let next = Double(LevelCurve.xp(forLevel: 41))
        func level(_ xp: Double, logging: Bool) throws -> LiveWorkoutPresentation.HoldLevel {
            let page = try Self.page([Self.plank(2)], coreXP: xp) { if logging { try $0.log(.hold(seconds: 45), at: Self.six) } }
            return try #require(page.level(page.workout.blocks[0]))
        }
        let before = try level(next - 3_000, logging: false), after = try level(next - 3_000, logging: true)
        #expect(before.xpToGo == "3,000 to go" && before.skill == .core && before.level == 40)
        #expect(after.level == 40 && after.progress > before.progress && after.xpToGo != before.xpToGo && after.xpToGo.hasSuffix(" to go"))
        let passed = try level(next - 1, logging: true)
        #expect(passed.level == 40 && passed.progress == 1 && passed.xpToGo == "41 when you save")
        #expect(try level(Double(LevelCurve.xp(forLevel: 99)), logging: true).xpToGo == "The top level")
    }

    @Test("After a hold comes its next set, then the next exercise, then Finish")
    func afterHold() throws {
        func after(_ lifts: [Lift], logged: Int) throws -> [String?] {
            let page = try Self.page(lifts) {
                for set in 0..<logged { try $0.log(.hold(seconds: 45), at: Self.six.addingTimeInterval(Double(set) * 60)) }
                $0.startHold(targetSeconds: 45, at: Self.six.addingTimeInterval(600))
            }
            let next = try #require(page.afterHold)
            #expect(page.workout.hold != nil)
            return [next.title, next.detail]
        }
        let press = Lift("press", name: "Bench Press", sets: Self.sets(3))
        #expect(try after([Self.plank(3), press], logged: 1) == ["Set 3 of 3", "0:45"])
        #expect(try after([Self.plank(3), press], logged: 2) == ["Bench Press", "3 sets, 80 kg"])
        #expect(try after([Self.plank(1)], logged: 0) == ["Finish", nil])
    }
}
