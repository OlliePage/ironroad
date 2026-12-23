import Foundation
import Testing

@testable import IronroadCore

/// How many repetitions one set can count as, carried by `ScoringVersion.v8`
/// (registered, not yet current; roadmap node `pr-hold-jump`): a warm-up at most
/// 30, and a working set in an exercise with history at most 30, or as many as
/// the best ever already predicted at that load, whichever is more.
///
/// Every figure is for an 80 kg player, before the level bonus. A hold counts a
/// repetition for every three seconds and is held at body weight, so 300 seconds
/// is 100 repetitions of 80 kg. Against a best estimate `B`, `r` counted
/// repetitions of 80 kg pay `r × 250 × (80 / B)^2.5 × √(1 + r / 30)`.

private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

private func reps(_ count: Double, at kilograms: Double = 80, _ kind: LiftingXP.SetKind = .normal) -> LiftingXP.Set {
    .init(weightKilograms: kilograms, repetitions: count, kind: kind)
}

private func hold(_ seconds: Double, _ kind: LiftingXP.SetKind = .normal) -> LiftingXP.Set { reps(seconds / 3, kind) }

/// The best left behind by one earlier session of `set`, and nothing since.
private func best(_ set: LiftingXP.Set, daysAgo days: Double = 7) -> LiftingXP.RollingBest {
    let estimate = set.weightKilograms * (1 + set.repetitions / 30)
    return .init(peak: estimate, referenceValue: estimate, lastObservation: sessionDate.addingTimeInterval(-days * 86_400))
}

private func session(_ sets: [LiftingXP.Set], after best: LiftingXP.RollingBest?,
                     _ version: ScoringVersion = .v8) throws -> LiftingXP.Result {
    try WorkoutScoring.calculate(
        exercises: [.init(id: "plank", sets: sets, attribution: [.init(skill: .core, share: 1)], rollingBest: best)],
        at: sessionDate, version: version, totalsBefore: [:], bodyMassKilograms: 80
    ).unmodified
}

private func xp(_ set: LiftingXP.Set, after best: LiftingXP.RollingBest?, _ version: ScoringVersion = .v8) throws -> Double {
    try #require(try session([set], after: best, version).xpBySkill[.core])
}

private func close(_ actual: Double, _ expected: Double, tolerance: Double = 0.05,
                   sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(abs(actual - expected) <= tolerance, "Expected \(expected), got \(actual)", sourceLocation: sourceLocation)
}

@Suite("Repetition cap (v8)")
struct RepetitionCapTests {

    @Test("A set far beyond the best pays for 30 repetitions, or for as many as the best already predicted")
    func workedTable() throws {
        let rows: [(name: String, set: LiftingXP.Set, best: LiftingXP.RollingBest?, v7: Double, v8: Double)] = [
            ("300 s after a best of 30 s", hold(300), best(hold(30)), 25_351.5, 5_166.9),
            ("an hour after a best of 30 s", hold(3_600), best(hold(30)), 935_764.0, 5_166.9),
            ("90 s after a best of 30 s", hold(90), best(hold(30)), 5_166.9, 5_166.9),
            ("300 s after a best of 120 s", hold(300), best(hold(120)), 6_257.6, 1_836.7),
            ("120 s again", hold(120), best(hold(120)), 1_836.7, 1_836.7),
            ("100 repetitions after a best of 5", reps(100), best(reps(5)), 35_398.4, 7_214.6),
            // With no history the set is its own best, as it was.
            ("a first-ever 300 s", hold(300), nil, 1_331.4, 1_331.4),
            // A warm-up is never measured against a best, so 30 is all it can count.
            ("a 300 s warm-up with no history", hold(300, .warmup), nil, 9_199.8, 1_875.0),
            ("a 300 s warm-up after a best of 120 s", hold(300, .warmup), best(hold(120)), 9_199.8, 1_875.0),
            // To failure pays its usual 1.15 on top, and a drop set is a working set.
            ("300 s to failure after a best of 30 s", hold(300, .failure), best(hold(30)), 29_154.3, 5_941.9),
            ("a 300 s drop set after a best of 30 s", hold(300, .dropSet), best(hold(30)), 25_351.5, 5_166.9)
        ]
        for row in rows {
            let v7 = try xp(row.set, after: row.best, .v7), v8 = try xp(row.set, after: row.best)
            #expect(abs(v7 - row.v7) < 0.05, "\(row.name), version 7: expected \(row.v7), got \(v7)")
            #expect(abs(v8 - row.v8) < 0.05, "\(row.name), version 8: expected \(row.v8), got \(v8)")
        }
    }

