#if DEBUG
import Foundation
import IronroadCore

/// Fixed workouts, lifts and finds, so that a picture or a screen test of the
/// Log needs no server. `--ironroad-open=log` opens on them, and a state's
/// name after that shows the state.
@MainActor
final class PadLogSamples {
    let settings: ConnectionSettings
    let log: PhoneAdventureLogViewModel
    let diaries: PhoneDiaryStore
    let pets: PhonePetStore
    let items: PhoneItemLogStore
    private let state: String
    private let server: Server

    /// Answers at once, unless the state it stands for is one of waiting,
    /// failing, or failing the second time.
    private actor Server {
        let state: String
        private var reads: [String: Int] = [:]
        init(state: String) { self.state = state }

        func answer<Value: Sendable>(_ name: String, _ value: Value) async throws -> Value {
            reads[name, default: 0] += 1
            switch state {
            case "loading": try await Task.sleep(for: .seconds(3_600))
            case "error": throw URLError(.cannotConnectToHost)
            case "stale" where reads[name, default: 0] > 1: throw URLError(.cannotConnectToHost)
            default: break
            }
            return value
        }
    }

    init(state: String) {
        self.state = state
        let server = Server(state: state)
        self.server = server
        let settings = ConnectionSettings.preview()
        if state != "offline" {
            settings.serverURLString = "https://samples.invalid"
            settings.readKey = "sample-read"
            settings.appWriteKey = "sample-write"
        }
        self.settings = settings
        let isEmpty = state == "empty"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("log-samples-\(UUID().uuidString)")
        let workouts = WorkoutListPayload(workouts: isEmpty ? [] : Self.workouts)
        let drops = SessionDropsPayload(bundles: isEmpty ? [] : [Self.loot], fragmentSets: [])
        log = PhoneAdventureLogViewModel(
            settings: settings, cache: .history(rootURL: folder),
            request: { _, _ in try await server.answer("workouts", workouts) },
            dropsRequest: { _, _ in drops },
            openDropRequest: { _, _, _, workoutID in
                try await Task.sleep(for: .seconds(0.6))
                return OpenDropsResponse(workoutID: workoutID, items: Self.loot.items, opened: true, duplicate: false)
            }
        )
        let book = DiarySamples.review(now: Self.at(6, 10, 18))
        diaries = PhoneDiaryStore(settings: settings, initialBook: book, fetchDiaries: { _, _ in book })
        let found = Self.pets(owned: isEmpty ? [] : [.chest, .quads, .endurance])
        pets = PhonePetStore(settings: settings, skills: nil,
                             cache: .init(kind: "pets", rootURL: folder, validate: { _ in }),
                             defaults: UserDefaults(suiteName: "ironroad.log-samples") ?? .standard,
                             fetchPets: { _, _ in try await server.answer("pets", found) })
        let items = ItemLogBook.payload(counts: isEmpty ? [:] : Self.itemCounts)
        self.items = PhoneItemLogStore(settings: settings,
                                       cache: .init(kind: "item-log", rootURL: folder, validate: { _ in }),
                                       fetchItemLog: { _, _ in try await server.answer("items", items) })
    }

    func load() async {
        await log.refresh()
        // The second read is the one that fails.
        if state == "stale" {
            await log.refresh()
            await pets.refresh()
            await items.refresh()
        }
    }

    var detail: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload {
        { _, _, id in
            guard let detail = await Self.details[id] else { throw URLError(.badServerResponse) }
            return detail
        }
    }

    func lifts() -> PhoneLogLiftsViewModel {
        let server = server
        let isEmpty = state == "empty"
        let payloads = Self.lifts
        return PhoneLogLiftsViewModel(settings: settings, request: { _, _, skill in
            let payload = payloads.first { $0.skill == skill }
            return try await server.answer("lifts.\(skill.rawValue)", SkillLiftsPayload(
                skill: skill, lifts: isEmpty ? [] : payload?.lifts ?? [], tried: 0, total: 0,
                history: .init(state: .complete, workoutsCounted: 0, countedFrom: nil)))
        })
    }

    func history(of record: LiftRecordPayload) -> PadLiftHistory.Read {
        let server = server
        return {
            try await server.answer("history.\(record.key)", SkillLiftsPresentation.historyRows(.init(
                skill: record.skill, key: record.key, name: record.name, sessions: Self.sessions(of: record))))
        }
    }

