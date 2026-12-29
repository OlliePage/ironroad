import Foundation
import Testing
@testable import IronroadCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)

/// The same noise every time.
private struct Noise {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (Double(state >> 11) + 0.5) / Double(1 << 53)
    }

    /// Metres, with this standard deviation.
    mutating func metres(_ deviation: Double) -> Double { deviation * sqrt(-2 * log(next())) * cos(2 * .pi * next()) }
}

@Suite("Distance from GPS")
struct RunDistanceFilterTests {
    /// One fix a second along `path`, five metres out each way.
    private static func run(_ seconds: ClosedRange<Int>, seed: UInt64 = 1, speed: Double?, filter: inout RunDistanceFilter,
                            path: (Double) -> (Double, Double)) -> [DistanceReading] {
        var noise = Noise(seed: seed)
        return seconds.map { second in
            let (east, north) = path(Double(second))
            return filter.take(.init(at: start + Double(second), east: east + noise.metres(5), north: north + noise.metres(5), accuracy: 5, speed: speed))
        }
    }

    private static func fix(_ second: Double, _ east: Double, accuracy: Double = 5, speed: Double? = 3) -> RouteFix {
        .init(at: start + second, east: east, north: 0, accuracy: accuracy, speed: speed)
    }

    @Test("Three minutes at a crossing", arguments: [1, 2, 3, 4, 5, 6, 7, 8])
    func standsStill(seed: UInt64) throws {
        var filter = RunDistanceFilter()
        #expect(try #require(Self.run(0...180, seed: seed, speed: 0.1, filter: &filter) { _ in (0, 0) }.last).metres == 0)
        filter = RunDistanceFilter()
        #expect(try #require(Self.run(0...180, seed: seed, speed: nil, filter: &filter) { _ in (0, 0) }.last).metres < 25)
    }

    @Test("A first fix sixty metres out is never distance")
    func theFirstFixIsNeverDistance() {
        var filter = RunDistanceFilter()
        let readings = [filter.take(Self.fix(0, 60)), filter.take(Self.fix(1, 0)), filter.take(Self.fix(2, 3))]
        #expect(readings.map(\.metres) == [0, 0, 0])
        #expect(readings.map(\.signal) == [.looking, .looking, .good])
        #expect(filter.take(Self.fix(3, 6)).metres < 10)
    }

    @Test("A ride down a hill counts in full, where a runner's would be a jump", arguments: [1, 2, 3] as [UInt64])
    func aFastDescentCounts(seed: UInt64) throws {
        func metres(_ activity: ActivityType) throws -> Double {
            var filter = RunDistanceFilter(activity: activity)
            return try #require(Self.run(0...40, seed: seed, speed: 25, filter: &filter) { (25 * $0, 0) }.last).metres
        }
        // The middle of five fixes is two seconds behind the newest.
        #expect(try abs(metres(.cycling) - 950) < 40)
        #expect(try metres(.running) < 700)
    }

