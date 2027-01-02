import Foundation
import Testing

@testable import IronroadCore

struct LiveWorkoutScorerTests {
    static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private static let running = TrainExerciseFigures.Activity(type: .running, countsDistance: true)

    /// One exercise as a test plans it, and what the server says about it.
    private struct Lift {
        let id: String, kind: LiftEntryKind, best: Double?, shares: [Skill: Double], activity: TrainExerciseFigures.Activity?
        let needsWeight: Bool, superset: Int?, sets: [LoggedSet], last: [LoggedSet]

        init(_ id: String, _ kind: LiftEntryKind = .weighted, best: Double? = 100, shares: [Skill: Double] = [.chest: 1, .triceps: 0.5],
             activity: TrainExerciseFigures.Activity? = nil, needsWeight: Bool = false, superset: Int? = nil,
             sets: [LoggedSet], last: [LoggedSet] = []) {
            self.id = id
            self.kind = kind
            self.best = best
            self.shares = activity == nil ? shares : [:]
            self.activity = activity
            self.needsWeight = needsWeight
            self.superset = superset
            self.sets = sets
            self.last = last
        }
    }

    private static func set(_ kilograms: Double? = 80, _ repetitions: Int? = 8, _ kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func sprint(_ metres: Double = 400) -> LoggedSet { LoggedSet(kind: "normal", distanceMetres: metres) }

    /// A player who has lost some of what they had, so muscle memory pays too.
    private static let faded = Skill.allCases.map {
        XPForecastScoringContextPayload.Totals(skill: $0.rawValue, earned: 60_000, granted: 0, decayed: 25_000, muscleMemory: 0)
    }

    private static func workout(_ lifts: [Lift], totals: [XPForecastScoringContextPayload.Totals] = [], bodyMass: Double? = 80,
                                version: Int = 9, lastXP: Double? = nil) -> LiveWorkout {
        var seen: Set<String> = []
        let figures = lifts.filter { seen.insert($0.id).inserted }.map { lift in
            TrainExerciseFigures(
                templateID: lift.id, title: lift.id, entryKind: lift.kind, activity: lift.activity, needsWeight: lift.needsWeight,
                shares: lift.shares.map { .init(skill: $0.key.rawValue, share: $0.value) },
                rollingBest: lift.activity == nil ? lift.best.map {
                    .init(exerciseID: lift.id, peak: $0, referenceValue: $0, lastObservation: six.addingTimeInterval(-86_400))
                } : nil,
                lastSets: lift.last)
        }
        return LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "routine", title: "Push A",
            exercises: lifts.map {
                .init(templateID: $0.id, title: $0.id, notes: nil, supersetID: $0.superset, restSeconds: nil, targets: $0.sets)
            },
            figures: .init(player: TrainPlayerFigures(
                schemaVersion: 1, scoringVersion: version, instant: six, bodyMassKilograms: bodyMass, energyMultiplier: 0.75,
                trainingMultiplier: 1.5, comebackMultiplier: nil, drinkMultiplier: 1.1, totalsBefore: totals), exercises: figures),
            lastXP: lastXP), id: UUID(), at: six)
    }

    private static func scorer(_ workout: LiveWorkout) throws -> LiveWorkoutScorer { try #require(LiveWorkoutScorer(workout.figures)) }

    /// Logs the current row as it stands, or with other repetitions or seconds.
    private static func log(_ workout: inout LiveWorkout, _ count: Int? = nil, seconds: Double? = nil, minute: Int) throws {
        let set = try #require(workout.current.flatMap { workout.row($0) }?.set)
        let entry: LiveWorkout.Entry = if set.distanceMetres != nil {
            .distance(metres: set.distanceMetres, seconds: try #require(seconds))
        } else if let seconds { .hold(seconds: seconds) } else { .repetitions(try #require(count ?? set.repetitions)) }
        try workout.log(entry, at: six.addingTimeInterval(Double(minute) * 60))
    }

    private static func read(_ workout: LiveWorkout, isFinishing: Bool = false) throws -> LiveWorkoutScorer.Reading {
        try scorer(workout).read(workout, at: six.addingTimeInterval(3_600), isFinishing: isFinishing)
    }

    private static func strip(_ workout: LiveWorkout, through: Int) throws -> [SetXP] {
        try scorer(workout).strip(workout, row: #require(workout.current), through: through, at: six.addingTimeInterval(3_600))
    }

    private static func road(_ workout: LiveWorkout) throws -> LiveWorkoutScorer.Road {
        try scorer(workout).road(workout, at: six.addingTimeInterval(3_600))
    }

    /// The figures of one exercise's rows. Nil is "XP waiting".
    private static func figures(_ reading: LiveWorkoutScorer.Reading, _ block: LiveWorkout.Block) -> [Double?] {
        block.rows.map { reading.rows[$0.id]?.figure }
    }

    private static func near(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a - b) < 1e-6
    }

    private static func addsUp(_ reading: LiveWorkoutScorer.Reading) -> Bool {
        near(reading.rows.values.compactMap(\.figure).reduce(0, +) + reading.sums.values.reduce(0, +), reading.total)
            && near(reading.xpBySkill.values.reduce(0, +), reading.total)
    }

    // MARK: Sets

    private static func match() -> LiveWorkout {
        let bench = set(80, 5)
        var workout = workout([Lift("bench", sets: [set(40, 8, "warmup"), bench, bench], last: [bench, bench])])
        workout.rookLifts = Dictionary(uniqueKeysWithValues: workout.blocks[0].rows.dropFirst().map {
            ($0.id.uuidString, RookLift(kilograms: 80, reps: 5))
        })
        workout.offerRookMatch()
        return workout
    }

    @Test("Only logging the first comparable working set passes up a match")
    func invitation() throws {
        var workout = Self.match()
        #expect(workout.rookInvitation(at: workout.current) == nil)
        try Self.log(&workout, minute: 1)
        let row = try #require(workout.current)
        #expect(workout.rookInvitation(at: row)?.count == 2)
        #expect(workout.rookLift(row) == nil)
        #expect(throws: LiveWorkoutError.self) { try workout.log(.repetitions(0), at: Self.six) }
        #expect(workout.rookInvitation(at: row)?.last.reps == 5)
        var solo = workout
        solo.trainSolo()
        try Self.log(&workout, minute: 2)
        try Self.log(&solo, minute: 2)
        #expect(workout == solo)
        #expect(workout.rookScore() == nil)
    }

    @Test("The lead preview predicts the next real comparison, with no warm-up, no future points and no personal XP change")
    func liveMatch() throws {
        var workout = Self.match()
        try Self.log(&workout, minute: 1)
        workout.acceptRookMatch()
        var solo = workout
        solo.trainSolo()
        try Self.log(&workout, minute: 2)
        try Self.log(&solo, minute: 2)
        let tied = try #require(workout.rookScore())
        let rows = workout.blocks[0].rows
        #expect(tied.rookByRow == [rows[1].id: tied.rook])
        #expect(tied.count == 1 && tied.total == 2)
        #expect(tied.you == tied.rook && tied.you > 0)
        #expect(tied.leadAt == 6)
        let draft = LiveWorkoutDraft(deviceID: "phone", revision: 2, updatedAt: Self.six, body: workout)
        #expect(LiveWorkoutDraft.read(try draft.data()) == .draft(draft))
        try Self.log(&workout, tied.leadAt, minute: 3)
        try Self.log(&solo, tied.leadAt, minute: 3)
        let ahead = try #require(workout.rookScore())
        #expect(ahead.you > ahead.rook && ahead.count == 2)
        #expect(ahead.rookByRow == [rows[1].id: tied.rook, rows[2].id: ahead.rook - tied.rook])
        #expect(workout.rookScore(includingRows: false)?.rookByRow.isEmpty == true)
        #expect(try Self.read(workout) == Self.read(solo))
        #expect(workout.submission(finishedAt: Self.six, keepBoth: false) == solo.submission(finishedAt: Self.six, keepBoth: false))
        workout.addSet(to: workout.blocks[0].id, id: UUID())
        try Self.log(&workout, 12, minute: 4)
        #expect(workout.rookScore() == ahead)
        workout.undoLast(in: workout.blocks[0].id)
        workout.undoLast(in: workout.blocks[0].id)
        #expect(workout.rookScore() == tied)
        workout.figures = Self.workout([], version: 999).figures
        #expect(workout.rookScore() == tied)
    }

    @Test("The final match counts omitted slots and survives a draft or result round trip")
    func rookFinish() throws {
        var workout = Self.match()
        try Self.log(&workout, minute: 1)
        #expect(workout.rookResult() == nil)
        workout.acceptRookMatch()
        try Self.log(&workout, minute: 2)
        let partial = try #require(workout.rookResult())
        #expect(partial.you > 0 && partial.you < partial.rook && partial.count == 2)
        #expect(partial.transfer == nil && partial.yourAfter == nil)
        var skipped = workout
        let left = try #require(skipped.current)
        _ = skipped.removeSet(left)
        #expect(skipped.row(left) == nil)
        #expect(skipped.rookResult() == partial)
        let draft = LiveWorkoutDraft(deviceID: "phone", revision: 3, updatedAt: Self.six, body: skipped)
        guard case let .draft(loaded) = LiveWorkoutDraft.read(try draft.data()) else {
            Issue.record("Lost the agreed sets on reopening")
            return
        }
        #expect(loaded.body.rookResult() == partial)
        try Self.log(&workout, minute: 3)
        let tie = try #require(workout.rookResult())
        #expect(tie.you == tie.rook && tie.rook == partial.rook)
        workout.addSet(to: workout.blocks[0].id, id: UUID())
        try Self.log(&workout, 12, minute: 4)
        let summary = WorkoutFinishSummary(workout, finishedAt: Self.six)
        #expect(summary.rook == tie)
        #expect(try JSONDecoder().decode(WorkoutFinishSummary.self, from: JSONEncoder().encode(summary)) == summary)
        workout.trainSolo()
        #expect(WorkoutFinishSummary(workout, finishedAt: Self.six).rook == nil)
    }

    private static func wager(_ workout: LiveWorkout, state: RookWager.State = .accepted, id: String = "wager",
                              workoutID: String? = nil, indices: [Int] = [0, 1],
                              receipt: RookWager.Receipt? = nil) -> RookWager {
        RookWager(id: id, workoutID: workoutID ?? workout.id.uuidString.lowercased(), routineID: "routine", state: state,
                  winChance: 40, yourStake: 4, rookStake: 6, expiresAt: six.addingTimeInterval(3_600),
                  sets: indices.map {
                      .init(templateID: "bench", index: $0, lift: state == .offered ? nil : RookLift(kilograms: 80, reps: 6 - $0))
                  }, receipt: receipt)
    }

    private static func profileMatch(_ workout: LiveWorkout, sessions: [RivalSession]? = nil) throws -> RivalMatch {
        let payload = TrainStartPayload(schemaVersion: 1, routineID: "routine", title: workout.title,
            exercises: [.init(templateID: "bench", title: "bench", notes: nil, supersetID: nil,
                              restSeconds: nil, targets: workout.blocks[0].rows.map(\.set))],
            figures: workout.figures, lastXP: nil)
        return try #require(RivalMatch(payload, settings: RivalSettings(state: .active, name: "Slate"), sessions: sessions))
    }

    @Test("Rook has no bench history yet, even though the player does")
    func noviceRival() throws {
        var workout = Self.match()
        let match = try Self.profileMatch(workout, sessions: [])
        #expect(match.isFirstSession == true && match.turns.count == 2)
        try Self.log(&workout, minute: 1)
        workout.join(match)
        let first = try #require(workout.current)
        #expect(workout.rookInvitation(at: first) != nil && workout.rookWagerInvitation == nil)
        workout.acceptRookMatch()
        #expect(workout.rookLift(first)?.kilograms == 5)
        try Self.log(&workout, minute: 2)
        #expect(workout.rookScore() == nil && workout.rookResult() == nil)
        #expect(workout.submittedRookPracticeSlots != nil)
    }

    @Test("A profile visit replaces an unanswered local draw, waits for consent and uses the same turns after rest")
    func profileVisit() throws {
        var workout = Self.match()
        let match = try Self.profileMatch(workout)
        try Self.log(&workout, minute: 1)
        var season = RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 0, levels: [.init(skill: "chest", level: 31)], difficulty: .normal).season
        season.equipped = ["leather_jerkin"]
        let picture = OwnBody(levels: [.chest: 31], worn: [.body: "leather_jerkin"])
        workout.join(match, season: season)
        #expect(workout.rivalBody == picture)
        #expect(BesideState(workout, next: "Bench press").rivalBody == nil)
        let first = try #require(workout.current)
        #expect(workout.rookName == "Slate" && workout.rookInvitation(at: first)?.count == 2)
        #expect(workout.rookLift(first) == nil && workout.rookScore() == nil)
        var solo = workout
        solo.trainSolo()
        solo.join(match, season: season)
        solo.offerRookMatch()
        #expect(solo.rivalBody == nil)
        #expect(solo.rivalMatch == nil && solo.rookInvitation(at: first) == nil)
        #expect(workout.submittedRookPracticeSlots == nil && solo.submittedRookPracticeSlots == nil)
        workout.acceptRookMatch()
        let watch = BesideState(workout, next: "Bench press")
        #expect(watch.rivalBody == picture && watch.over.rivalBody == nil)
        var ready = workout
        ready.endRest()
        #expect(BesideState(ready, next: "Bench press").rivalBody == nil)
        for (offset, turn) in match.turns.enumerated() {
            let current = try #require(workout.current)
            #expect(workout.rookLift(current) == turn.lift)
            workout.setWeight(turn.lift.kilograms, current)
            try Self.log(&workout, turn.lift.reps, minute: offset + 2)
            #expect(workout.rivalTurn(current) == turn)
            let score = try #require(workout.rookScore())
            #expect(score.rookByRow[current.row] == turn.xp && score.you == score.rook)
        }
        let result = try #require(workout.rookResult())
        #expect(result.you == result.rook && result.rook == match.turns.reduce(0) { $0 + $1.xp })
        #expect(result.rookName == "Slate" && result.transfer == nil)
        let summary = WorkoutFinishSummary(workout, finishedAt: Self.six)
        let restored = try JSONDecoder().decode(WorkoutFinishSummary.self, from: JSONEncoder().encode(summary))
        #expect(restored.rook == result && restored.rivalBody == picture)
        let sent = try #require(workout.submission(finishedAt: Self.six, keepBoth: false))
        let submission = try APIJSONCoding.encode(sent)
        #expect(!String(decoding: submission, as: UTF8.self).contains("leather_jerkin"))
        #expect(sent.rookSlots == nil && sent.rookPracticeSlots == [-1, 0, 1])
        let plain = try #require(LoggedWorkoutSubmission.withoutRookPractice(submission))
        let legacy = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: plain)
        #expect(legacy.rookPracticeSlots == nil && legacy.exercises == sent.exercises)
        #expect(LoggedWorkoutSubmission.withoutRookPractice(plain) == nil)
    }

    @Test("Gear redraw keeps one opponent through skips and extras, with exactly the server score after resume")
    func gearRedraw() throws {
        var workout = Self.match()
        let match = try Self.profileMatch(workout)
        workout.join(match)
        let locked = match.redrawn(difficulty: .hardcore)
        workout.join(locked, gearLocked: true)
        workout.trainSolo()
        workout.join(match)
        #expect(workout.rookGearLocked && workout.rivalMatch == locked)
        #expect(!workout.canBindRookWager(Self.wager(workout)))
        try Self.log(&workout, minute: 1)
        let first = try #require(workout.current)
        workout.removeSet(first)
        let second = try #require(workout.current)
        try Self.log(&workout, minute: 2)
        #expect(workout.rivalTurn(second) == locked.turns[1])
        workout.addSet(to: second.block, id: UUID())
        try Self.log(&workout, 15, minute: 3)
        let restored = try JSONDecoder().decode(LiveWorkout.self, from: JSONEncoder().encode(workout))
        let sent = try #require(restored.submission(finishedAt: Self.six, keepBoth: false))
        #expect(sent.rookSlots == [-1, 1, -1])
        #expect(sent.rookPracticeSlots == nil)
        let expected = try locked.scores(sent.exercises, finished: true, slots: sent.rookSlots)
        let final = try #require(restored.rookResult())
        let live = try #require(restored.rookScore())
        #expect(live.count == 1 && live.rook == locked.turns[1].xp)
        #expect(final.you == expected.player && final.rook == expected.rival && final.you == live.you)
        #expect(throws: LoggedWorkoutError.self) {
            _ = try locked.scores(sent.exercises, finished: true, slots: [-1, 1, 1])
        }
    }

    @Test("A solo copy preserves warm-ups but can never submit the original uncertain wager")
    func wagerSoloRecovery() throws {
        var draft = Self.match()
        try Self.log(&draft, minute: 1)
        #expect(draft.soloAfterLostDecision() == nil)
        let accepted = Self.wager(draft)
        draft.pendingRookDecision = accepted.id
        var solo = try #require(draft.soloAfterLostDecision())
        #expect(solo.id != draft.id && solo.blocks == draft.blocks && solo.startedAt == draft.startedAt)
        #expect(solo.pendingRookDecision == nil && solo.rookWagerID == nil)
        #expect(!solo.canBindRookWager(accepted) && solo.rookInvitation(at: solo.current) == nil)
        try Self.log(&solo, minute: 2)
        let sent = try #require(solo.submission(finishedAt: Self.six, keepBoth: false))
        #expect(sent.id != accepted.workoutID && sent.rookSlots == nil)
        let bound = draft.bindRookWager(accepted)
        #expect(bound && draft.soloAfterLostDecision() == nil)
    }

    @Test func wagerConsentBindsTermsWithoutRevealingAnyRoll() throws {
        var workout = Self.workout([Lift("bench", sets: [Self.set(), Self.set()], last: [Self.set(), Self.set()])])
        let key = workout.id.uuidString.lowercased()
        func reply(_ state: RookWager.State, baseline: Int = 100, transfer: Int? = nil) -> RookWager {
            let receipt = transfer.map { coins in
                RookWager.Receipt(you: 110, rook: 95, transfer: coins, yourBefore: 10_000, rookBefore: 9_000,
                                  yourAfter: 10_000 + 1_000 * Int64(coins), rookAfter: 9_000 - 1_000 * Int64(coins))
            }
            return RookWager(id: "match", workoutID: key, routineID: "routine", state: state, winChance: 40,
                yourStake: 4, rookStake: 9, expiresAt: Self.six + 300,
                sets: [0, 1].map { .init(templateID: "bench", index: $0, lift: nil) },
                receipt: receipt, terms: .init(baseline: baseline, chance: 40), rivalName: "Slate")
        }
        var season = RivalCareer(seed: 9, daysPerWeek: 1, weeklyXP: 0, levels: [], difficulty: .normal).season
        season.equipped = ["lotus_band"]
        workout.join(try Self.profileMatch(workout), season: season)
        #expect(workout.rookWagerInvitation != nil)
        let offer = reply(.offered)
        var free = workout
        free.acceptRookMatch()
        #expect(!free.canBindRookWager(offer))
        var warm = Self.workout([Lift("bench", sets: [Self.set(20, 5, "warmup"), Self.set(), Self.set()],
                                      last: [Self.set(), Self.set()])])
        warm.join(try Self.profileMatch(warm))
        #expect(warm.rookWagerInvitation != nil && warm.rookInvitation(at: warm.current) == nil)
        var late = workout
        try Self.log(&late, minute: 1)
        #expect(!late.canBindRookWager(offer))
        workout.pendingRookDecision = offer.id
        workout.rookAgreement = offer
        var restored = try JSONDecoder().decode(LiveWorkout.self, from: JSONEncoder().encode(workout))
        #expect(!restored.canBindRookWager(reply(.accepted, baseline: 99)))
        let accepted = restored.bindRookWager(reply(.accepted))
        #expect(accepted)
        #expect(restored.rivalMatch == nil && restored.rookName == "Slate")
        restored.pendingRookDecision = nil
        try Self.log(&restored, minute: 1)
        #expect(restored.rookScore() == nil && restored.rookResult() == nil)
        #expect(restored.submission(finishedAt: Self.six + 180, keepBoth: false)?.rookSlots == [0])
        let summary = WorkoutFinishSummary(restored, finishedAt: Self.six + 180)
        #expect(summary.settled(with: reply(.won, transfer: 8)) == nil)
        #expect(summary.settled(with: reply(.won, baseline: 99, transfer: 9)) == nil)
        #expect(summary.settled(with: reply(.won, transfer: 9))?.rook?.transfer == 9)
        #expect(summary.settled(with: reply(.won, transfer: 9))?.rivalBody?.worn[.ring] == "lotus_band")
    }

    @Test func wagerExactNormalLaw() throws {
        let faces = [2, 5, 8, 9, 12]
        var scores: [Int] = []
        for i in faces.indices {
            for j in faces.indices {
                for selector in 0..<4 {
                    scores.append(faces[RivalMatch.normalIndex(i, j, selector)])
                }
            }
        }
        let totals = scores.flatMap { first in scores.map { first + $0 } }
        for target in 6...23 {
            let wins = totals.filter { $0 < target }.count
            let decisive = totals.filter { $0 != target }.count
            let lower = try #require(RookDice.decisivePercent([faces, faces], baseline: target))
            #expect(lower * decisive <= 100 * wins)
            #expect((lower + 1) * decisive >= 100 * wins)
        }
        #expect(RookDice.decisivePercent([[1, 2]], baseline: 1) == nil)
    }

    @Test("A paid match replaces the local draw only on a matching server acceptance")
    func wagerBinding() throws {
        var workout = Self.match()
        try Self.log(&workout, minute: 1)
        let offer = Self.wager(workout, state: .offered)
        #expect(workout.canBindRookWager(offer))
        #expect(workout.submission(finishedAt: Self.six, keepBoth: false)?.rookSlots == nil)
        for invalid in [offer, Self.wager(workout, state: .declined), Self.wager(workout, indices: [1, 0]),
                        Self.wager(workout, indices: [0]), Self.wager(workout, workoutID: "another")] {
            let unchanged = workout
            let bound = workout.bindRookWager(invalid)
            #expect(!bound && workout == unchanged)
        }
        workout.pendingRookDecision = offer.id
        let draft = LiveWorkoutDraft(deviceID: "phone", revision: 2, updatedAt: Self.six, body: workout)
        #expect(LiveWorkoutDraft.read(try draft.data()) == .draft(draft))
        let other = Self.wager(workout, id: "different")
        #expect(!workout.canBindRookWager(other))
        let accepted = Self.wager(workout)
        let bound = workout.bindRookWager(accepted)
        workout.pendingRookDecision = nil
        #expect(bound && workout.rookWagerID == offer.id)
        workout.trainSolo()
        #expect(workout.rookWagerID == offer.id)
        let first = try #require(workout.current)
        #expect(workout.rookLift(first)?.reps == 6)
        try Self.log(&workout, 6, minute: 2)
        let live = try #require(workout.rookScore())
        #expect(live.you == live.rook && live.you > 0)
        let scorer = try Self.scorer(workout)
        let xp = try scorer.wagerXP([("bench", Self.set(80, 6))])
        #expect(live.rook == Int(xp.rounded(.toNearestOrEven)))
        #expect(workout.rookResult() == nil)
    }

    @Test("Original wager offsets survive a skip, an edited set, an extra, a restart and a retried acceptance")
    func wagerSubmission() throws {
        var workout = Self.match()
        let wager = Self.wager(workout)
        let bound = workout.bindRookWager(wager)
        try #require(bound)
        try Self.log(&workout, minute: 1)
        let skip = try #require(workout.current)
        workout.removeSet(skip)
        let second = try #require(workout.current)
        workout.setWeight(82.5, second)
        try Self.log(&workout, 6, minute: 2)
        workout.addSet(to: second.block, id: UUID())
        try Self.log(&workout, 8, minute: 3)
        let draft = LiveWorkoutDraft(deviceID: "phone", revision: 5, updatedAt: Self.six, body: workout)
        guard case let .draft(recovered) = LiveWorkoutDraft.read(try draft.data()) else {
            Issue.record("Could not reopen the funded session")
            return
        }
        var resumed = recovered.body
        let rebound = resumed.bindRookWager(wager)
        #expect(rebound && resumed == workout)
        let sent = try #require(resumed.submission(finishedAt: Self.six.addingTimeInterval(250), keepBoth: true))
        #expect(sent.rookSlots == [-1, 1, -1])
        #expect(sent.rookPracticeSlots == nil)
        #expect(sent.exercises[0].sets[1] == Self.set(82.5, 6))
        #expect(try LoggedWorkouts.validate(sent, now: sent.endedAt).rookSlots == sent.rookSlots)
    }

    @Test("A cleared load stays in the workout without taking a wager slot or shifting the next lift")
    func wagerClearedLoad() throws {
        for load in [0.0, nil] as [Double?] {
            var workout = Self.match()
            var solo = workout
            solo.trainSolo()
            let wager = Self.wager(workout)
            let bound = workout.bindRookWager(wager)
            try #require(bound)
            func finish(_ session: inout LiveWorkout) throws -> LoggedWorkoutSubmission {
                try Self.log(&session, minute: 1)
                let first = try #require(session.current)
                try Self.log(&session, minute: 2)
                try Self.log(&session, minute: 3)
                session.setWeight(load, first)
                return try #require(session.submission(finishedAt: Self.six.addingTimeInterval(240), keepBoth: false))
            }
            let sent = try finish(&workout)
            let plain = try finish(&solo)
            #expect(try LoggedWorkouts.validate(sent, now: sent.endedAt).rookSlots == [-1, -1, 1])
            #expect(sent.exercises[0].sets[1] == Self.set(load, 5))
            #expect(sent.exercises == plain.exercises && plain.rookSlots == nil)
            let earned = try Self.read(workout, isFinishing: true)
            #expect(try earned == Self.read(solo, isFinishing: true))
        }
    }

    @Test("Only the server can supply a paid verdict, for this exact workout and wager")
    func wagerReceipt() throws {
        var workout = Self.match()
        let match = Self.wager(workout)
        let bound = workout.bindRookWager(match)
        try #require(bound)
        try Self.log(&workout, minute: 1)
        try Self.log(&workout, 7, minute: 2)
        let pending = WorkoutFinishSummary(workout, finishedAt: Self.six.addingTimeInterval(130))
        #expect(pending.hasRookMatch && pending.rookWagerID == match.id && pending.rook == nil)
        let summary = try JSONDecoder().decode(WorkoutFinishSummary.self, from: JSONEncoder().encode(pending))
        let receipt = RookWager.Receipt(you: 1_200, rook: 1_100, transfer: 6,
                                       yourBefore: 12_160, rookBefore: 10_000, yourAfter: 18_160, rookAfter: 4_000)
        #expect(summary.settled(with: match) == nil)
        #expect(summary.settled(with: Self.wager(workout, state: .won, id: "other", receipt: receipt)) == nil)
        #expect(summary.settled(with: Self.wager(workout, state: .won, workoutID: "wrong", receipt: receipt)) == nil)
        #expect(summary.settled(with: Self.wager(workout, state: .lost, receipt: receipt)) == nil)
        let paid = Self.wager(workout, state: .won, receipt: receipt)
        let result = try #require(summary.settled(with: paid))
        #expect(result.rookStory != nil && result.rookStory == pending.rookStory)
        #expect(result.rook?.transfer == 6 && result.rook?.yourAfter == 18_160 && result.rook?.count == 2)
        #expect(result.settled(with: paid) == result)
    }

    @Test("One more repetition never pays less, and the strip shows what the row then shows")
    func strip() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set(), Self.set()])], totals: Self.faded)
        try Self.log(&workout, minute: 0)
        let strip = try Self.strip(workout, through: 30).map(\.figure)
        #expect(strip.count == 30 && (strip[0] ?? 0) > 0)
        for (fewer, more) in zip(strip, strip.dropFirst()) { #expect((more ?? 0) >= (fewer ?? 0) - 1e-9) }
        #expect((strip[29] ?? 0) > (strip[7] ?? 0) * 1.5)
        try Self.log(&workout, 9, minute: 3)
        #expect(try Self.near(Self.figures(Self.read(workout), workout.blocks[0])[1], strip[8]))
    }

    @Test("The strip shows what the row then shows when going back to a superset takes its first-time sum away again")
    func stripBackInASuperset() throws {
        // A little below a level once held: the first 150 XP pay double, whichever set brings them.
        let held = Double(LevelCurve.xp(forLevel: 40))
        var workout = Self.workout([Lift("a", superset: 0, sets: [Self.set(20), Self.set(20)]),
                                    Lift("b", best: nil, superset: 0, sets: [Self.set(20), Self.set(20)]), Lift("c", sets: [Self.set(20)])],
                                   totals: [.init(skill: "chest", earned: held, granted: 0, decayed: 300, muscleMemory: 0)])
        for minute in 0..<2 { try Self.log(&workout, minute: minute) }
        workout.bringForward(workout.blocks[2].id)
        try Self.log(&workout, minute: 2)
        #expect(try Self.read(workout).sums.count == 1 && workout.current?.block == workout.blocks[0].id)
        let strip = try Self.strip(workout, through: 8)
        try Self.log(&workout, 8, minute: 3)
        let reading = try Self.read(workout)
        #expect(reading.sums.isEmpty && Self.near(Self.figures(reading, workout.blocks[0])[1], strip[7].figure))
    }

    @Test("A hold's strip goes up in fives, and a lift with no weight has a hundred steps")
    func stripLengths() throws {
        var hold = Self.workout([Lift("plank", .timed, shares: [.core: 1], sets: [LoggedSet(kind: "normal", durationSeconds: 45)])])
        let row = try #require(hold.current)
        #expect(LiveWorkoutScorer.stripLength(hold, row: row) == 120)
        let strip = try Self.strip(hold, through: 120)
        try Self.log(&hold, seconds: 45, minute: 0)
        #expect(try Self.near(strip[8].figure, Self.read(hold).total) && (strip[8].figure ?? 0) > 0)
        for (kind, kilograms, length) in [(LiftEntryKind.weighted, 80.0, 30), (.bodyweight, nil, 100), (.weightedBodyweight, nil, 100),
                                          (.weightedBodyweight, 10, 30), (.assisted, 20, 30)] {
            let workout = Self.workout([Lift("lift", kind, sets: [Self.set(kilograms)])])
            #expect(try LiveWorkoutScorer.stripLength(workout, row: #require(workout.current)) == length, "\(kind)")
        }
    }

    @Test("The column adds up to the total after logging, an undo, a changed type and a changed weight")
    func addsUp() throws {
        var workout = Self.workout([
            Lift("press", sets: [Self.set(40, 10, "warmup")] + Array(repeating: Self.set(), count: 4)),
            Lift("row", shares: [.back: 1, .biceps: 0.5], sets: Array(repeating: Self.set(60, 10), count: 3)),
            Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint(), Self.sprint()]),
        ], totals: Self.faded)
        for minute in 0..<8 { try Self.log(&workout, minute: minute) }
        #expect(try Self.addsUp(Self.read(workout)))
        try Self.log(&workout, seconds: 90, minute: 9)
        let before = try Self.read(workout)
        #expect(Self.addsUp(before) && before.rows.count == 9 && before.distanceXP > 0 && before.distanceXP < before.total)
        workout.undoLast(in: workout.blocks[1].id)
        let undone = try Self.read(workout)
        #expect(Self.addsUp(undone) && undone.rows.count == 8 && undone.total < before.total)
        let row = LiveWorkout.RowReference(block: workout.blocks[0].id, row: workout.blocks[0].rows[1].id)
        workout.setKind("warmup", row)
        let changed = try Self.read(workout)
        #expect(Self.addsUp(changed) && changed.total < undone.total)
        workout.setWeight(90, row)
        #expect(try Self.addsUp(Self.read(workout)))
    }

    @Test("The same workout read again and again pays exactly the same")
    func theSameEveryTime() throws {
        let shares: [Skill: Double] = [.chest: 1, .triceps: 0.31, .shoulders: 0.47, .core: 0.13, .back: 0.29, .biceps: 0.17]
        let lifts = (0..<4).map { Lift("lift\($0)", shares: shares, sets: [Self.set(82.5, 7), Self.set(77.3 + Double($0), 9)]) }
        var workout = Self.workout(lifts, totals: Self.faded)
        for minute in 0..<8 { try Self.log(&workout, minute: minute) }
        let totals = try Set((0..<200).map { _ in try Self.read(workout).total })
        #expect(totals.count == 1)
    }

    @Test("Muscle memory is in the figures")
    func muscleMemory() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set()])], totals: Self.faded)
        try Self.log(&workout, minute: 0)
        let reading = try Self.read(workout)
        let player = workout.figures.player, exercise = workout.figures.exercises[0]
        let credited = try XPForecastScoringContextPayload(
            scoringVersion: 9, occurredAt: Self.six, bodyMassKilograms: 80, energyMultiplier: 0.75, trainingMultiplier: 1.5,
            comebackMultiplier: nil, drinkMultiplier: 1.1, totalsBefore: player.totalsBefore, rollingBests: [#require(exercise.rollingBest)],
            modifiers: [], exercises: [.init(id: "press", attribution: exercise.shares,
                                             sets: [.init(weightKilograms: 80, repetitions: 8, kind: "normal")])]).credited()
        #expect(Self.near(Self.figures(reading, workout.blocks[0])[0], credited.total))
        #expect(credited.total > (credited.bySet["press"]?.first ?? 0) + 1)
    }

    @Test("The same exercise twice shares its three paid warm-ups")
    func sameExerciseTwice() throws {
        let sets = [Self.set(40, 10, "warmup"), Self.set(40, 10, "warmup"), Self.set()]
        var workout = Self.workout([Lift("press", sets: sets), Lift("press", sets: sets)])
        for minute in 0..<6 { try Self.log(&workout, minute: minute) }
        let reading = try Self.read(workout), second = Self.figures(reading, workout.blocks[1])
        #expect(Self.addsUp(reading))
        #expect(Self.near(second[1], 0) && (second[0] ?? 0) > 0 && (second[2] ?? 0) > 0)
    }

    @Test("A set to failure pays 1.15 times a normal one")
    func failure() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set(), Self.set(80, 8, "failure")])])
        for minute in 0..<2 { try Self.log(&workout, minute: minute) }
        let rows = Self.figures(try Self.read(workout), workout.blocks[0])
        #expect(Self.near(rows[1], (rows[0] ?? 0) * 1.15))
    }

    // MARK: A lift done for the first time

    @Test("A first-time lift waits, then brings one sum, worked out again when a set is added")
    func firstTime() throws {
        var workout = Self.workout([Lift("new", best: nil, sets: [Self.set(40, 10), Self.set(60, 5)]), Lift("press", sets: [Self.set()])])
        #expect(try Self.strip(workout, through: 3) == [.waiting, .waiting, .waiting])
        try Self.log(&workout, minute: 0)
        var reading = try Self.read(workout)
        #expect(Self.figures(reading, workout.blocks[0]) == [nil, nil] && reading.sums.isEmpty && reading.total == 0)
        #expect(reading.rows[workout.blocks[0].rows[0].id] == .waiting)
        try Self.log(&workout, minute: 1)
        reading = try Self.read(workout)
        let sum = try #require(reading.sums[workout.blocks[0].id])
        #expect(sum > 0 && Self.near(reading.total, sum) && Self.figures(reading, workout.blocks[0]) == [nil, nil])
        // A set added is not one that was planned: the sum stands until it is logged.
        workout.addSet(to: workout.blocks[0].id, id: UUID())
        #expect(try Self.read(workout).sums[workout.blocks[0].id] == sum)
        try Self.log(&workout, minute: 2)
        #expect(try #require(Self.read(workout).sums[workout.blocks[0].id]) > sum + 1)
    }

    @Test("Stopping after two of three, or opening another exercise, brings the sum")
    func firstTimeCutShort() throws {
        var workout = Self.workout([Lift("new", best: nil, sets: Array(repeating: Self.set(40, 10), count: 3)),
                                    Lift("press", sets: [Self.set()])])
        for minute in 0..<2 { try Self.log(&workout, minute: minute) }
        #expect(try Self.read(workout).sums.isEmpty)
        let sum = try #require(try Self.read(workout, isFinishing: true).sums[workout.blocks[0].id])
        workout.bringForward(workout.blocks[1].id)
        #expect(try sum > 0 && Self.near(Self.read(workout).sums[workout.blocks[0].id], sum))
    }

    @Test("Its partner in a superset is not another exercise opened")
    func firstTimeInASuperset() throws {
        var workout = Self.workout([Lift("a", superset: 0, sets: [Self.set(), Self.set()]),
                                    Lift("b", best: nil, superset: 0, sets: [Self.set(), Self.set()]),
                                    Lift("c", best: nil, sets: [Self.set()])])
        for minute in 0..<3 {
            try Self.log(&workout, minute: minute)
            #expect(try Self.read(workout).sums.isEmpty)
        }
        try Self.log(&workout, minute: 3)
        #expect(try Array(Self.read(workout).sums.keys) == [workout.blocks[1].id])
    }

    @Test("The same first-time lift further down waits again, and its sum is what it adds")
    func firstTimeTwice() throws {
        let new = Lift("new", best: nil, sets: [Self.set(40, 10), Self.set(40, 10)])
        var workout = Self.workout([new, new])
        for minute in 0..<3 { try Self.log(&workout, minute: minute) }
        let one = try Self.read(workout)
        #expect(Array(one.sums.keys) == [workout.blocks[0].id] && one.rows[workout.blocks[1].rows[0].id] == .waiting)
        try Self.log(&workout, minute: 3)
        let both = try Self.read(workout)
        #expect(both.sums.count == 2 && Self.addsUp(both) && both.total > one.total)
    }

    // MARK: Runs, rows and rides

    @Test("Three sprints each have a figure, and together are the score of 1,200 m in 273 s")
    func sprints() throws {
        var workout = Self.workout([Lift("sprints", .distance, activity: Self.running, sets: Array(repeating: Self.sprint(), count: 3))],
                                   totals: Self.faded)
        for (minute, seconds) in [90.0, 91, 92].enumerated() { try Self.log(&workout, seconds: seconds, minute: minute) }
        let reading = try Self.read(workout), rows = Self.figures(reading, workout.blocks[0])
        let base = try ActivityScoring.score(ActivityEvidence(activity: .running, source: .hevy, activeSeconds: 273, distanceMetres: 1_200),
                                             version: .v9).skillShares
        let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, SkillTotals(skill: $0, earned: 60_000, granted: 0, decayed: 25_000)) })
        let award = try WorkoutScoring.grade(baseXPBySkill: base, version: .v9, totalsBefore: totals, creditedMultiplier: 1.5 * 0.75)
        // A drink is for lifting, so it is not in here.
        let paid = (award.progressionBeforeEnergy.values.reduce(0, +) + award.rawMuscleMemoryBonus.values.reduce(0, +)) * 1.5 * 0.75
        #expect(award.rawMuscleMemoryBonus.isEmpty == false && rows.allSatisfy { ($0 ?? 0) > 0 })
        #expect(Self.near(rows.reduce(0) { $0 + ($1 ?? 0) }, paid) && Self.near(reading.distanceXP, paid) && Self.near(reading.total, paid))
    }

    /// The server's order is by place, read as text, and places move up as
    /// exercises are begun. What a run paid must not move with them.
    @Test("Beginning another exercise leaves the runs' figures alone")
    func runsKeepTheirPlace() throws {
        let run = Lift("run", .distance, activity: Self.running, sets: [Self.sprint(1_500)])
        let far = Lift("far", .distance, activity: .init(type: .walking, countsDistance: true), sets: [Self.sprint(9_000)])
        let lifts = (0..<10).map { Lift("lift\($0)", shares: [.back: 1], sets: [Self.set()]) }
        let held = Double(LevelCurve.xp(forLevel: 40))
        // Muscle memory pays the first of the two that trains the legs.
        var workout = Self.workout(Array(lifts[..<2]) + [run] + Array(lifts[2...]) + [far], totals: [
            .init(skill: "quads", earned: held, granted: 0, decayed: 200, muscleMemory: 0),
        ])
        func legs() throws -> [Double?] { try [2, 11].flatMap { try Self.figures(Self.read(workout), workout.blocks[$0]) } }
        for index in [2, 11] + Array(0..<2) + Array(3..<9) {
            workout.bringForward(workout.blocks[index].id)
            try Self.log(&workout, seconds: index == 2 ? 300 : index == 11 ? 6_000 : nil, minute: index)
        }
        let before = try legs()
        for index in 9..<11 {
            workout.bringForward(workout.blocks[index].id)
            try Self.log(&workout, minute: index)
            #expect(try zip(legs(), before).allSatisfy { Self.near($0, $1) })
        }
    }

    @Test("A warm-up lap is left out, as the server leaves it out, and an indoor bike is paid for its time")
    func countedRows() throws {
        var workout = Self.workout([Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint(), Self.sprint()])])
        try Self.log(&workout, seconds: 90, minute: 0)
        let one = try Self.read(workout).total
        try Self.log(&workout, seconds: 300, minute: 1)
        workout.setKind("warmup", .init(block: workout.blocks[0].id, row: workout.blocks[0].rows[1].id))
        #expect(try Self.near(Self.read(workout).total, one) && Self.figures(Self.read(workout), workout.blocks[0])[1] == 0)

        func ride(_ metres: Double) throws -> Double {
            var ride = Self.workout([Lift("bike", .distance, activity: .init(type: .cycling, countsDistance: false), sets: [Self.sprint(metres)])])
            try Self.log(&ride, seconds: 600, minute: 0)
            return try Self.read(ride).total
        }
        let far = try ride(4_000), short = try ride(1)
        #expect(far > 0 && Self.near(far, short))
    }

    // MARK: XP that cannot be known

    @Test("What the server would refuse, or this app cannot know, is waiting and stops nothing else")
    func waiting() throws {
        func waits(_ lift: Lift, seconds: Double? = nil, bodyMass: Double? = 80, _ change: (inout LiveWorkout) -> Void = { _ in }) throws -> Bool {
            var workout = Self.workout([lift, Lift("run", .distance, activity: Self.running, sets: [Self.sprint()])], bodyMass: bodyMass)
            try Self.log(&workout, seconds: seconds, minute: 0)
            try Self.log(&workout, seconds: 90, minute: 1)
            change(&workout)
            let reading = try Self.read(workout)
            #expect(Self.addsUp(reading) && reading.distanceXP > 0)
            return reading.rows[workout.blocks[0].rows[0].id] == .waiting
        }
        let sprint = Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint()])
        #expect(try waits(sprint, seconds: 20))
        #expect(try waits(sprint, seconds: 90) { $0.setTime(nil, .init(block: $0.blocks[0].id, row: $0.blocks[0].rows[0].id)) })
        #expect(try waits(Lift("own run", .distance, shares: [:], sets: [Self.sprint()]), seconds: 90))
        #expect(try waits(Lift("refused", shares: [:], sets: [Self.set()])))
        #expect(try waits(Lift("no weight", sets: [Self.set(nil)])))
        #expect(try waits(Lift("own dip", .weightedBodyweight, needsWeight: true, sets: [Self.set(0)])))
        #expect(try waits(Lift("too much help", .assisted, sets: [Self.set(80)])))
        #expect(try waits(Lift("pull-up", .bodyweight, sets: [Self.set(nil)]), bodyMass: nil))
        #expect(try !waits(Lift("pull-up", .bodyweight, sets: [Self.set(nil)])))
        #expect(try !waits(sprint, seconds: 90))
    }

    /// A second workout begun straight after the first, on a phone whose clock is slow.
    @Test("A phone's clock behind the last time an exercise was done stops nothing")
    func slowClock() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set(), Self.set()])])
        try Self.log(&workout, minute: 0)
        let scorer = try Self.scorer(workout), before = Self.six.addingTimeInterval(-90_000), row = try #require(workout.current)
        #expect(try scorer.read(workout, at: before) == scorer.read(workout, at: Self.six))
        #expect(try scorer.road(workout, at: before).total == scorer.road(workout, at: Self.six).total)
        #expect(try scorer.strip(workout, row: row, through: 3, at: before) == scorer.strip(workout, row: row, through: 3, at: Self.six))
    }

    @Test("A scoring version this app has never heard of gives no scorer")
    func newerServer() {
        #expect(LiveWorkoutScorer(Self.workout([], version: 99).figures) == nil)
    }

    // MARK: The road

    @Test("With nothing logged the road ends where the whole workout at its targets ends")
    func road() throws {
        let last = [LoggedSet(kind: "normal", durationSeconds: 92, distanceMetres: 400)]
        var workout = Self.workout([
            Lift("press", superset: 0, sets: [Self.set(40, 10, "warmup"), Self.set(), Self.set()]),
            Lift("row", shares: [.back: 1], superset: 0, sets: [Self.set(60, 10), Self.set(60, 10)]),
            Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint(), Self.sprint()], last: last),
        ], totals: Self.faded)
        let road = try Self.road(workout)
        let blocks = workout.blocks.map { road.blocks[$0.id] ?? 0 }
        for minute in 0..<5 { try Self.log(&workout, minute: minute) }
        for minute in 5..<7 { try Self.log(&workout, seconds: 92, minute: minute) }
        let whole = try Self.read(workout)
        #expect(whole.total > 0 && Self.near(road.end, whole.total) && Self.near(road.total, whole.total))
        #expect(Self.near(blocks.reduce(0, +), whole.total) && blocks.allSatisfy { $0 > 0 })
        #expect(Self.near(road.xpBySkill[.back], whole.xpBySkill[.back]))
    }

    @Test("The road runs to last time's XP, or to the figure on screen, when that is further")
    func roadEnd() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set()])], lastXP: 1_000_000)
        #expect(try Self.road(workout).end == 1_000_000)
        workout.shownXP = 2_000_000
        #expect(try Self.road(workout).end == 2_000_000)
    }

    @Test("Until a lift never done before is done the road ends at last time's XP and names no level to come")
    func roadBeforeAFirstTimeSum() throws {
        let twenty = Double(LevelCurve.xp(forLevel: 20)), thirty = Double(LevelCurve.xp(forLevel: 30))
        let totals = [XPForecastScoringContextPayload.Totals(skill: "chest", earned: twenty - 100, granted: 0, decayed: 0, muscleMemory: 0),
                      .init(skill: "back", earned: thirty - 50, granted: 0, decayed: 0, muscleMemory: 0),
                      .init(skill: "core", earned: Double(LevelCurve.xp(forLevel: 60)), granted: 0, decayed: 0, muscleMemory: 0)]
        var workout = Self.workout([Lift("press", shares: [.chest: 1], sets: [Self.set()]), Lift("new", best: nil, shares: [.core: 1], sets: [Self.set(), Self.set()]),
                                    Lift("row", shares: [.back: 1], sets: [Self.set()])], totals: totals, lastXP: 5_000)
        #expect(try Self.road(workout).end == 5_000 && Self.road(workout).levels.isEmpty)
        try Self.log(&workout, minute: 0)
        workout.shownXP = try Self.read(workout).total
        workout.bringForward(workout.blocks[1].id)
        #expect(try Self.road(workout).end == 5_000 && Self.road(workout).levels.map(\.level) == [20])
        try Self.log(&workout, minute: 1)
        #expect(try Self.road(workout).end == 5_000)
        // Its sum is in, so the rest can be told again.
        try Self.log(&workout, minute: 2)
        #expect(try Self.road(workout).levels.map(\.level) == [20, 30])
    }

    @Test("Each exercise still to come has what it would add, except one never done before")
    func roadBlocks() throws {
        var workout = Self.workout([Lift("press", sets: [Self.set(), Self.set()]), Lift("new", best: nil, sets: [Self.set()]),
                                    Lift("row", shares: [.back: 1], sets: [Self.set()])])
        let whole = try Self.road(workout)
        try Self.log(&workout, minute: 0)
        let left = try Self.road(workout)
        #expect(Self.near(left.total, whole.total))
        #expect(Self.near(left.blocks[workout.blocks[0].id], (whole.blocks[workout.blocks[0].id] ?? 0) / 2))
        #expect(left.blocks[workout.blocks[1].id] == nil && Self.near(left.blocks[workout.blocks[2].id], whole.blocks[workout.blocks[2].id]))
        try Self.log(&workout, minute: 1)
        #expect(try Self.road(workout).blocks[workout.blocks[0].id] == nil)
    }

    @Test("A distance still to do is taken at last time's pace, and a time already typed stands")
    func roadPace() throws {
        let last = [LoggedSet(kind: "normal", durationSeconds: 92, distanceMetres: 400)]
        func total(_ metres: Double, typed: Double? = nil, last: [LoggedSet]) throws -> Double {
            var workout = Self.workout([Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint(metres)], last: last)])
            if let typed { workout.setTime(typed, try #require(workout.current)) }
            return try Self.road(workout).total
        }
        #expect(try Self.near(total(800, last: last), total(800, typed: 184, last: [])))
        #expect(try Self.near(total(400, typed: 80, last: last), total(400, typed: 80, last: [])))
        #expect(try total(400, last: []) == 0)
    }

    @Test("A level is marked at the XP the workout has paid when it is reached")
    func levels() throws {
        let twenty = Double(LevelCurve.xp(forLevel: 20)), thirty = Double(LevelCurve.xp(forLevel: 30))
        let totals = [XPForecastScoringContextPayload.Totals(skill: "chest", earned: twenty - 100, granted: 0, decayed: 0, muscleMemory: 0),
                      .init(skill: "back", earned: thirty - 50, granted: 0, decayed: 0, muscleMemory: 0)]
        var workout = Self.workout([Lift("press", shares: [.chest: 1], sets: [Self.set(20)]),
                                    Lift("row", shares: [.back: 1], sets: [Self.set(20)])], totals: totals)
        // The first is short of its level, the second reaches it.
        let small = try Self.road(workout)
        #expect(small.levels.isEmpty && small.total < 50)
        let press = LiveWorkout.RowReference(block: workout.blocks[0].id, row: workout.blocks[0].rows[0].id)
        workout.setWeight(80, press)
        var road = try Self.road(workout)
        #expect(road.levels.map(\.skill) == [.chest] && road.levels.first?.level == 20 && Self.near(road.levels.first?.at, 100))
        workout.setWeight(80, .init(block: workout.blocks[1].id, row: workout.blocks[1].rows[0].id))
        road = try Self.road(workout)
        #expect(road.levels.map(\.level) == [20, 30])
        #expect(Self.near(road.levels.last?.at, (road.blocks[workout.blocks[0].id] ?? 0) + 50))
        // A level already passed keeps its place.
        try Self.log(&workout, minute: 0)
        #expect(try Self.near(Self.road(workout).levels.first?.at, 100))
    }

    /// Ten minutes in all turns intervals of climbing from one skill to another,
    /// so the first of them reaches a level that the second takes back.
    @Test("A level the later laps take back is not marked")
    func levelTakenBack() throws {
        let lap = LoggedSet(kind: "normal", durationSeconds: 400)
        let climbing = Lift("steps", .distance, activity: .init(type: .stairClimbing, countsDistance: false), sets: [lap, lap], last: [lap, lap])
        let road = try Self.road(Self.workout([climbing]))
        #expect((road.xpBySkill[.conditioning] ?? 0) < 1e-6 && (road.xpBySkill[.endurance] ?? 0) > 1_000)
        #expect(road.levels.map(\.skill) == [.endurance, .endurance])
        #expect(road.levels.allSatisfy { $0.at > 0 && $0.at <= road.total })
    }

    /// A crawl after a sprint takes most of the sprint's XP back, but the time it
    /// adds trains endurance, which keeps its level.
    @Test("A level kept while the total falls is marked inside the road")
    func levelKeptAsTheTotalFalls() throws {
        let sprints = Lift("sprints", .distance, activity: Self.running, sets: [Self.sprint(1_500), Self.sprint(100)])
        func road(_ totals: [XPForecastScoringContextPayload.Totals]) throws -> LiveWorkoutScorer.Road {
            var workout = Self.workout([sprints], totals: totals)
            for (row, seconds) in zip(workout.blocks[0].rows, [300.0, 2_000]) {
                workout.setTime(seconds, .init(block: workout.blocks[0].id, row: row.id))
            }
            return try Self.road(workout)
        }
        let endurance = try #require(road([]).xpBySkill[.endurance])
        let short = Double(LevelCurve.xp(forLevel: 30)) - endurance * 0.9
        let far = Double(LevelCurve.xp(forLevel: 60))
        let marked = try road(Skill.allCases.map {
            .init(skill: $0.rawValue, earned: $0 == .endurance ? short : far, granted: 0, decayed: 0, muscleMemory: 0)
        })
        #expect(marked.levels.map(\.level) == [30] && marked.levels.allSatisfy { $0.at > 0 && $0.at <= marked.total + 1e-6 })
    }

    @Test("Two levels at most are marked")
    func twoLevels() throws {
        let workout = Self.workout([Lift("press", shares: [.chest: 1, .triceps: 1], sets: Array(repeating: Self.set(), count: 4))])
        let road = try Self.road(workout)
        #expect(road.levels.count == 2 && road.levels[0].at <= road.levels[1].at && road.levels[1].at < road.total)
    }
}

private extension SetXP {
    var figure: Double? { if case .xp(let xp) = self { xp } else { nil } }
}