    @Test("Over every repetition count and load, more never pays less, nothing pays more than v7 did, and 30 or fewer pay the same",
          arguments: [LiftingXP.SetKind.normal, .dropSet, .failure, .warmup])
    func grid(_ kind: LiftingXP.SetKind) throws {
        let counts: [Double] = [1, 5, 10, 20, 29.5, 30, 30.5, 31, 35, 40, 41, 50, 65, 90, 100, 200, 400, 1_200]
        // The last two have faded: two months past their grace, and to the floor.
        let bests: [LiftingXP.RollingBest?] = [
            nil, best(reps(5)), best(hold(30)), best(hold(120)), best(reps(1, at: 140)), best(hold(120), daysAgo: 81),
            best(hold(30), daysAgo: 900)
        ]
        var capped = 0
        for best in bests {
            var lighter: [Double] = []
            for load in stride(from: 20.0, through: 260, by: 5) {
                var row: [Double] = []
                for (index, count) in counts.enumerated() {
                    let set = reps(count, at: load, kind)
                    let v7 = try xp(set, after: best, .v7), v8 = try xp(set, after: best)
                    #expect(v8 <= v7, "\(count) of \(load) kg")
                    if count <= 30 { #expect(v8 == v7, "\(count) of \(load) kg") }
                    if best == nil, kind != .warmup {
                        // Its own best, as before. Past 30 repetitions such a set
                        // has always paid less for more: its intensity falls
                        // faster than its count rises.
                        #expect(v8 == v7, "\(count) of \(load) kg")
                    } else {
                        if index > 0 { #expect(v8 >= row[index - 1], "\(count) of \(load) kg against fewer") }
                        if !lighter.isEmpty { #expect(v8 >= lighter[index], "\(count) of \(load) kg against lighter") }
                    }
                    if v8 < v7 { capped += 1 }
                    row.append(v8)
                }
                lighter = row
            }
        }
        #expect(capped > 1_000, "The cap must be exercised")
    }

    @Test("A best that has faded still caps at its peak")
    func fadedBest() throws {
        // 120 s, last done 81 days ago: two months past the 21 days' grace, so
        // the live best is 186.67 × 0.96² = 172.03. The peak predicts the same 40
        // repetitions it always did; the faded value would allow only 34.5.
        let faded = best(hold(120), daysAgo: 81)
        // A short hold today restarts the fading from where it stood, and
        // leaves the peak alone.
        let since = try #require(try session([hold(30)], after: faded).rollingBestsByExerciseID["plank"])
        for best in [faded, since] {
            close(try best.value(at: sessionDate), 172.032, tolerance: 1e-9)
            #expect(abs(LiftingXP.countedRepetitions(of: hold(300), rollingBest: best, constants: ScoringVersion.v8.lifting) - 40) < 1e-9)
            close(try xp(hold(300), after: best), 2_252.6) // 40 × 250 × (80 / 172.032)^2.5 × √(186.67 / 80)
            close(try xp(hold(120), after: best, .v7), 2_252.6)
        }
    }

    @Test("The rolling best records the hold that was done, so the next session is measured against it")
    func bestRecordsTheRealSet() throws {
        let real: Double = 80 * (1 + 100.0 / 30)
        for version in [ScoringVersion.v7, .v8] {
            let after = try #require(try session([hold(300)], after: best(hold(30)), version).rollingBestsByExerciseID["plank"])
            #expect(after == .init(peak: real, referenceValue: real, lastObservation: sessionDate))
            close(try xp(hold(90), after: after, version), 271.3)
        }
    }

    @Test("Only the repetitions counted change: the load decides how many the best already predicted")
    func countedRepetitions() {
        let v8 = ScoringVersion.v8.lifting
        func counted(_ set: LiftingXP.Set, _ best: LiftingXP.RollingBest?) -> Double {
            LiftingXP.countedRepetitions(of: set, rollingBest: best, constants: v8)
        }
        let heavy = best(reps(1, at: 150)) // 155 kg
        // 30 × (155 / 50 − 1) = 63, and at 77.5 kg and above it is 30 or fewer.
        #expect(abs(counted(reps(200, at: 50), heavy) - 63) < 1e-9)
        #expect(counted(reps(60, at: 50), heavy) == 60)
        for load in [77.5, 100, 155, 400] { #expect(abs(counted(reps(200, at: load), heavy) - 30) < 1e-9, "\(load) kg") }
        // No history, so nothing to measure against.
        #expect(counted(reps(200), nil) == 200)
        // A warm-up is capped with or without one, and bare of any weight.
        for best in [heavy, nil] {
            #expect(counted(reps(200, at: 50, .warmup), best) == 30)
            #expect(counted(reps(200, at: 0, .warmup), best) == 30)
            #expect(counted(reps(12, at: 50, .warmup), best) == 12)
        }
        // A set type this build does not know is never scored, so never counted.
        #expect(counted(reps(200, at: 50, .unrecognised("cluster")), heavy) == 200)
    }

    @Test("v1 to v7 pay every repetition, to the bit", arguments: [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7])
    func earlierVersionsAreFrozen(_ version: ScoringVersion) throws {
        let previous = best(hold(30))
        for set in [hold(300), hold(3_600, .dropSet), hold(300, .warmup), hold(300, .failure), reps(100, at: 40), reps(8)] {
            #expect(LiftingXP.countedRepetitions(of: set, rollingBest: previous, constants: version.lifting) == set.repetitions)
            // The formula as it was before v8 existed.
            let estimate = set.weightKilograms * (1 + set.repetitions / 30)
            let intensity = set.kind == .warmup ? 0.5
                : version.lifting.scoresAgainstPreSessionBest ? min(1, set.weightKilograms / previous.peak)
                : set.weightKilograms / max(previous.peak, estimate)
            var expected = set.repetitions * version.lifting.workingSetScale * pow(intensity, 2.5)
            if set.kind == .failure { expected *= 1.15 }
            if let exponent = version.strengthExponent { expected *= pow(estimate / 80, exponent) }
            #expect(try xp(set, after: previous, version) == expected, "v\(version.id) \(set)")
        }
    }

    /// A full Blackiron outfit multiplies the pay by 7, so without the cap one
    /// five-minute hold would be worth 44,365 again.
    @Test("Version 9 counts the same repetitions, and pays a quarter of what version 8 does")
    func versionNineKeepsTheCap() throws {
        for set in [hold(300), hold(3_600), hold(300, .warmup), hold(300, .failure), hold(90)] {
            func scored(_ version: ScoringVersion) throws -> WorkoutScoring.Result {
                try WorkoutScoring.calculate(
                    exercises: [.init(id: "plank", sets: [set], attribution: [.init(skill: .core, share: 1)], rollingBest: best(hold(30)))],
                    at: sessionDate, version: version, totalsBefore: [:], bodyMassKilograms: 80
                )
            }
            let eight = try scored(.v8), nine = try scored(.v9)
            #expect(nine.unmodified == eight.unmodified)
            close(try #require(nine.baseBeforeP.xpBySkill[.core]), 0.25 * (try #require(eight.baseBeforeP.xpBySkill[.core])), tolerance: 1e-9)
        }
    }

    // MARK: - Through the projection

    private func plank(_ sets: [LiftingXP.Set]) -> LiftingXP.Exercise {
        .init(id: "plank", sets: sets, attribution: [.init(skill: .core, share: 1)])
    }

    private func entry(_ id: String, day: Double, _ sets: [LiftingXP.Set], _ version: ScoringVersion) -> ProjectionEntry {
        .workout(WorkoutEntry(id: id, occurredAt: sessionDate.addingTimeInterval(day * 86_400), scoringVersion: version.id,
                              exercises: [plank(sets)], energyMultiplier: 1, bodyMassKilograms: 80, deleted: false))
    }

    @Test("A replay, a forecast and the phone's own what-if all count the same repetitions", arguments: [ScoringVersion.v7, .v8])
    func everyPathAgrees(_ version: ScoringVersion) throws {
        let past = [entry("first", day: 0, [hold(30)], version)]
        let sets = [hold(300, .warmup), hold(300), hold(3_600, .failure)]
        let plannedAt = sessionDate.addingTimeInterval(86_400)
        let planned = XPForecast.PlannedSession(
            id: "second", title: "Core", plannedAt: plannedAt, scoringVersion: version.id,
            exercises: [plank(sets)], bodyMassKilograms: 80, energyMultiplier: 1,
            coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, notEstimated: [])
        )
        let state = try XPForecast.fold(stream: past, versions: ScoringVersion.registry, asOf: sessionDate,
                                        kineticsWallet: .init(balance: 0, remainderUnits: 0)).state
        let replayed = try Projection.replay(stream: past + [entry("second", day: 1, sets, version)],
                                             versions: ScoringVersion.registry, evaluateDecayThrough: plannedAt)
        let award = try #require(replayed.xpEvents.first { $0.workoutID == "second" }).xp
        let paid = try #require(replayed.baseAwards.first { $0.workoutID == "second" }?.baseXPBeforeP)

        // Before the level bonus: the warm-up, the hold, and the hour to failure.
        close(paid, version == .v7 ? 9_199.8 + 25_351.5 + 1.15 * 935_764.0 : 1_875.0 + 5_166.9 + 5_941.9, tolerance: 0.2)
        let forecast = try XPForecast.forecast(state: state, sessions: [planned], horizon: plannedAt)
        close(forecast.sessions[0].xp, award, tolerance: 1e-6)
        let whatIf = XPForecastScoringContextPayload(
            session: planned, totalsBefore: try state.accumulator.totals(evaluateDecayThrough: plannedAt),
            rollingBests: state.accumulator.rollingBests)
        close(try whatIf.creditedXP().total, award, tolerance: 1e-6)
    }

    /// What each of these holds pays, a day apart, before the level bonus.
    private func paid(_ holds: [Double], _ versions: [ScoringVersion]) throws -> [Double] {
        let state = try Projection.replay(
            stream: zip(holds, versions).enumerated().map { index, session in
                entry("s\(index)", day: Double(index), [hold(session.0)], session.1)
            }, versions: ScoringVersion.registry, evaluateDecayThrough: sessionDate.addingTimeInterval(4 * 86_400))
        return holds.indices.map { index in state.baseAwards.first { $0.workoutID == "s\(index)" }?.baseXPBeforeP ?? -1 }
    }

    @Test("A history that mixes v7 and v8 pays each session by its own stamp, and both raise the same best")
    func mixedHistory() throws {
        let holds = [30.0, 300, 90, 1_200]
        let old = try paid(holds, [.v7, .v7, .v7, .v7]), new = try paid(holds, [.v8, .v8, .v8, .v8])
        close(old[1], 25_351.5)
        close(new[1], 5_166.9)
        #expect(new[3] < old[3])
        #expect(try paid(holds, [.v7, .v7, .v8, .v8]) == [old[0], old[1], new[2], new[3]])
        #expect(try paid(holds, [.v7, .v8, .v7, .v8]) == [old[0], new[1], old[2], new[3]])
    }

    @Test("Going past the cap pays nothing more that day and less afterwards, because the whole set is the new best")
    func passingTheCapCostsLaterSessions() throws {
        // The totals are the ones in the holds design, which Ollie is to see
        // before version 8 goes on.
        let rows: [(version: ScoringVersion, holds: [Double], pays: [Double], total: Double)] = [
            (.v7, [30, 90, 90, 90], [1_406.25, 5_166.9, 1_875.0, 1_875.0], 10_323),
            (.v7, [30, 300, 90, 90], [1_406.25, 25_351.5, 271.3, 271.3], 27_300),
            (.v8, [30, 90, 90, 90], [1_406.25, 5_166.9, 1_875.0, 1_875.0], 10_323),
            (.v8, [30, 300, 90, 90], [1_406.25, 5_166.9, 271.3, 271.3], 7_116)
        ]
        for row in rows {
            let pays = try paid(row.holds, Array(repeating: row.version, count: row.holds.count))
            #expect(zip(pays, row.pays).allSatisfy { abs($0 - $1) < 0.05 }, "v\(row.version.id) \(row.holds): \(pays)")
            close(pays.reduce(0, +), row.total, tolerance: 0.5)
        }
    }
}