    @Test("Twelve laps of a track are 4,800 metres", arguments: [3.0, nil], [1, 2, 3] as [UInt64])
    func laps(speed: Double?, seed: UInt64) throws {
        var filter = RunDistanceFilter()
        let radius = 400 / (2 * Double.pi)
        let end = try #require(Self.run(0...1_600, seed: seed, speed: speed, filter: &filter) { second in
            let angle = 3 * second / radius
            return (radius * cos(angle), radius * sin(angle))
        }.last)
        #expect(abs(end.metres - 4_800) < 96, "\(end.metres)")
    }

    @Test("A tunnel is a straight line, and says so while it lasts")
    func tunnel() throws {
        var filter = RunDistanceFilter()
        _ = Self.run(0...250, speed: 3, filter: &filter) { (3 * $0, 0) }
        #expect(filter.reading(at: start + 260).signal == .good && filter.reading(at: start + 270).signal == .lost)
        let before = filter.metres
        let after = Self.run(350...600, seed: 2, speed: 3, filter: &filter) { (3 * $0, 0) }
        #expect(before < 760 && after[0].signal == .good)
        #expect(abs(try #require(after.last).metres - 1_800) < 54)
    }

    @Test("One fix two hundred metres away adds nothing")
    func spike() throws {
        var plain = RunDistanceFilter(), spiked = RunDistanceFilter()
        for second in 0...200 {
            _ = plain.take(Self.fix(Double(second), Double(second) * 3))
            _ = spiked.take(.init(at: start + Double(second), east: Double(second) * 3, north: second == 100 ? 200 : 0, accuracy: 5, speed: 3))
        }
        #expect(abs(plain.metres - spiked.metres) < 10 && plain.metres > 580)
    }

    @Test("Carried half a kilometre in a pause")
    func pause() {
        var filter = RunDistanceFilter()
        for second in 0...100 { _ = filter.take(Self.fix(Double(second), Double(second) * 3)) }
        filter.pause()
        let before = filter.metres
        #expect(filter.take(Self.fix(110, 600)).metres == before)
        filter.resume(at: start + 200)
        #expect(filter.take(Self.fix(200, 800)).metres == before && filter.take(Self.fix(201, 803)).metres <= before + 3)
        #expect(filter.reading(at: start + 202).signal == .good)
    }

    @Test("Old and poor fixes are not used, and the total never falls")
    func poor() {
        var filter = RunDistanceFilter()
        for second in 0...50 { _ = filter.take(Self.fix(Double(second), Double(second) * 3)) }
        let before = filter.metres
        #expect(filter.take(Self.fix(51, 100, accuracy: 60)).metres == before)
        #expect(filter.take(Self.fix(52, 156), heardAt: start + 70).metres == before)
        #expect(filter.take(Self.fix(53, 145)).metres >= before && !filter.take(Self.fix(54, 140)).metres.isLess(than: before))
    }

    @Test("Taken up again, the way while the app was closed is a straight line")
    func takenUpAgain() {
        var filter = RunDistanceFilter(metres: 900, from: Self.fix(300, 900))
        #expect(filter.take(Self.fix(360, 1_080)).metres == 1_080)
    }

    /// The route is written at every fix and the run every ten seconds, so the last fix is mostly the further on.
    @Test("Taken up again from an older save, the metres since that save still count")
    func savedBeforeTheLastFix() {
        var last = Self.fix(300, 900)
        last.metres = 900
        var filter = RunDistanceFilter(metres: 873, from: last)
        #expect(filter.reading(at: start + 301).metres == 900)
        #expect(filter.take(Self.fix(360, 1_080)).metres == 1_080)
    }

    /// The last fixes could not be written.
    @Test("Taken up again from a save newer than the last fix, no stretch counts twice and nothing is taken away")
    func savedAfterTheLastFix() {
        var last = Self.fix(300, 900)
        last.metres = 900
        var filter = RunDistanceFilter(metres: 960, from: last)
        #expect(filter.metres == 960)
        #expect(filter.take(Self.fix(310, 930)).metres == 960)
        #expect(filter.take(Self.fix(330, 990)).metres == 990)
        #expect(filter.take(Self.fix(360, 1_080)).metres == 1_080)
    }

    @Test("A route from before its fixes had their metres opens, and counts on from the save")
    func routeWithoutMetres() throws {
        let line = #"{"at":822692800,"east":900,"north":0,"accuracy":5,"speed":3}"#
        let last = try JSONDecoder().decode(RouteFix.self, from: Data(line.utf8))
        #expect(last.metres == nil)
        var filter = RunDistanceFilter(metres: 873, from: last)
        #expect(filter.metres == 873)
        let next = RouteFix(at: last.at + 60, east: 1_080, north: 0, accuracy: 5, speed: 3)
        #expect(filter.take(next).metres == 1_053)
    }
}

@Suite("XP while running")
struct RunPreviewTests {
    private static func player(version: Int = ScoringVersion.v9.id, weekend: Double? = nil, energy: Double = 1,
                               totals: [XPForecastScoringContextPayload.Totals] = [], gear: [SkillGearBoost]? = nil) -> TrainPlayerFigures {
        .init(schemaVersion: 1, scoringVersion: version, instant: start, bodyMassKilograms: 80, energyMultiplier: energy,
              trainingMultiplier: weekend, comebackMultiplier: nil, drinkMultiplier: 1.2, totalsBefore: totals, skillGear: gear)
    }

