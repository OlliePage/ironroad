import Foundation
import IronroadCore
import Testing

/// Times and figures worked out by hand from Chest 0 to 374.1 XP (level 1 to 4)
/// and Triceps 0 to 123.5 (1 to 2): 0.3 s to open, 1.2 s a row, 2 s a banner.
@Suite("How a result pours into its skills")
struct WorkoutPourPlanTests {
    private static let chest = 374.10689745911264, triceps = 123.45527616150717, both = 497.5621736206198

    private func award(_ skill: Skill, _ xp: Double, before: Double = 0, after: Double? = nil) -> WorkoutOutcomeSkillAward {
        let after = after ?? before + xp
        return .init(skill: skill, xpAwarded: xp, totalXPBefore: before, totalXPAfter: after,
                     levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(after)))
    }

    /// With `others` the result carries every skill, as the server's do now.
    private func result(_ awards: [WorkoutOutcomeSkillAward]? = nil, others: [Skill: (Double, Double)]? = nil,
                        forged: Bool? = nil) throws -> WorkoutOutcomePayload {
        let total = awards?.reduce(0) { $0 + $1.xpAwarded } ?? Self.both
        let awards = awards ?? [award(.chest, Self.chest), award(.triceps, Self.triceps)]
        let finalized = Date(timeIntervalSince1970: 1_000)
        let progression = others.map { others in
            WorkoutOutcomeProgressionSnapshot(asOf: finalized, skills: Skill.allCases.map { skill in
                let paid = awards.first { $0.skill == skill }
                let (before, after) = paid.map { ($0.totalXPBefore, $0.totalXPAfter) } ?? others[skill] ?? (0, 0)
                return .init(skill: skill, totalXPBefore: before, totalXPAfter: after,
                             levelBefore: LevelCurve.level(forXP: Int(before)), levelAfter: LevelCurve.level(forXP: Int(after)))
            })
        }
        let gain = awards.reduce(0) { $0 + $1.levelAfter - $1.levelBefore }
        return try WorkoutOutcomePayload(
            schemaVersion: progression == nil ? 1 : 2, id: "evt_0123456789abcdef0123456789abcdef", source: .hevy,
            sourceWorkoutID: "ironroad-1", workoutID: "ironroad-1", workoutTitle: "Push A",
            occurredAt: Date(timeIntervalSince1970: 900), finalizedAt: finalized,
            energyXP: .init(status: .applied, tier: .freshLegs, multiplierNumerator: 11, multiplierDenominator: 10),
            totalXP: total,
            totalLevelBefore: progression?.skills.reduce(0) { $0 + $1.levelBefore } ?? 15,
            totalLevelAfter: progression?.skills.reduce(0) { $0 + $1.levelAfter } ?? 15 + gain,
            skillAwards: awards, reward: nil,
            presentation: .init(contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary, title: "Push A",
                                body: "XP earned.", iconToken: .skill(.chest), actionIdentifier: .viewWorkout,
                                actionTitle: "View workout", route: .workoutOutcome),
            seenAt: nil, progression: progression, kinetics: forged.map { try Kinetics.forge(xp: $0 ? 5_000 : 1, bankedUnits: 0) }
        ).validated()
    }

    private func isClose(_ value: Double?, _ wanted: Double, within: Double = 0.01) -> Bool { value.map { abs($0 - wanted) <= within } ?? false }

    @Test func theRowsPourFromTheTopDown() throws {
        let result = try result()
        #expect(WorkoutPourPlan(result, order: [.triceps, .back, .chest]).frame(at: 0.9).pouring == .triceps)
        #expect(WorkoutPourPlan(result, order: [.triceps]).frame(at: 0).rows.map(\.skill) == [.triceps, .chest])
        #expect(WorkoutPourPlan(result, order: []).frame(at: 0.9).pouring == .chest)
    }

    @Test func halfWayDownTheFirstRow() throws {
        let frame = WorkoutPourPlan(try result(), order: [.chest, .triceps]).frame(at: 0.9)
        #expect(isClose(frame.rows[0].xp, 187.05) && frame.rows[0].level == 3 && isClose(frame.rows[0].progress, 13.0 / 102, within: 1e-9))
        #expect(frame.rows[1].xp == 0 && frame.rows[1].level == 1 && !frame.rows[1].hasRisen)
        #expect(isClose(frame.total, 310.51))
    }

    @Test func oneBannerForThreeLevelsAndThePourWaitsForIt() throws {
        let plan = WorkoutPourPlan(try result(), order: [.chest, .triceps])
        #expect(plan.levelUps.map(\.finalLevel) == [4, 2])
        #expect(plan.frame(at: 1.18).banner == nil)
        let up = plan.frame(at: 2)
        #expect(up.banner?.body == "Your Chest level is now 4." && isClose(up.bannerElapsed, 0.815, within: 0.001))
        #expect(up.pouring == nil && up.rows[0].level == 4 && up.rows[0].hasRisen)
        #expect(isClose(up.rows[0].xp, 276) && up.rows[1].xp == 0)
        #expect(plan.frame(at: 3.1).rows == up.rows)
        #expect(plan.frame(at: 3.3).rows[0].xp > 277 && plan.frame(at: 3.3).banner == nil)
        #expect(isClose(plan.frame(at: 4).rows[1].xp, 51.44))
        #expect([4.4, 6.3].allSatisfy { plan.frame(at: $0).banner?.finalLevel == 2 })
        #expect(plan.frame(at: 6.4).banner == nil && !plan.frame(at: 6.4).isFinished)
        #expect(isClose(plan.duration, 6.7, within: 0.001))
    }

    /// They take none of the pour's own time, and a screen that does not ask for them has none.
    @Test func wonPetsAreNamedOneByOneAfterAllElse() throws {
        let plain = WorkoutPourPlan(try result(), order: [.chest, .triceps])
        let plan = WorkoutPourPlan(try result(), order: [.chest, .triceps], pets: [.chest, .back])
        #expect(isClose(plan.duration, plain.duration + 2 * WorkoutPourPlan.petTime, within: 1e-9) && plan.bannerTime == plain.bannerTime)
        for tenth in 0..<67 {
            let frame = plan.frame(at: Double(tenth) / 10)
            #expect(frame == plain.frame(at: Double(tenth) / 10) && frame.pet == nil)
        }
        let first = plan.frame(at: plain.duration + 1)
        #expect(first.pet == .chest && isClose(first.petElapsed, 1) && first.banner == nil && first.pouring == nil && !first.isFinished)
        #expect(first.rows == plain.frame(at: plain.duration).rows)
        #expect(plan.frame(at: plain.duration + WorkoutPourPlan.petTime + 0.1).pet == .back)
        #expect(plan.frame(at: plan.duration).pet == nil && plan.frame(at: plan.duration).isFinished)
    }

    /// A workout of one run has no rows of its own.
    @Test func aPetIsNamedWhereNothingPours() throws {
        let plan = WorkoutPourPlan(try result([]), order: [], pets: [.endurance])
        #expect(plan.frame(at: 1).pet == .endurance && plan.frame(at: 1).rows.isEmpty && plan.frame(at: 3).isFinished)
        #expect(WorkoutPourPlan(try result([]), order: []).duration == 0)
    }

    /// Whatever the moment, what is left and what has been gained are the whole.
    @Test func theFiguresAlwaysAddUp() throws {
        let plan = WorkoutPourPlan(try result(), order: [])
        for tenth in 0..<67 {
            let frame = plan.frame(at: Double(tenth) / 10)
            #expect(isClose(frame.rows.reduce(frame.total) { $0 + $1.xp }, Self.both, within: 1e-6))
        }
    }

    @Test func theLastFrameIsTheServers() throws {
        let plan = WorkoutPourPlan(try result(), order: [.chest, .triceps])
        for moment in [plan.duration, 1_000] {
            let frame = plan.frame(at: moment)
            #expect(frame.isFinished && frame.total == Self.both && frame.banner == nil && frame.pouring == nil)
            #expect(frame.rows.map(\.xp) == [Self.chest, Self.triceps] && frame.rows.map(\.level) == [4, 2])
            #expect(frame.rows.map(\.progress) == [98.0 / 112, 40.0 / 91] && frame.rows.allSatisfy { $0.hasRisen })
        }
    }

    @Test func aBarWithNothingToFillStandsStill() throws {
        let result = try result([award(.chest, 500, before: 13_100_000), award(.back, 300, before: 1_000, after: 1_000)], others: [:])
        let plan = WorkoutPourPlan(result, order: [])
        #expect(plan.levelUps.isEmpty)
        for moment in [0, 0.9, 2, plan.duration] {
            let rows = plan.frame(at: moment).rows
            #expect(rows[0].level == 99 && rows[0].progress == 1)
            #expect(rows[1].progress == LevelCurve.progressThroughLevel(fromXP: 1_000) && !rows[1].hasRisen)
        }
        #expect(isClose(plan.frame(at: 0.9).rows[0].xp, 250) && plan.frame(at: plan.duration).rows.map(\.xp) == [500, 300])
    }

    /// The level of a run inside the workout: its XP is in no row here.
    @Test func aLevelWithNoAwardStillGetsItsBanner() throws {
        let endurance = (Double(LevelCurve.xp(forLevel: 10)), Double(LevelCurve.xp(forLevel: 11)))
        let chest = award(.chest, 50_000)
        let plan = WorkoutPourPlan(try result([chest, award(.triceps, Self.triceps)], others: [.endurance: endurance]), order: [.triceps, .chest])
        #expect(plan.levelUps.map(\.subject) == [.skill(.triceps), .skill(.chest), .skill(.endurance), .fitness])
        #expect(plan.frame(at: 0).rows.map(\.skill) == [.triceps, .chest])
        #expect(plan.frame(at: plan.duration - 0.1).banner?.subject == .fitness)
    }

    @Test func aRowPaidByItselfHasItsOwnLine() throws {
        let row = try ActivityAwardSample.line(title: "Rowing", credited: [600.4, 219.8]), crumb = try ActivityAwardSample.line(title: "Walk", credited: [0.6])
        let lines = FinishExtraLine.lines(detail(activities: [row, crumb]))
        #expect(lines.map(\.title) == ["Rowing"] && isClose(lines.first?.xp, 820.2, within: 1e-6))
        let plan = WorkoutPourPlan(try result(), order: [], extraXP: 820.2)
        #expect(plan.frame(at: 0).total == Self.both && plan.frame(at: plan.duration).total == Self.both + 820.2)
        #expect(FinishExtraLine.lines(nil).isEmpty)
    }

    /// Bench with a warm-up and three sets, a press that fell short, and an exercise never begun.
    @Test func whatTheFinishKnowsOfAWorkout() throws {
        func sets(_ counts: Int...) -> [LoggedSet] { counts.map { LoggedSet(kind: "normal", weightKilograms: 80, repetitions: $0) } }
        let warmUp = LoggedSet(kind: "warmup", weightKilograms: 40, repetitions: 10)
        let lifts: [(id: String, shares: [(Skill, Double)], planned: [LoggedSet], last: [LoggedSet], done: Int)] = [
            ("bench", [(.triceps, 0.33), (.chest, 1)], [warmUp] + sets(9, 9, 7), [LoggedSet(kind: "warmup", weightKilograms: 40, repetitions: 8)] + sets(8, 9, 6), 4),
            ("press", [(.chest, 0.2), (.shoulders, 1)], sets(8), sets(9), 1), ("curl", [(.biceps, 1)], sets(9), sets(8), 0),
        ]
        let start = Date(timeIntervalSince1970: 1_798_394_400)
        let player = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: start, bodyMassKilograms: 80, energyMultiplier: 1,
                                        trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "push-a", title: "Push A",
            exercises: lifts.map { .init(templateID: $0.id, title: $0.id, notes: nil, supersetID: nil, restSeconds: 90, targets: $0.planned) },
            figures: .init(player: player, exercises: lifts.map { lift in
                TrainExerciseFigures(templateID: lift.id, title: lift.id, entryKind: .weighted, activity: nil,
                                     shares: lift.shares.map { .init(skill: $0.0.rawValue, share: $0.1) }, rollingBest: nil, lastSets: lift.last)
            }), lastXP: 900), id: UUID(), at: start)
        for (lift, block) in zip(lifts, workout.blocks) {
            for row in block.rows.prefix(lift.done) { try workout.log(.repetitions(try #require(row.set.repetitions)), at: start.addingTimeInterval(3_000)) }
        }
        let summary = WorkoutFinishSummary(workout, finishedAt: start.addingTimeInterval(3_100))
        #expect(summary.minutes == 52 && summary.sets == 4 && summary.lastXP == 900 && !summary.hasDistance)
        // The warm-up went up as well, and is not counted.
        #expect(summary.setsBeaten == 2 && summary.setsShort == 1)
        #expect(workout.setsDone == 4 && workout.setsPlanned == 5)
        #expect(summary.gainOnLastTime(total: 850.2) == -50)
        #expect(summary.skills == [.chest, .triceps, .shoulders])
        #expect(summary.workoutID == LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased()))
    }

    @Test func elevenSkillsStayShort() throws {
        let lifts = Skill.allCases.filter(\.isLifting)
        #expect(lifts.count == 11)
        let level = Double(LevelCurve.xp(forLevel: 30))
        let rising = WorkoutPourPlan(try result(lifts.map { award($0, 200, before: level - 100) }, others: [:]), order: [])
        #expect(rising.levelUps.count == 12 && isClose(rising.duration, 9.6, within: 0.001))
        let still = WorkoutPourPlan(try result(lifts.map { award($0, 10, before: level) }, others: [:]), order: [])
        #expect(still.levelUps.isEmpty && isClose(still.duration, 8, within: 0.001))
        // A workout of a run alone has nothing to pour.
        #expect(WorkoutPourPlan(try result([], others: [:]), order: []).frame(at: 0).isFinished)
    }

    @Test func itSaysWhatWasMoreAndWhatWasLess() {
        #expect(WorkoutPourPlan.gainOnLastTime(total: 12_450, last: 11_571) == 879)
        #expect(WorkoutPourPlan.gainOnLastTime(total: 12_450.4, last: 12_450) == 0)
        #expect(WorkoutPourPlan.gainOnLastTime(total: 11_000, last: 11_571) == -571)
        #expect(WorkoutPourPlan.gainOnLastTime(total: 12_450, last: nil) == nil)
    }

    @Test func setsThatFellShortAreTold() throws {
        func tiles(beaten: Int, short: Int?) throws -> [FinishTile] {
            FinishTile.tiles(try result(forged: false), detail: nil, summary: WorkoutFinishSummary(
                workoutID: "ironroad-1", title: "Push A", minutes: 52, sets: 16, lastXP: nil, setsBeaten: beaten, setsShort: short, skills: [], hasDistance: false))
        }
        #expect(try tiles(beaten: 4, short: 3) == [.setsBeaten(4, short: 3)] && tiles(beaten: 0, short: 3) == [.setsBeaten(0, short: 3)])
        // As kept by an older build, and with every set the same as last time's.
        #expect(try tiles(beaten: 0, short: nil).isEmpty && tiles(beaten: 0, short: 0).isEmpty)
    }

    @Test func aPrizeThatWasNotWonHasNoTile() throws {
        let summary = WorkoutFinishSummary(workoutID: "ironroad-1", title: "Push A", minutes: 52, sets: 16, lastXP: nil, setsBeaten: 4,
                                           skills: [], hasDistance: false)
        #expect(FinishTile.tiles(try result(forged: false), detail: detail(), summary: nil).isEmpty)
        let forged = try result(forged: true), coins = try #require(forged.kinetics?.forged)
        #expect(FinishTile.tiles(forged, detail: detail(bests: 1), summary: summary)
            == [.record(name: "Bench Press (Barbell)", kind: .oneRepMax, figure: 104, weightKilograms: 90), .kinetics(coins), .setsBeaten(4)])
        #expect(FinishTile.tiles(try result(), detail: detail(bests: 2), summary: summary) == [.bests(count: 2), .setsBeaten(4)])
        #expect(FinishTile.tiles(forged, detail: nil, summary: summary) == [.kinetics(coins), .setsBeaten(4)])
    }

    @Test func oneRecordHasItsTileAndMoreAreListedByLift() throws {
        func record(_ exercise: Int, _ kind: String, _ figure: Double, set index: Int = 0, over previous: Double = 1) -> WorkoutRecordPayload {
            .init(kind: kind, key: "lift-\(exercise)", name: "bench", skill: .chest, templateID: "T\(exercise)", exerciseIndex: exercise, setIndex: index,
                  weightKilograms: 90, repetitions: 5, figure: figure, previousFigure: previous)
        }
        var detail = detail(bests: 2)
        let result = try result()
        func tiles(_ records: [WorkoutRecordPayload]) -> [FinishTile] {
            detail.records = records
            return FinishTile.tiles(result, detail: detail, summary: nil)
        }
        // A server that knows of records is believed when it says there are none.
        #expect(tiles([]).isEmpty && FinishRecordGroup.list(detail).isEmpty)
        #expect(tiles([record(1, "mostReps", 5)]) == [.record(name: "Overhead Press", kind: .mostReps, figure: 5, weightKilograms: 90)])
        #expect(FinishRecordGroup.list(detail).isEmpty)
        // One whose set is not on the page, one that beat nothing and one from a later server are left out of the count too.
        #expect(tiles([record(1, "biggestSet", 450), record(0, "heaviestWeight", 90), record(0, "oneRepMax", 104),
                       record(0, "mostReps", 5, set: 3), record(1, "mostReps", 5, over: 5), record(0, "longestRest", 9)]) == [.records(count: 3)])
        #expect(FinishRecordGroup.list(detail) == [
            .init(id: 0, name: "Bench Press (Barbell)", records: [.init(kind: .oneRepMax, figure: 104, weightKilograms: 90),
                                                                  .init(kind: .heaviestWeight, figure: 90, weightKilograms: 90)]),
            .init(id: 1, name: "Overhead Press", records: [.init(kind: .biggestSet, figure: 450, weightKilograms: 90)])])
        #expect(FinishRecordGroup.list(nil).isEmpty)
    }

    private func detail(activities: [ActivityReceiptPayload]? = nil, bests: Int = 0) -> WorkoutDetailPayload {
        let titles = ["Bench Press (Barbell)", "Overhead Press"].prefix(bests)
        let sets = [WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 90, repetitions: 5, distanceMetres: nil,
                                      durationSeconds: nil, rpe: nil, attributions: [], isScored: true, message: nil)]
        var detail = WorkoutDetailPayload(
            id: "ironroad-1", title: "Push A", startedAt: nil, endedAt: Date(timeIntervalSince1970: 900), attributions: [],
            exercises: titles.enumerated().map { .init(index: $0.offset, title: $0.element, templateID: "T\($0.offset)", sets: sets) },
            detailsAvailable: true, detailMessage: nil, activities: activities)
        detail.newBests = titles.enumerated().map {
            .init(key: "lift-\($0.offset)", name: "bench", skill: .chest, templateID: "T\($0.offset)", exerciseIndex: $0.offset, setIndex: 0,
                  weightKilograms: 90, repetitions: 5, previousEstimatedOneRepMaxKilograms: 100, estimatedOneRepMaxKilograms: 104)
        }
        return detail
    }
}

private extension ActivityAwardSample {
    static func line(title: String, credited: [Double]) throws -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: "activity-1", activity: .rowing, title: title, method: .performanceDistance, explanation: "", evidenceLabel: "Measured",
            speedFactor: nil, credited: zip([Skill.endurance, .conditioning], credited).map { .init(skill: $0, xp: $1) }, sources: [],
            sourcesLine: "", revisions: [], question: nil, settled: true, finds: [])
    }
}