    // MARK: - Workouts

    private nonisolated static func at(_ day: Int, _ month: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    /// What the exercises earned each skill, so that a skill's total is the
    /// sum of its sources.
    private nonisolated static func earned(_ exercises: [WorkoutExercisePayload]) -> [WorkoutXPAttributionPayload] {
        let shares = exercises.flatMap(\.sets).flatMap(\.attributions)
        return Skill.allCases.compactMap { skill in
            let xp = shares.filter { $0.skill == skill.rawValue }.reduce(0) { $0 + $1.xp }
            return xp > 0 ? WorkoutXPAttributionPayload(skill: skill, xp: xp) : nil
        }
    }

    private nonisolated static let loot = SessionDropBundlePayload(
        workoutID: "sample-pull-a", occurredAt: at(6, 10, 19, 5), state: .unopened,
        items: [.init(itemID: "fragment_iron_frame", quantity: 1), .init(itemID: "lamp_lesser", quantity: 1)])

    private struct Session {
        let id: String
        let title: String
        let start: Date
        let minutes: Double
        let energy: Int
        let exercises: [WorkoutExercisePayload]
        var newBests: [WorkoutNewBestPayload] = []

        private var end: Date { start.addingTimeInterval(minutes * 60) }
        private var attributions: [WorkoutXPAttributionPayload] { PadLogSamples.earned(exercises) }
        private var outcome: RecoveryEnergyXPOutcomePayload {
            let total = attributions.reduce(0) { $0 + $1.xp }
            return .init(status: .applied, preWorkoutBalance: 72, tier: .normal,
                         multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1, baseXP: total, awardedXP: total)
        }
        private var debit: RecoveryEnergyWorkoutDebit {
            .init(workoutID: id, startedAt: start, occurredAt: end, title: title, cost: energy, formulaVersion: 1)
        }

        var summary: WorkoutSummaryPayload {
            var summary = WorkoutSummaryPayload(
                id: id, title: title, startedAt: start, endedAt: end, exerciseCount: exercises.count,
                attributions: attributions, detailsAvailable: true, recoveryEnergyDebit: debit, recoveryEnergyXP: outcome)
            summary.hasNewBest = !newBests.isEmpty
            return summary
        }

        var detail: WorkoutDetailPayload {
            var detail = WorkoutDetailPayload(
                id: id, title: title, startedAt: start, endedAt: end, attributions: attributions, exercises: exercises,
                detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit, recoveryEnergyXP: outcome,
                historyAdjustments: [.init(id: "sample-adjustment-\(id)", occurredAt: end, kind: "award", xpChange: 412)])
            if !newBests.isEmpty { detail.newBests = newBests }
            return detail
        }
    }

    private typealias SetRow = (type: String, kilograms: Double, repetitions: Double, xp: Double)

    /// The exercise's XP goes to its skills in the same shares in every set.
    private nonisolated static func exercise(
        _ index: Int, _ title: String, _ templateID: String, _ shares: KeyValuePairs<Skill, Double>, _ sets: [SetRow]
    ) -> WorkoutExercisePayload {
        let whole = shares.reduce(0) { $0 + $1.value }
        return WorkoutExercisePayload(
            index: index, title: title, templateID: templateID,
            sets: sets.enumerated().map { number, set in
                WorkoutSetPayload(
                    index: number, type: set.type, weightKilograms: set.kilograms, repetitions: set.repetitions,
                    distanceMetres: nil, durationSeconds: nil, rpe: set.type == "warmup" ? nil : Double(7 + min(number, 2)),
                    attributions: shares.map { .init(skill: $0.key, xp: (set.xp * $0.value / whole).rounded()) },
                    isScored: true, message: nil)
            },
            primarySkill: shares.first?.key, isWeightAndReps: true)
    }

    private nonisolated static func three(_ kilograms: Double, _ repetitions: Double, _ xp: Double) -> [SetRow] {
        Array(repeating: ("normal", kilograms, repetitions, (xp / 3).rounded()), count: 3)
    }

    private nonisolated static let pullExercises = [
        exercise(0, "Bent Over Row (Barbell)", "55E6546F", [.back: 834, .biceps: 182, .forearms: 182],
                 [("normal", 60, 10, 11_980), ("normal", 70, 8, 11_180), ("normal", 70, 8, 11_180), ("normal", 70, 8, 11_180)]),
        exercise(1, "Lat Pulldown (Cable)", "6A6C31A5", [.back: 70, .biceps: 15, .forearms: 15],
                 [("normal", 55, 12, 9_828), ("normal", 65, 10, 9_828), ("normal", 65, 10, 9_828), ("normal", 65, 9, 9_828)]),
        exercise(2, "Seated Cable Row - Bar Grip", "F1D60854", [.back: 70, .biceps: 15, .forearms: 15], three(60, 10, 27_588)),
        exercise(3, "Bicep Curl (Dumbbell)", "37FCC2BB", [.biceps: 82, .forearms: 18], three(14, 10, 12_794)),
        exercise(4, "Hammer Curl (Dumbbell)", "7E3BC8B6", [.biceps: 82, .forearms: 18], three(14, 9, 10_387))
    ]

    private nonisolated static let pushExercises = [
        exercise(0, "Bench Press (Barbell)", "79D0BB3A", [.chest: 70, .shoulders: 15, .triceps: 15],
                 [("warmup", 40, 10, 3_205), ("normal", 75, 7, 8_049), ("normal", 75, 6, 6_895), ("normal", 75, 6, 6_895),
                  ("normal", 75, 5, 5_748)]),
        exercise(1, "Cable Fly Crossovers", "651F844C", [.chest: 100], three(15, 12, 17_780)),
        exercise(2, "Overhead Press (Barbell)", "7B8D84E8", [.shoulders: 66, .triceps: 34],
                 [("normal", 40, 8, 5_610), ("normal", 45, 5, 5_410), ("normal", 50, 3, 5_333), ("normal", 45, 5, 4_800)]),
        exercise(3, "Lateral Raise (Dumbbell)", "422B08F1", [.shoulders: 100], three(9, 14, 8_614)),
        exercise(4, "Triceps Pushdown", "93A552C6", [.triceps: 100], three(25, 12, 7_233))
    ]

    private nonisolated static let legExercises = [
        exercise(0, "Squat (Barbell)", "D04AC939", [.quads: 70, .glutes: 30], three(95, 6, 40_120)),
        exercise(1, "Romanian Deadlift (Barbell)", "2B4B7310", [.hamstrings: 50, .back: 35, .forearms: 15], three(90, 8, 44_966)),
        exercise(2, "Leg Press Horizontal (Machine)", "C7973E0E", [.quads: 60, .glutes: 40], three(180, 10, 28_330)),
        exercise(3, "Leg Extension (Machine)", "75A4F6C4", [.quads: 100], three(50, 12, 7_328)),
        exercise(4, "Lying Leg Curl (Machine)", "B8127AD1", [.hamstrings: 100], three(40, 12, 12_222)),
        exercise(5, "Standing Calf Raise (Smith)", "AA52E8D2", [.calves: 100], three(80, 14, 17_204))
    ]

    private nonisolated static let sessions = [
        Session(id: "sample-pull-a", title: "Pull A", start: at(6, 10, 18), minutes: 65, energy: 34, exercises: pullExercises),
        Session(id: "sample-push-a", title: "Push A", start: at(5, 10, 18, 10), minutes: 62, energy: 31,
                exercises: pushExercises,
                newBests: [
                    .init(key: "movement:bench press", name: "Bench Press", skill: .chest, templateID: "79D0BB3A",
                          exerciseIndex: 0, setIndex: 1, weightKilograms: 75, repetitions: 7,
                          previousEstimatedOneRepMaxKilograms: 90, estimatedOneRepMaxKilograms: 92.5),
                    .init(key: "movement:overhead press", name: "Overhead Press", skill: .shoulders, templateID: "7B8D84E8",
                          exerciseIndex: 2, setIndex: 2, weightKilograms: 50, repetitions: 3,
                          previousEstimatedOneRepMaxKilograms: 54, estimatedOneRepMaxKilograms: 55)
                ]),
        Session(id: "sample-legs-a", title: "Legs A", start: at(1, 10, 18, 5), minutes: 72, energy: 35,
                exercises: legExercises),
        Session(id: "sample-pull-a-2", title: "Pull A", start: at(29, 9, 18), minutes: 64, energy: 33, exercises: pullExercises)
    ]

    /// From Apple Health, priced by the app's own rules so that the receipt's
    /// facts, its rows and the sum behind them agree.
    private nonisolated static func outing(
        _ id: String, _ activity: ActivityType, _ start: Date, minutes: Double, metres: Double, level: Int,
        find: String? = nil
    ) -> WorkoutDetailPayload {
        let end = start.addingTimeInterval(minutes * 60)
        let record = ActivityRecord(
            recordID: id, source: .health, sourceWorkoutID: id, activity: activity, windowStart: start, windowEnd: end,
            windowIsExact: true, occurredAt: end, activeSeconds: minutes * 60, elapsedSeconds: minutes * 60,
            distanceMetres: metres, averageWatts: nil, heartRateBaseXP: nil)
        let score = try? ActivityScoring.score(record.evidence(), version: .current)
        let base = score?.skillShares ?? [:]
        let earned = base.mapValues { $0 * ScoringVersion.current.levelMultiplier(forLevel: level) }
        let credited = Skill.allCases.compactMap { skill in earned[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) } }
        let receipt = ActivityReceiptPayload(
            activityID: ActivityAwards.activityID(foundingRecordID: id), activity: activity,
            title: ActivityDisplayCopy.title(for: activity), method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance), speedFactor: score?.speedFactor,
            credited: credited, sources: [.init(source: .health, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHealth.message,
            revisions: [.init(revision: 1, cause: .initial, reason: nil, recordedAt: end)], question: nil, settled: true,
            finds: find.map { [.init(itemID: $0, quantity: 1)] } ?? [], findsSealed: false,
            measurements: ActivityMeasurementsPayload(record: record),
            basis: .workingOut(record: record, method: .performanceDistance, rules: .current, grading: .current,
                               baseXP: base, earned: earned, muscleMemory: [:], weekendMultiplier: 1, energyMultiplier: 1))
        return WorkoutDetailPayload(
            id: receipt.activityID, title: receipt.title, startedAt: start, endedAt: end, attributions: credited,
            exercises: [], detailsAvailable: false, detailMessage: nil, activity: receipt)
    }

    private nonisolated static let outings = [
        outing("sample-run", .running, at(3, 10, 9, 30), minutes: 29, metres: 5_600, level: 45),
        outing("sample-walk", .walking, at(2, 10, 12, 10), minutes: 14, metres: 1_100, level: 45),
        outing("sample-ride", .cycling, at(30, 9, 18, 20), minutes: 22, metres: 9_600, level: 45, find: "fragment_moor_palette")
    ]

    private nonisolated static let workouts: [WorkoutSummaryPayload] = (
        sessions.map(\.summary) + outings.map { outing in
            .init(id: outing.id, title: outing.title, startedAt: outing.startedAt, endedAt: outing.endedAt, exerciseCount: 0,
                  attributions: outing.attributions, detailsAvailable: false)
        }
    ).sorted { $0.endedAt > $1.endedAt }

    private nonisolated static let details: [String: WorkoutDetailPayload] = Dictionary(
        uniqueKeysWithValues: (sessions.map(\.detail) + outings).map { ($0.id, $0) })

    // MARK: - Lifts

    private nonisolated static func lift(
        _ name: String, _ skill: Skill, _ times: Int, best: Double, _ templateID: String, diary: String? = nil,
        records: [LiftStandingRecordPayload]? = nil
    ) -> LiftRecordPayload {
        let sets = Int(Double(times) * 4.025), repetitions = Int(Double(times) * 19.918)
        var variants = [LiftVariantPayload(templateID: templateID, title: name, mark: nil, sessions: times)]
        // The sample diaries name their lifts by ids of their own.
        if let diary { variants.append(.init(templateID: "sample-\(diary)", title: diary, mark: "BB", sessions: 0)) }
        let next = LiftMilestones.next(.sessions, after: times)
        return LiftRecordPayload(
            key: "movement:\(name.lowercased())", name: name, skill: skill, variants: variants, sessions: times,
            workingSets: sets, repetitions: repetitions, bestEstimatedOneRepMaxKilograms: best,
            lifetimeVolumeKilograms: Double(repetitions) * best * 0.6488, firstLoggedAt: at(14, 1, 12).addingTimeInterval(-5 * 365.25 * 86_400),
            milestones: [
                .init(unit: .repetitions, threshold: 10_000, reachedAt: at(3, 8, 19), workoutID: "sample-m4"),
                .init(unit: .sessions, threshold: 500, reachedAt: at(6, 7, 19), workoutID: "sample-m3"),
                .init(unit: .sessions, threshold: 100, reachedAt: at(10, 2, 19).addingTimeInterval(-4 * 365.25 * 86_400), workoutID: "sample-m2"),
                .init(unit: .repetitions, threshold: 1_000, reachedAt: at(8, 7, 19).addingTimeInterval(-5 * 365.25 * 86_400), workoutID: "sample-m1")
            ].filter { $0.threshold <= ($0.unit == .sessions ? times : repetitions) },
            nextMilestone: .init(unit: .sessions, threshold: next, remaining: next - times, progress: Double(times) / Double(next)),
            standingRecords: records)
    }

    /// The bench's own, as its newest entries have them.
    private nonisolated static let benchRecords = [
        LiftPageBoards.record(.oneRepMax, 92.5, (75, 7), at(5, 10, 19, 12), over: 91.8),
        LiftPageBoards.record(.heaviestWeight, 85, (85, 1), at(3, 8, 19), over: 82.5),
        LiftPageBoards.record(.mostReps, 7, (75, 7), at(5, 10, 19, 12), over: 6),
        LiftPageBoards.record(.biggestSet, 700, (50, 14), at(14, 1, 12).addingTimeInterval(-5 * 365.25 * 86_400), over: nil),
    ]

    private nonisolated static let lifts: [SkillLiftsPayload] = Dictionary(grouping: [
        lift("Bench Press", .chest, 512, best: 92.5, "79D0BB3A", diary: "Bench Press (Barbell)", records: benchRecords),
        lift("Squat", .quads, 401, best: 117, "D04AC939", diary: "Squat (Barbell)"),
        lift("Bent Over Row", .back, 356, best: 92.5, "55E6546F", diary: "Bent Over Row (Barbell)"),
        lift("Lat Pulldown", .back, 318, best: 85, "6A6C31A5"),
        lift("Romanian Deadlift", .hamstrings, 274, best: 120, "2B4B7310", diary: "Romanian Deadlift (Barbell)"),
        lift("Bicep Curl", .biceps, 241, best: 25, "37FCC2BB"),
        lift("Leg Press", .quads, 203, best: 230, "C7973E0E"),
        lift("Seated Cable Row", .back, 187, best: 82.5, "F1D60854"),
        lift("Cable Fly Crossovers", .chest, 148, best: 27.5, "651F844C"),
        lift("Overhead Press", .shoulders, 96, best: 55, "7B8D84E8", diary: "Overhead Press (Barbell)"),
        lift("Lateral Raise", .shoulders, 91, best: 15, "422B08F1"),
        lift("Triceps Pushdown", .triceps, 84, best: 40, "93A552C6"),
        lift("Lying Leg Curl", .hamstrings, 77, best: 60, "B8127AD1"),
        lift("Hammer Curl", .biceps, 64, best: 22.5, "7E3BC8B6"),
        lift("Goblet Squat", .quads, 12, best: 38, "3D0C7C75")
    ], by: \.skill).map { skill, lifts in
        SkillLiftsPayload(skill: skill, lifts: lifts, tried: lifts.count, total: lifts.count,
                          history: .init(state: .complete, workoutsCounted: 0, countedFrom: nil))
    }

    private nonisolated static func sessions(of record: LiftRecordPayload) -> [LiftSessionPayload] {
        let best = record.bestEstimatedOneRepMaxKilograms ?? 60
        return (0..<12).map { week in
            let working = ((best * (0.81 - Double(week / 2) * 0.012)) / 2.5).rounded() * 2.5
            let ended = at(5, 10, 19, 12).addingTimeInterval(-Double(week) * 7 * 86_400)
            let after = best - Double(week) * 0.4
            return LiftSessionPayload(
                workoutID: "sample-\(record.key)-\(week)", endedAt: ended,
                sets: [7, 6, 6, 5].map { .init(mark: nil, loadKind: .load, weightKilograms: working, repetitions: $0) },
                newBest: [0, 2, 6].contains(week) ? .init(
                    key: record.key, name: record.name, skill: record.skill, templateID: record.variants[0].templateID,
                    exerciseIndex: 0, setIndex: 0, weightKilograms: working, repetitions: 7,
                    previousEstimatedOneRepMaxKilograms: after - 0.7, estimatedOneRepMaxKilograms: after) : nil)
        }
    }

    // MARK: - Collections

    /// Delete asks here as it would of a server. Nothing goes from the samples' list for good.
    func deletion() -> WorkoutDeletionStore {
        WorkoutDeletionStore(settings: settings, clientProvider: { Deletions() })
    }

    private struct Deletions: WorkoutDeletionAPI {
        func deletionPreview(ofWorkout id: String) async throws -> WorkoutDeletionPayload {
            let sample = PadLogSamples.workouts.first { $0.id == id }
            return WorkoutDeletionPayload(
                workoutID: id, title: sample?.title ?? "Workout", endedAt: sample?.endedAt ?? PadLogSamples.at(12, 9, 19),
                xpBefore: 1_204_000, xpAfter: 1_167_400,
                levels: [.init(skill: "chest", before: 62, after: 61), .init(skill: "triceps", before: 55, after: 54)],
                forgedThousandths: 9_000, balanceThousandths: -4_000, items: [.init(itemID: "lamp_lesser", quantity: 2)],
                charges: [.init(itemID: "bread", quantity: 1, thousandths: 250)], pets: ["chest"],
                records: [.init(title: "Bench Press", kind: .heaviest, kilogramsBefore: 102.5, kilogramsAfter: 100)],
                achievements: 3, energySpent: 14, copies: [.hevy], stamp: "sample")
        }
        func delete(workout id: String, stamp: String) async throws -> WorkoutDeletionPayload { try await deletionPreview(ofWorkout: id) }
        func hiddenWorkouts() async throws -> HiddenWorkoutsPayload { throw PlayerDataRefusal.nothingThere }
        func deleteHiddenWorkouts(stamp: String) async throws -> HiddenWorkoutsPayload { throw PlayerDataRefusal.nothingThere }
    }

    private nonisolated static func pets(owned: Set<Skill>) -> SkillPetsPayload {
        let chances: [Skill: Double] = [.back: 0.03, .shoulders: 0.02, .forearms: 0.005, .conditioning: 0.005,
                                        .core: 0, .flexibility: 0, .prayer: 0]
        return SkillPetsPayload(pets: Skill.allCases.map { skill in
            SkillPetPayload(skill: skill.rawValue, owned: owned.contains(skill),
                            acquiredAt: owned.contains(skill) ? at(12, 9, 19) : nil,
                            sourceWorkoutID: owned.contains(skill) ? "sample-pet" : nil,
                            cumulativeProbability: chances[skill] ?? 0.01)
        }, owned: owned.count)
    }

    private nonisolated static var itemCounts: [String: Int] {
        let found = [
            "Ironbound Barbell": 1, "Stack-Pin Dirk": 1, "Braemar Hammer": 1, "Ironbound Headguard": 1, "Ironbound Harness": 1,
            "Ironbound Knee-Wraps": 1, "Knurled Gauntlets": 2, "Wayfarer's Boots": 1, "Wayfarer's Shield": 1, "Road Amulet": 1,
            "Bonus XP Potion": 3, "Lesser Lamp": 9, "Standard Lamp": 4, "Greater Lamp": 5, "Radiant Lamp": 1, "Whey Shake": 5,
            "Lump of Whey": 8, "Creatine Salts": 7, "Chest pet": 1, "Quads pet": 1, "Endurance pet": 1
        ]
        var counts = found.reduce(into: [String: Int]()) { counts, item in
            if let slot = ItemLogCatalogue.all.first(where: { $0.name == item.key }) { counts[slot.id] = item.value }
        }
        for slot in ItemLogCatalogue.all where slot.group == .monsters && !slot.hiddenUntilFound {
            if counts.count >= 25 { break }
            counts[slot.id] = 1
        }
        for slot in ItemLogCatalogue.all where slot.group == .clues { counts[slot.id] = 2 }
        return counts
    }
}
#endif