    private static func body(planned: Double? = nil, metres: Double?, seconds: Double, figures: TrainPlayerFigures? = player()) -> RunBody {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: planned, startedAt: start, distanceSource: .gps,
                           figures: figures)
        if let metres { body.reach(metres, at: start + seconds) }
        return body
    }

    private static func figures(_ body: RunBody, _ seconds: Double) throws -> RunPreviewFigures {
        guard case .figures(let figures) = RunPreview.read(body, at: start + seconds) else { throw Missing() }
        return figures
    }
    private struct Missing: Error {}

    /// What the server gives a run from Health with no bonus.
    private static func paid(_ metres: Double, _ seconds: Double) throws -> [Skill: Double] {
        let base = try ActivityScoring.score(.init(activity: .running, source: .health, activeSeconds: seconds, distanceMetres: metres), version: .v9)
        let graded = try WorkoutScoring.grade(baseXPBySkill: base.skillShares, version: .v9, totalsBefore: [:])
        return graded.progressionBeforeEnergy
    }

    @Test("Standing still lowers what is paid, and the figure on screen with it, as far as the finish would")
    func falls() throws {
        var body = Self.body(metres: 3_000, seconds: 1_080)
        let shown = try Self.figures(body, 1_080), server = try Self.paid(3_000, 1_080)
        #expect(abs(shown.total - server.values.reduce(0, +)) < 0.001 && shown.bySkill == server)
        body.keep(shown)
        // Metres come in steps, and a few seconds without one are no loss yet.
        body.reach(3_000, at: start + 1_085)
        #expect(try Self.figures(body, 1_085).total == shown.total)
        // Nor does it move when the same run is read again: its five skills are added in one order.
        let again = try Set((0..<100).map { _ in try Self.figures(body, 1_085).total })
        #expect(again == [shown.total])
        body.reach(3_000, at: start + 1_140)
        let truth = try Self.paid(3_000, 1_140).values.reduce(0, +)
        let standing = try Self.figures(body, 1_140)
        #expect(abs(standing.total - truth) < 0.001 && standing.total < shown.total)
        body.clock.pause(at: start + 1_140)
        body.finishPressedAt = start + 1_140
        #expect(try abs(Self.figures(body, 5_000).total - truth) < 0.001)
    }

    /// Five kilometres in three and a half minutes: a satellite's mistake.
    @Test("Where no pace can be told, what was last shown stands")
    func nothingToTell() throws {
        var body = Self.body(metres: 600, seconds: 200)
        let shown = try Self.figures(body, 200)
        body.keep(shown)
        body.reach(5_000, at: start + 210)
        let held = try Self.figures(body, 210)
        #expect(held.total == shown.total && held.bySkill == shown.bySkill && held.nextLevel == nil)
    }

    @Test("Five kilometres at six minutes each trains Endurance from the start")
    func planned() throws {
        let run = try Self.figures(Self.body(planned: 5_000, metres: 278, seconds: 100), 100)
        #expect(run.lead == .endurance && (run.bySkill[.endurance] ?? 0) > (run.bySkill[.conditioning] ?? 0))
        #expect(try Self.figures(Self.body(planned: 1_000, metres: 278, seconds: 100), 100).lead == .conditioning)
    }

    @Test("With no plan it turns after ten minutes, and the total stays where it was")
    func turns() throws {
        var body = Self.body(metres: 1_797, seconds: 599)
        let before = try Self.figures(body, 599)
        body.keep(before)
        body.reach(1_803, at: start + 601)
        let after = try Self.figures(body, 601)
        #expect(before.lead == .conditioning && after.lead == .endurance)
        #expect((after.bySkill[.conditioning] ?? 0) < (after.bySkill[.endurance] ?? 0))
        #expect(abs(after.total - before.total) < before.total * 0.01)
        #expect(abs(after.bySkill.values.reduce(0, +) - after.total) < 0.001)
    }

    @Test("A weekend counts, and Energy and a drink do not")
    func multipliers() throws {
        let plain = try Self.figures(Self.body(metres: 3_000, seconds: 1_080), 1_080).total
        let weekend = try Self.figures(Self.body(metres: 3_000, seconds: 1_080, figures: Self.player(weekend: 1.5, energy: 0.5)), 1_080).total
        #expect(abs(weekend - plain * 1.5) < 0.001)
    }

    @Test("Endurance gear raises a run's Endurance as it goes, and a swimmer's goggles raise nothing")
    func gear() throws {
        func run(_ gear: [SkillGearBoost]?) throws -> [Skill: Double] {
            try Self.figures(Self.body(planned: 5_000, metres: 3_000, seconds: 1_080, figures: Self.player(gear: gear)), 1_080).bySkill
        }
        let plain = try run(nil), geared = try run([.init(skill: .endurance, activity: nil, multiplier: 1.2)])
        #expect(abs((geared[.endurance] ?? 0) - (plain[.endurance] ?? 0) * 1.2) < 0.001 && (plain[.endurance] ?? 0) > 0)
        #expect(geared.filter { $0.key != .endurance } == plain.filter { $0.key != .endurance })
        #expect(try run([.init(skill: .endurance, activity: .swimming, multiplier: 1.1)]) == plain)
    }

    @Test("What cannot be known is said, and is not a figure")
    func noFigure() {
        #expect(RunPreview.read(Self.body(metres: nil, seconds: 0), at: start + 60) == .noDistance)
        #expect(RunPreview.read(Self.body(metres: 300, seconds: 100, figures: nil), at: start + 100) == .waiting)
        #expect(RunPreview.read(Self.body(metres: 300, seconds: 100, figures: Self.player(version: 999)), at: start + 100) == .waiting)
        var typed = Self.body(metres: nil, seconds: 0)
        typed.clock.pause(at: start + 100)
        typed.finishPressedAt = start + 100
        typed.typedMetres = 3_000
        #expect(RunPreview.read(typed, at: start + 100) == .checkDistance)
    }

    @Test("A treadmill's run is paid by how far the belt says it went")
    func paidByTheBelt() throws {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: true, plannedMetres: 5_000, startedAt: start, distanceSource: .machine,
                           figures: Self.player())
        body.reach(5_000, at: start + 1_500)
        let score = try Self.base(body, 1_500)
        #expect(score.method == .performanceDistance && abs(score.baseXP - 7_560) < 0.005)
        #expect(try Self.figures(body, 1_500).bySkill == Self.paid(5_000, 1_500))
    }

    private static func ride(isIndoor: Bool, metres: Double?, seconds: Double, watts: Double? = nil, totals: [XPForecastScoringContextPayload.Totals] = [])
        -> RunBody {
        var body = RunBody(runID: UUID(), activity: .cycling, isIndoor: isIndoor, plannedMetres: nil, startedAt: start,
                           distanceSource: isIndoor ? .typed : .gps, figures: player(totals: totals))
        if let metres { body.reach(metres, at: start + seconds) }
        body.typedWatts = watts
        return body
    }
    private static func base(_ body: RunBody, _ seconds: Double) throws -> ActivityScore {
        try ActivityScoring.score(body.evidence(metres: body.distance, activeSeconds: seconds), version: .v9)
    }

    @Test("A ride indoors is paid by its watts, however far the bike says it went", arguments: [10_000.0, 20_000, nil])
    func paidByWatts(metres: Double?) throws {
        let body = Self.ride(isIndoor: true, metres: metres, seconds: 1_800, watts: 150), score = try Self.base(body, 1_800)
        #expect(score.method == .performancePower && abs(score.baseXP - 4_200) < 0.005)
        #expect(abs((score.skillShares[.endurance] ?? 0) - 4_200) < 0.005 && abs((score.skillShares[.quads] ?? 0) - 1_386) < 0.005
            && abs((score.skillShares[.glutes] ?? 0) - 1_386) < 0.005 && score.skillShares[.calves] == nil)
        let shown = try Self.figures(body, 1_800), graded = try WorkoutScoring.grade(baseXPBySkill: score.skillShares, version: .v9, totalsBefore: [:])
        #expect(shown.bySkill == graded.progressionBeforeEnergy)
    }

    @Test("With no watts it is paid by its time, at half, and outdoors by its distance")
    func noWattsPaysByTime() throws {
        let still = Self.ride(isIndoor: true, metres: 20_000, seconds: 1_800), indoors = try Self.base(still, 1_800)
        #expect(indoors.method == .durationEstimate && abs(indoors.baseXP - 2_100) < 0.005)
        #expect(try Self.figures(still, 1_800).nextLevel == nil)
        let outdoors = try Self.base(Self.ride(isIndoor: false, metres: 20_000, seconds: 2_400, watts: 150), 2_400)
        #expect(outdoors.method == .performanceDistance && abs(outdoors.baseXP - 12_096) < 0.005)
        // Before anything has said its watts or its way there is no figure to show.
        #expect(RunPreview.read(Self.ride(isIndoor: true, metres: nil, seconds: 0), at: start + 60) == .noDistance)
    }

    @Test("A ride's next level is as far off as its watts bring it")
    func nextLevelOfARide() throws {
        func ride(had: Double, metres: Double = 13_500, seconds: Double = 1_800) throws -> RunPreviewFigures {
            let totals = [XPForecastScoringContextPayload.Totals(skill: "endurance", earned: had, granted: 0, decayed: 0, muscleMemory: 0)]
                + ["quads", "glutes"].map { .init(skill: $0, earned: 5_000_000, granted: 0, decayed: 0, muscleMemory: 0) }
            return try Self.figures(Self.ride(isIndoor: true, metres: metres, seconds: seconds, watts: 150, totals: totals), seconds)
        }
        let need = Double(LevelCurve.xp(forLevel: 62)), paid = try #require(try ride(had: need - 9_000).bySkill[.endurance])
        // A tenth of what it has paid is still to go, and so is a tenth of the way.
        let next = try #require(try ride(had: need - paid * 1.1).nextLevel)
        #expect(next.skill == .endurance && next.level == 62 && abs(next.metresAway - 1_350) < 1)
        #expect(try ride(had: need - paid * 1.1, metres: 400, seconds: 50).nextLevel == nil)
    }

    @Test("With no distance it is worth nothing yet, finished or not, and less than ten metres is none")
    func worthNothingYet() {
        for (activity, isIndoor) in [(ActivityType.running, true), (.swimming, true), (.rowing, true), (.cycling, false)] {
            for measured in [nil, 0, 9.9] as [Double?] {
                var body = RunBody(runID: UUID(), activity: activity, isIndoor: isIndoor, plannedMetres: nil, startedAt: start, distanceSource: .typed,
                                   figures: Self.player())
                if let measured { body.reach(measured, at: start + 1_200) }
                (body.finishPressedAt, body.typedWatts) = (start + 1_200, 150)
                #expect(RunPreview.read(body, at: start + 1_200) == .noDistance && body.needsDistance && !body.isMeasured)
                body.typedMetres = 1_000
                #expect(!body.needsDistance && RunPreview.read(body, at: start + 1_200) != .noDistance)
            }
        }
    }

    @Test("What is typed is paid by it, but for a ride on a gym bike")
    func paidByWhatIsTyped() throws {
        func total(_ activity: ActivityType, isIndoor: Bool, typed: Double?, seconds: Double) throws -> Double {
            var body = RunBody(runID: UUID(), activity: activity, isIndoor: isIndoor, plannedMetres: nil, startedAt: start, distanceSource: .typed,
                               figures: Self.player())
            #expect(RunPreview.read(body, at: start + 60) == .noDistance)
            body.clock.pause(at: start + seconds)
            (body.finishPressedAt, body.typedMetres) = (start + seconds, typed)
            return try Self.figures(body, seconds).total
        }
        func scored(_ activity: ActivityType, _ metres: Double?, _ seconds: Double, _ method: ActivityScoreMethod) throws -> Double {
            let score = try ActivityScoring.score(.init(activity: activity, source: .health, activeSeconds: seconds, distanceMetres: metres), version: .v9)
            #expect(score.method == method)
            return try WorkoutScoring.grade(baseXPBySkill: score.skillShares, version: .v9, totalsBefore: [:]).progressionBeforeEnergy.values.reduce(0, +)
        }
        #expect(try abs(total(.swimming, isIndoor: true, typed: 1_200, seconds: 1_680) - scored(.swimming, 1_200, 1_680, .performanceDistance)) < 0.001)
        // How far a gym bike says it went is kept, and earns nothing, so it is worth as much with none.
        let bike = try total(.cycling, isIndoor: true, typed: nil, seconds: 1_200)
        // Each total is three skills added in the order of a dictionary, which can move its last digit.
        #expect(try bike > 0 && abs(bike - total(.cycling, isIndoor: true, typed: 8_000, seconds: 1_200)) < 1e-9)
        #expect(try total(.cycling, isIndoor: false, typed: 8_000, seconds: 1_200) != total(.cycling, isIndoor: true, typed: 8_000, seconds: 1_200))
    }

    @Test("The next level is as far away as it proves to be")
    func nextLevel() throws {
        let need = Double(LevelCurve.xp(forLevel: 21)), had = need - 400
        let totals = [XPForecastScoringContextPayload.Totals(skill: "endurance", earned: had, granted: 0, decayed: 0, muscleMemory: 0)]
            + ["conditioning", "calves", "quads", "hamstrings"].map { .init(skill: $0, earned: 5_000_000, granted: 0, decayed: 0, muscleMemory: 0) }
        let body = Self.body(planned: 5_000, metres: 100, seconds: 36, figures: Self.player(totals: totals))
        let next = try #require(try Self.figures(body, 36).nextLevel)
        #expect(next.skill == .endurance && next.level == 21)
        let there = Self.body(planned: 5_000, metres: 100 + next.metresAway, seconds: 36 * (100 + next.metresAway) / 100,
                              figures: Self.player(totals: totals))
        let xp = try #require(try Self.figures(there, 36 * (100 + next.metresAway) / 100).bySkill[.endurance])
        #expect(abs(had + xp - need) < 1)
    }
}
