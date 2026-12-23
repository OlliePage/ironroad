import Foundation
import Testing

@testable import IronroadCore

/// A task's half-height sheet (TestFlight AKSrT0o4n0Z_iKlVtxNlBf0). The judge
/// that ticks tasks is the referee here: whatever set or outing the sheet can
/// show is turned into evidence and judged, so the sheet can never promise a
/// tick the diary would not give.
@Suite("Diary guides", .enabled(if: ExerciseTemplatesFixture.fixturesDirectoryExists))
struct DiaryGuideTests {

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)
    private static let day: TimeInterval = 86_400

    private static func library() throws -> [DiaryLibraryTemplate] {
        try ExerciseTemplatesFixture.rows().map {
            DiaryLibraryTemplate(id: $0.id, title: $0.title, type: $0.type,
                                 primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom)
        }
    }

    private static func mass(_ kilograms: Double) -> @Sendable (Date) -> BodyMassReading? {
        { _ in BodyMassReading(kilograms: kilograms, measuredAt: nil, source: .configured) }
    }

    private static func evidence(sets: [DiarySetEvidence] = [], outings: [DiaryOutingEvidence] = [],
                                 bodyMass: Double? = 82.4) -> DiaryEvidence {
        guard let bodyMass else { return DiaryEvidence(sets: sets, healthOutings: outings, now: now) }
        return DiaryEvidence(sets: sets, healthOutings: outings, bodyMass: mass(bodyMass), now: now)
    }

    private static func set(_ template: DiaryLibraryTemplate, workout: String, daysAgo: Double, index: Int = 0,
                            exercise: Int = 0, kilograms: Double? = nil, repetitions: Double? = nil,
                            seconds: Double? = nil, type: String = "normal") -> DiarySetEvidence {
        let end = now.addingTimeInterval(-daysAgo * day)
        return DiarySetEvidence(
            workoutID: workout, startedAt: end.addingTimeInterval(-3_600), occurredAt: end, exerciseIndex: exercise,
            setIndex: index, templateID: template.id, title: template.title, templateType: template.type,
            primaryMuscleGroup: template.primaryMuscleGroup, isCustom: template.isCustom, setType: type,
            weightKilograms: kilograms, repetitions: repetitions, durationSeconds: seconds, distanceMetres: nil)
    }

    private static func outing(_ id: String, _ kind: DiaryOutingKind, daysAgo: Double, seconds: Double,
                               metres: Double? = nil, ascent: Double? = nil) -> DiaryOutingEvidence {
        let start = now.addingTimeInterval(-daysAgo * day)
        return DiaryOutingEvidence(id: id, source: .health, kind: kind, startedAt: start,
                                   endedAt: start.addingTimeInterval(seconds), durationSeconds: seconds,
                                   distanceMetres: metres, ascentMetres: ascent)
    }

    private static func guides(_ tasks: [DiaryTask], _ evidence: DiaryEvidence,
                               library: [DiaryLibraryTemplate]) -> [String: DiaryGuidePayload] {
        DiaryGuides.guides(tasks: tasks, standings: DiaryJudge.evaluate(evidence, tasks: tasks),
                           evidence: evidence, library: library)
    }

    private static func lifts(_ matcher: DiaryLiftMatcher, _ library: [DiaryLibraryTemplate]) -> [DiaryLibraryTemplate] {
        library.filter {
            matcher.matches(title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup,
                            isCustom: $0.isCustom, templateID: $0.id)
        }
    }

    private static func value(_ example: DiaryExample, _ unit: DiaryExample.Unit) -> Double? {
        example.numbers.first { $0.unit == unit.rawValue }?.value
    }

    /// The evidence of a player who did exactly what the sheet shows.
    private static func proof(_ guide: DiaryGuidePayload, _ requirement: DiaryRequirement,
                              library: [DiaryLibraryTemplate]) throws -> (sets: [DiarySetEvidence], outings: [DiaryOutingEvidence]) {
        func template(_ exercise: String?) throws -> DiaryLibraryTemplate {
            let title = try #require(exercise)
            return try #require(library.first { $0.title == title })
        }
        func kind(_ kinds: Set<DiaryOutingKind>) throws -> DiaryOutingKind {
            try #require(DiaryOutingKind.allCases.first(where: kinds.contains))
        }

        switch requirement {
        case .logLift(let matcher):
            let done = try template(guide.exercises.first)
            return ([set(done, workout: "proof", daysAgo: 1, kilograms: matcher.types == ["duration"] ? nil : 20,
                         repetitions: 5, seconds: 10)], [])
        case .distinctLifts:
            return (try guide.exercises.enumerated().map {
                set(try template($1), workout: "proof", daysAgo: 1, exercise: $0, kilograms: 20, repetitions: 5, seconds: 30)
            }, [])
        case .logOuting(let kinds):
            return ([], [outing("proof", try kind(kinds), daysAgo: 1, seconds: 600)])
        case .logEachOuting(let groups):
            return ([], try groups.enumerated().map { outing("proof-\($0)", try kind($1), daysAgo: Double($0 + 1), seconds: 600) })
        default: break
        }

        let example = try #require(guide.example)
        let kilograms = value(example, .kilograms) ?? value(example, .addedKilograms)
        let repetitions = value(example, .repetitions)
        let sets = Int(value(example, .sets) ?? 1)
        let times = Int(value(example, .outings) ?? value(example, .sittings) ?? 1)
        let metres = value(example, .metres) ?? value(example, .kilometres)

        switch requirement {
        case .estimatedTotal(let matchers, _):
            let weights = example.numbers.filter { $0.unit == DiaryExample.Unit.kilograms.rawValue }
            try #require(weights.count == matchers.count)
            return (try zip(matchers, weights).enumerated().map { index, pair in
                let done = try #require(library.first { pair.0.matches(
                    title: $0.title, type: $0.type, primaryMuscleGroup: $0.primaryMuscleGroup,
                    isCustom: $0.isCustom, templateID: $0.id) })
                return set(done, workout: "proof-\(index)", daysAgo: Double(index + 1),
                           kilograms: pair.1.value, repetitions: repetitions)
            }, [])
        case .outingDistance(let kinds, _), .totalDistance(let kinds, _):
            let metres = try #require(metres)
            return ([], try (0..<times).map {
                outing("proof-\($0)", try kind(kinds), daysAgo: Double($0 + 1), seconds: metres / 2, metres: metres)
            })
        case .outingPace(let kinds, _, _):
            return ([], [outing("proof", try kind(kinds), daysAgo: 1,
                                seconds: try #require(value(example, .clock)), metres: metres)])
        case .outingDuration(let kinds, _), .totalDuration(let kinds, _):
            let minutes = try #require(value(example, .minutes))
            return ([], try (0..<times).map {
                outing("proof-\($0)", try kind(kinds), daysAgo: Double($0 + 1), seconds: minutes * 60)
            })
        case .outingAscent(let kinds, _), .totalAscent(let kinds, _):
            let climbed = try #require(value(example, .metresClimbed))
            return ([], try (0..<times).map {
                outing("proof-\($0)", try kind(kinds), daysAgo: Double($0 + 1), seconds: 7_200, ascent: climbed)
            })
        case .ascentWithin(let kinds, _, let window):
            let climbed = try #require(value(example, .metresClimbed))
            let gap = window / Double(times) / day
            return ([], try (0..<times).map {
                outing("proof-\($0)", try kind(kinds), daysAgo: 3 - Double($0) * gap, seconds: window / Double(times) * 0.9,
                       ascent: climbed)
            })
        case .weeksInARow(let kinds, _, _):
            let minutes = try #require(value(example, .minutes))
            let weeks = Int(try #require(value(example, .weeks)))
            return ([], try (0..<weeks).map {
                outing("proof-\($0)", try kind(kinds), daysAgo: Double($0 * 7 + 1), seconds: minutes * 60)
            })
        default:
            let done = try template(guide.exercises.first)
            return ((0..<sets).map {
                set(done, workout: "proof", daysAgo: 1, index: $0, kilograms: kilograms, repetitions: repetitions,
                    seconds: value(example, .seconds))
            }, [])
        }
    }

    /// The same evidence under other names, some weeks earlier.
    private static func earlier(_ proof: (sets: [DiarySetEvidence], outings: [DiaryOutingEvidence]), weeks: Double)
        -> (sets: [DiarySetEvidence], outings: [DiaryOutingEvidence]) {
        let shift = -weeks * 7 * day
        return (proof.sets.map {
            DiarySetEvidence(
                workoutID: "earlier-\($0.workoutID)", startedAt: $0.startedAt?.addingTimeInterval(shift),
                occurredAt: $0.occurredAt.addingTimeInterval(shift), exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                templateID: $0.templateID, title: $0.title, templateType: $0.templateType,
                primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom, setType: $0.setType,
                weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, durationSeconds: $0.durationSeconds,
                distanceMetres: $0.distanceMetres)
        }, proof.outings.map {
            DiaryOutingEvidence(
                id: "earlier-\($0.id)", source: $0.source, kind: $0.kind, startedAt: $0.startedAt.addingTimeInterval(shift),
                endedAt: $0.endedAt.addingTimeInterval(shift), durationSeconds: $0.durationSeconds,
                distanceMetres: $0.distanceMetres, ascentMetres: $0.ascentMetres)
        })
    }

    private static func ticks(_ guide: DiaryGuidePayload, _ task: DiaryTask, bodyMass: Double,
                              library: [DiaryLibraryTemplate]) throws -> Bool {
        let proof = try proof(guide, task.requirement, library: library)
        let evidence = evidence(sets: proof.sets, outings: proof.outings, bodyMass: bodyMass)
        return DiaryJudge.evaluate(evidence, tasks: [task])[0].completion != nil
    }

    // MARK: - The promise

    @Test("Doing exactly what a task's sheet opens on ticks that task, for every task in the diaries")
    func everyTaskOpensOnSomethingThatTicksIt() throws {
        let library = try Self.library()
        let tasks = DiaryCatalogue.builtIn.tasks
        let guides = Self.guides(tasks, Self.evidence(), library: library)
        #expect(guides.count == tasks.count)
        for task in tasks {
            guard let guide = guides[task.id] else { continue }
            #expect(try Self.ticks(guide, task, bodyMass: 82.4, library: library), "\(task.id)")
        }
    }

    /// An untick takes the evidence away from that one task, so what its
    /// sheet shows next has to be enough without the set that was refused.
    @Test("After an untick, doing what the sheet then shows ticks the task again, for every task")
    func untickedTasksAskForSomethingNew() throws {
        let library = try Self.library()
        for task in DiaryCatalogue.builtIn.tasks {
            let opening = try #require(Self.guides([task], Self.evidence(), library: library)[task.id])
            // Clear of the longest run of weeks: a session at the very time of
            // a refused one is a copy of it, and is refused with it.
            let done = Self.earlier(try Self.proof(opening, task.requirement, library: library), weeks: 60)
            let refused = Self.evidence(sets: done.sets, outings: done.outings)
            let completion = try #require(DiaryJudge.evaluate(refused, tasks: [task])[0].completion, "\(task.id)")
            let strikes = [task.id: completion.linkedRefs]

            let guide = try #require(DiaryGuides.guides(
                tasks: [task], standings: DiaryJudge.evaluate(refused, tasks: [task], strikes: strikes),
                evidence: refused, library: library)[task.id], "\(task.id) shows nothing")
            let again = try Self.proof(guide, task.requirement, library: library)
            let evidence = Self.evidence(sets: done.sets + again.sets, outings: done.outings + again.outings)
            #expect(DiaryJudge.evaluate(evidence, tasks: [task], strikes: strikes)[0].completion != nil,
                    "\(task.id): \(guide.example?.sentence ?? guide.exercises.joined(separator: ", "))")
        }
    }

    /// SplitMix64, so a failing walk can be walked again.
    private struct Dice {
        var state: UInt64
        mutating func roll(_ sides: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(sides))
        }
    }

    @Test("Wherever the player steps the numbers, the sheet still shows something that ticks the task")
    func everyStepStillTicks() throws {
        let library = try Self.library()
        let tasks = DiaryCatalogue.builtIn.tasks
        let guides = Self.guides(tasks, Self.evidence(bodyMass: 79.3), library: library)
        var stepped = 0
        for (seed, task) in tasks.enumerated() {
            guard let guide = guides[task.id], var example = guide.example else { continue }
            var dice = Dice(state: UInt64(seed))
            // Lifetime totals judge thousands of sets each time; the rest one or two.
            let steps = example.rule == DiaryExample.Rule.product.rawValue ? 12 : 40
            for step in 0..<steps {
                let index = dice.roll(example.numbers.count)
                guard let next = example.stepped(index, dice.roll(2) == 0 ? .up : .down) else { continue }
                #expect(next != example, "\(task.id) step \(step) changed nothing")
                example = next
                stepped += 1
                let shown = DiaryGuidePayload(example: example, note: nil, exercises: guide.exercises)
                #expect(try Self.ticks(shown, task, bodyMass: 79.3, library: library),
                        "\(task.id) step \(step): \(example.sentence)")
            }
        }
        #expect(stepped > 1_000)
    }

    @Test("A weight task opens on the lightest 2.5 kg step that ticks it, at any body weight")
    func opensOnTheLightestThatTicks() throws {
        let library = try Self.library()
        let tasks = DiaryCatalogue.builtIn.tasks.filter {
            switch $0.requirement {
            case .loadForRepetitions, .addedLoadForRepetitions, .estimatedMax, .estimatedMaxWithRepLimit: true
            default: false
            }
        }
        #expect(tasks.count == 33)
        for bodyMass in stride(from: 52.0, through: 131, by: 3.7) + [60, 80, 100] {
            let guides = Self.guides(tasks, Self.evidence(bodyMass: bodyMass), library: library)
            for task in tasks {
                let guide = try #require(guides[task.id])
                let example = try #require(guide.example)
                let weight = example.numbers[0]
                #expect(weight.value.truncatingRemainder(dividingBy: 2.5) == 0, "\(task.id) \(weight.value)")
                #expect(try Self.ticks(guide, task, bodyMass: bodyMass, library: library), "\(task.id) at \(bodyMass)")
                #expect(example.stepped(0, .down) == nil, "\(task.id) at \(bodyMass)")
                guard weight.value > 2.5 else { continue }
                let lighter = DiaryExample(
                    rule: .each, target: 0, numbers: [DiaryExample.Number(
                        unit: try #require(DiaryExample.Unit(rawValue: weight.unit)), value: weight.value - 2.5,
                        step: 2.5, minimum: 0, maximum: 1_000)] + example.numbers.dropFirst())
                let shown = DiaryGuidePayload(example: lighter, note: nil, exercises: guide.exercises)
                #expect(try !Self.ticks(shown, task, bodyMass: bodyMass, library: library),
                        "\(task.id) at \(bodyMass): \(weight.value - 2.5) kg would have done")
            }
        }
    }

    // MARK: - Trading one number for another

    private func bench125() throws -> DiaryTask { try #require(DiaryCatalogue.builtIn.task("barbell.hard.bench-125pc")) }

    @Test("More repetitions need less weight, between two and twelve")
    func repetitionsTradeAgainstWeight() throws {
        let library = try Self.library()
        let task = try bench125()
        var example = try #require(Self.guides([task], Self.evidence(bodyMass: 80), library: library)[task.id]?.example)
        // 1.25 × 80 kg is an estimated 100 kg: 87.5 kg × 5 is 102.1, and 85 kg × 5 is 99.2.
        #expect(Self.value(example, .kilograms) == 87.5)
        #expect(Self.value(example, .repetitions) == 5)
        while let more = example.stepped(1, .up) { example = more }
        #expect(Self.value(example, .repetitions) == 12)
        #expect(Self.value(example, .kilograms) == 72.5)
        while let fewer = example.stepped(1, .down) { example = fewer }
        #expect(Self.value(example, .repetitions) == 2)
        #expect(Self.value(example, .kilograms) == 95)
    }

    @Test("A standard with its own repetition limit stops there")
    func standardStopsAtItsLimit() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.medium.standard-bench-100pc"))
        var example = try #require(Self.guides([task], Self.evidence(bodyMass: 80), library: library)[task.id]?.example)
        while let more = example.stepped(1, .up) { example = more }
        #expect(Self.value(example, .repetitions) == 10)
    }

    @Test("A weight moved total works out the sets for a weight, and the weight for a number of sets")
    func volumeTradesSetsAgainstWeight() throws {
        let library = try Self.library()
        let bench = try #require(library.first { $0.title == "Bench Press (Barbell)" })
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.easy.sitting-5000kg"))
        let evidence = Self.evidence(sets: [
            Self.set(bench, workout: "older", daysAgo: 9, kilograms: 40, repetitions: 12),
            Self.set(bench, workout: "latest", daysAgo: 2, index: 0, kilograms: 20, repetitions: 10, type: "warmup"),
            Self.set(bench, workout: "latest", daysAgo: 2, index: 1, kilograms: 60, repetitions: 10)
        ])
        let start = try #require(Self.guides([task], evidence, library: library)[task.id]?.example)
        // The player's own last working set, not a warm-up: 5,000 ÷ 600 is 8.3.
        #expect(start.numbers.map(\.value) == [60, 10, 9])
        #expect(start.stepped(0, .up)?.numbers.map(\.value) == [62.5, 10, 8])
        #expect(start.stepped(1, .down)?.numbers.map(\.value) == [60, 9, 10])
        #expect(start.stepped(2, .down)?.numbers.map(\.value) == [62.5, 10, 8])
    }

    @Test("A lifetime total counts what is left, not the whole target")
    func lifetimeTotalsCountWhatIsLeft() throws {
        let library = try Self.library()
        let squat = try #require(library.first { $0.title == "Squat (Barbell)" })
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.medium.volume-100000kg"))
        // 100 kg × 10 for 60 sets is 60,000 kg.
        let done = (0..<60).map { Self.set(squat, workout: "w\($0 / 10)", daysAgo: 20, index: $0 % 10, kilograms: 100, repetitions: 10) }
        let guide = try #require(Self.guides([task], Self.evidence(sets: done), library: library)[task.id])
        #expect(guide.example?.numbers.map(\.value) == [100, 10, 40])
        #expect(guide.note?.contains("40,000 kg to go") == true)
        let proof = try Self.proof(guide, task.requirement, library: library)
        #expect(DiaryJudge.evaluate(Self.evidence(sets: done + proof.sets), tasks: [task])[0].completion != nil)
        #expect(DiaryJudge.evaluate(Self.evidence(sets: done + proof.sets.dropLast()), tasks: [task])[0].completion == nil)
    }

    @Test("A longer run is allowed the same pace, and a faster one still counts")
    func paceScalesWithDistance() throws {
        let task = try #require(DiaryCatalogue.builtIn.task("road.hard.5km-25min"))
        let start = try #require(Self.guides([task], Self.evidence(), library: [])[task.id]?.example)
        #expect(start.numbers.map(\.value) == [5_000, 1_500])
        #expect(start.stepped(0, .down) == nil)
        #expect(start.stepped(1, .up) == nil)
        #expect(start.stepped(0, .up)?.numbers.map(\.value) == [5_500, 1_650])
        #expect(start.stepped(1, .down)?.numbers.map(\.value) == [5_000, 1_485])
        #expect(start.stepped(1, .down)?.stepped(0, .up)?.numbers.map(\.value) == [5_500, 1_650])
    }

    @Test("A ride's clock steps down to the fastest ride the judge accepts, not the fastest run",
          arguments: ["cycling.easy.20km-1h", "cycling.elite.40km-1h05"])
    func rideClockGoesAsFastAsARide(id: String) throws {
        let task = try #require(DiaryCatalogue.builtIn.task(id))
        let example = try #require(Self.guides([task], Self.evidence(), library: [])[id]?.example)
        let distance = try #require(example.numbers.first), clock = try #require(example.numbers.last)
        let fastest = clock.minimum
        #expect(distance.value / fastest > DiaryRules.default.maximumOnFootMetresPerSecond)
        for (seconds, counts) in [(fastest, true), (fastest - 1, false)] {
            let ride = Self.outing("ride", .cycling, daysAgo: 1, seconds: seconds, metres: distance.value)
            let standing = DiaryJudge.evaluate(Self.evidence(outings: [ride]), tasks: [task])[0]
            #expect((standing.completion != nil) == counts, "\(seconds) seconds")
        }
    }

    @Test("A ride marked as indoor lends a sheet no distance, whichever copy of it holds one")
    func indoorRideLendsNoDistance() throws {
        let task = try #require(DiaryCatalogue.builtIn.task("cycling.easy.total-100km"))
        func opensOn(_ outings: [DiaryOutingEvidence]) throws -> Double {
            let example = try #require(Self.guides([task], Self.evidence(outings: outings), library: [])[task.id]?.example)
            return try #require(Self.value(example, .kilometres))
        }
        let unmarked = Self.outing("bike", .cycling, daysAgo: 1, seconds: 3_600, metres: 27_000)
        let marked = Self.outing("watch", .indoorCycling, daysAgo: 1, seconds: 3_600)
        #expect(try opensOn([unmarked]) == 27_000)
        #expect(try opensOn([unmarked, marked]) == opensOn([]))
        // The sheet must not promise that an indoor ride counts.
        #expect(Self.guides([task], Self.evidence(), library: [])[task.id]?.note == "100 km to go. Outdoor rides all count.")
    }

    @Test("Three lifts that add up still add up when one is stepped")
    func totalKeepsAddingUp() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.medium.total-400pc"))
        let start = try #require(Self.guides([task], Self.evidence(bodyMass: 80), library: library)[task.id]?.example)
        #expect(start.numbers.map(\.name) == ["Squat", "Bench press", "Deadlift", nil])
        let lessSquat = try #require(start.stepped(0, .down))
        #expect(lessSquat.numbers[0].value == start.numbers[0].value - 2.5)
        #expect(lessSquat.numbers[1].value == start.numbers[1].value)
        #expect(lessSquat.numbers[2].value > start.numbers[2].value)
    }

    /// Squat, bench press and deadlift at 1.46, 1.17 and 0.88 × body weight.
    @Test("With all three lifts on record, a total keeps the player's own proportions")
    func totalKeepsThePlayersProportions() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.medium.total-400pc"))
        let done = [("Squat (Barbell)", 100.0), ("Bench Press (Barbell)", 80), ("Deadlift (Barbell)", 60)]
        let sets = try done.enumerated().map { index, lift in
            Self.set(try #require(library.first { $0.title == lift.0 }), workout: "a", daysAgo: 3, exercise: index,
                     kilograms: lift.1, repetitions: 5)
        }
        let example = Self.guides([task], Self.evidence(sets: sets, bodyMass: 80), library: library)[task.id]?.example
        #expect(example?.sentence == "Squat 115 kg, bench press 92.5 kg and deadlift 67.5 kg, each × 5")
    }

    @Test("A number is said to move exactly when it can be stepped, for every number a sheet opens on")
    func fixedNumbersDoNotMove() throws {
        let library = try Self.library()
        let guides = Self.guides(DiaryCatalogue.builtIn.tasks, Self.evidence(), library: library)
        var fixed = 0
        for (id, guide) in guides {
            guard let example = guide.example else { continue }
            for (index, number) in example.numbers.enumerated() {
                let steps = DiaryExample.Direction.allCases.contains { example.stepped(index, $0) != nil }
                #expect(number.moves == steps, "\(id): \(number.figure) \(number.unitWord)")
                fixed += number.moves ? 0 : 1
            }
        }
        #expect(fixed > 0)
    }

    // MARK: - What counts

    /// Every set of one Hevy workout carries that workout's end time, so the
    /// date alone cannot say whose weight belongs under the name shown.
    @Test("The weight and repetitions shown are the named exercise's own, whatever else was done beside it")
    func exampleIsTheNamedExercisesOwn() throws {
        let library = try Self.library()
        let tasks = DiaryCatalogue.builtIn.tasks.filter {
            switch $0.requirement {
            case .volumeInSitting, .lifetimeVolume, .lifetimeRepetitions: true
            default: false
            }
        }
        #expect(!tasks.isEmpty)
        for task in tasks {
            let matcher = try #require(task.requirement.liftMatchers.first)
            let done = Array(Self.lifts(matcher, library).prefix(4))
            try #require(done.count > 1, "\(task.id)")
            for order in [done, done.reversed()] {
                let sets = order.enumerated().map { index, lift in
                    Self.set(lift, workout: "a", daysAgo: 1, exercise: index,
                             kilograms: lift.type == "weight_reps" ? Double(20 + index * 5) : nil, repetitions: Double(5 + index))
                }
                let guide = try #require(Self.guides([task], Self.evidence(sets: sets), library: library)[task.id])
                let example = try #require(guide.example)
                let own = try #require(sets.first { $0.title == guide.exercises.first })
                #expect(Self.value(example, .kilograms) == own.weightKilograms, "\(task.id): \(own.title)")
                #expect(Self.value(example, .repetitions) == own.repetitions, "\(task.id): \(own.title)")
            }
        }
    }

    @Test("A named exercise with no weight on record opens on the opening numbers, never on another's")
    func namedExerciseWithoutAWeight() throws {
        let library = try Self.library()
        func set(_ title: String, _ workout: String, daysAgo: Double, exercise: Int = 0, kilograms: Double? = nil,
                 repetitions: Double) throws -> DiarySetEvidence {
            Self.set(try #require(library.first { $0.title == title }), workout: workout, daysAgo: daysAgo,
                     exercise: exercise, kilograms: kilograms, repetitions: repetitions)
        }
        func numbers(_ id: String, _ sets: [DiarySetEvidence]) throws -> [Double]? {
            let task = try #require(DiaryCatalogue.builtIn.task(id))
            return Self.guides([task], Self.evidence(sets: sets), library: library)[id]?.example?.numbers.map(\.value)
        }
        let latest = [
            try set("Bench Press (Barbell)", "latest", daysAgo: 1, repetitions: 6),
            try set("Squat (Barbell)", "latest", daysAgo: 1, exercise: 1, kilograms: 140, repetitions: 5)
        ]
        #expect(try numbers("barbell.easy.sitting-5000kg", latest) == [40, 10, 13])
        // An earlier set of its own is still its own.
        let earlier = try set("Bench Press (Barbell)", "earlier", daysAgo: 8, kilograms: 70, repetitions: 8)
        #expect(try numbers("barbell.easy.sitting-5000kg", latest + [earlier]) == [70, 8, 9])
        let row = try set("Dumbbell Row", "latest", daysAgo: 1, repetitions: 8)
        #expect(try numbers("dumbbell.medium.volume-50000kg", [row]) == [20, 10, 250])
    }

    @Test("A player with nothing on record is shown a plain lift first, then the rest by name")
    func newPlayersStartOnAPlainLift() throws {
        let library = try Self.library()
        let guides = Self.guides(DiaryCatalogue.builtIn.tasks, Self.evidence(), library: library)
        for (id, first) in [
            ("barbell.easy.five-lifts", "Bench Press (Barbell)"), ("barbell.easy.sitting-5000kg", "Bench Press (Barbell)"),
            ("calisthenics.easy.push-ups-10", "Push Up"), ("calisthenics.easy.five-movements", "Push Up"),
            ("dumbbell.easy.shoulder-press-20pc-x8", "Shoulder Press (Dumbbell)"),
            ("dumbbell.medium.volume-50000kg", "Shoulder Press (Dumbbell)"),
            ("dumbbell.easy.row", "Dumbbell Row"), ("dumbbell.easy.one-side", "Dumbbell Row")
        ] {
            let guide = try #require(guides[id], "\(id)")
            #expect(guide.exercises.first == first, "\(id): \(guide.exercises)")
        }
        let variants = try #require(guides["calisthenics.easy.push-ups-10"]).exercises.dropFirst()
        #expect(!variants.isEmpty)
        #expect(Array(variants) == variants.sorted())
    }

    @Test("A plain lift goes ahead of the ones the player has never done, not ahead of the player's own")
    func ownExercisesComeBeforePlainOnes() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("dumbbell.medium.volume-50000kg"))
        let own = ["Arnold Press (Dumbbell)", "Shoulder Press (Dumbbell)"]
        let sets = try own.enumerated().map { index, title in
            Self.set(try #require(library.first { $0.title == title }), workout: "a", daysAgo: 1, exercise: index,
                     kilograms: 15, repetitions: 8)
        }
        let guide = try #require(Self.guides([task], Self.evidence(sets: sets), library: library)[task.id])
        #expect(Array(guide.exercises.prefix(4)) == own + ["Dumbbell Row", "Bench Press (Dumbbell)"])
    }

    @Test("The player's own exercises come first, most recent first, then the rest by name, up to a limit")
    func ownExercisesComeFirst() throws {
        let library = try Self.library()
        func template(_ title: String) throws -> DiaryLibraryTemplate { try #require(library.first { $0.title == title }) }
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.medium.volume-100000kg"))
        let evidence = Self.evidence(sets: [
            Self.set(try template("Squat (Barbell)"), workout: "a", daysAgo: 9, kilograms: 100, repetitions: 5),
            Self.set(try template("Bench Press (Barbell)"), workout: "b", daysAgo: 3, kilograms: 80, repetitions: 5),
            Self.set(try template("Bench Press (Dumbbell)"), workout: "b", daysAgo: 3, exercise: 1, kilograms: 30, repetitions: 5)
        ])
        let guide = try #require(Self.guides([task], evidence, library: library)[task.id])
        #expect(guide.exercises.prefix(2) == ["Bench Press (Barbell)", "Squat (Barbell)"])
        #expect(guide.exercises.count == DiaryGuides.maximumExercises)
        let rest = Array(guide.exercises.dropFirst(2))
        #expect(rest == rest.sorted())
        let matching = library.filter { template in
            guard case .lifetimeVolume(let matcher, _) = task.requirement else { return false }
            return matcher.matches(title: template.title, type: template.type, primaryMuscleGroup: template.primaryMuscleGroup,
                                   isCustom: template.isCustom, templateID: template.id)
        }
        #expect(guide.moreExercises == matching.count - DiaryGuides.maximumExercises)
    }

    @Test("A different-lifts task lists only lifts not yet counted, and says how many are left")
    func distinctLiftsLeaveOutTheCounted() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.easy.five-lifts"))
        let squat = try #require(library.first { $0.title == "Squat (Barbell)" })
        let guide = try #require(Self.guides([task], Self.evidence(sets: [
            Self.set(squat, workout: "a", daysAgo: 9, kilograms: 100, repetitions: 5)
        ]), library: library)[task.id])
        #expect(guide.example == nil)
        #expect(!guide.exercises.isEmpty)
        #expect(guide.exercises.allSatisfy { LiftMovement.parse(title: $0, templateType: "weight_reps").name != "Squat" })
        #expect(guide.note?.contains("4 more") == true)
    }

    /// The judge counts lifts, so a barbell and a dumbbell split squat are one.
    @Test("A different-lifts task names each lift once: the first ones are enough, and the rest are counted as lifts")
    func distinctLiftsAreNamedOnce() throws {
        let library = try Self.library()
        var checked = 0
        for task in DiaryCatalogue.builtIn.tasks {
            guard case .distinctLifts(let matcher, let count) = task.requirement else { continue }
            checked += 1
            let logged = Self.set(try #require(Self.lifts(matcher, library).first), workout: "a", daysAgo: 9, repetitions: 5)
            for done in [[], [logged]] {
                let guide = try #require(Self.guides([task], Self.evidence(sets: done), library: library)[task.id])
                let first = DiaryGuidePayload(example: nil, note: nil, exercises: Array(guide.exercises.prefix(count - done.count)))
                let proof = try Self.proof(first, task.requirement, library: library)
                let evidence = Self.evidence(sets: done + proof.sets)
                #expect(DiaryJudge.evaluate(evidence, tasks: [task])[0].completion != nil, "\(task.id): \(first.exercises)")
            }

            // The judge's own count of every lift there is, asked for more than that.
            let all = DiaryTask("test.every-lift", task.diary, task.tier, task.text, .distinctLifts(matcher, count: library.count + 1))
            let sets = Self.lifts(matcher, library).map { Self.set($0, workout: "a", daysAgo: 1, repetitions: 5) }
            let lifts = DiaryJudge.evaluate(Self.evidence(sets: sets), tasks: [all])[0].progress?.countedIdentities?.count
            let guide = try #require(Self.guides([task], Self.evidence(), library: library)[task.id])
            #expect(guide.exercises.count + guide.moreExercises == lifts, "\(task.id)")
        }
        #expect(checked > 0)
    }

    @Test("Where a lift comes in two versions, a different-lifts task names the player's own")
    func distinctLiftsNameThePlayersVersion() throws {
        let library = try Self.library()
        let task = try #require(DiaryCatalogue.builtIn.task("dumbbell.medium.four-one-side"))
        let own = ["Bulgarian Split Squat (Dumbbell)", "Curtsy Lunge (Dumbbell)", "Dumbbell Row", "Dumbbell Step Up"]
        let sets = try own.enumerated().map { index, title in
            Self.set(try #require(library.first { $0.title == title }), workout: "a", daysAgo: 1, exercise: index,
                     kilograms: 20, repetitions: 8)
        }
        // Unticked, so all four are wanted again.
        let evidence = Self.evidence(sets: sets)
        let standings = DiaryJudge.evaluate(evidence, tasks: [task], strikes: [task.id: ["a"]])
        let guide = try #require(DiaryGuides.guides(tasks: [task], standings: standings, evidence: evidence,
                                                    library: library)[task.id])
        #expect(Array(guide.exercises.prefix(4)) == own)
        #expect(!guide.exercises.contains("Bulgarian Split Squat (Barbell)"))
    }

    /// The strength standards are judged on the strict barbell lift only.
    @Test("A barbell standard lists barbell lifts only, even when the player's latest set was another kind")
    func standardsListBarbellLiftsOnly() throws {
        let library = try Self.library()
        func template(_ title: String) throws -> DiaryLibraryTemplate { try #require(library.first { $0.title == title }) }
        let evidence = Self.evidence(sets: [
            Self.set(try template("Bench Press (Dumbbell)"), workout: "a", daysAgo: 1, kilograms: 40, repetitions: 5),
            Self.set(try template("Bench Press (Barbell)"), workout: "b", daysAgo: 30, kilograms: 60, repetitions: 5)
        ])
        for (id, first) in [("barbell.medium.standard-bench-100pc", "Bench Press (Barbell)"),
                            ("barbell.medium.standard-squat-150pc", "Squat (Barbell)"),
                            ("barbell.hard.standard-deadlift-200pc", "Deadlift (Barbell)"),
                            ("barbell.elite.standard-overhead-100pc", "Overhead Press (Barbell)")] {
            let task = try #require(DiaryCatalogue.builtIn.task(id))
            let guide = try #require(Self.guides([task], evidence, library: library)[id])
            #expect(guide.exercises.first == first, "\(id): \(guide.exercises)")
            #expect(guide.exercises.allSatisfy { $0.contains("Barbell") }, "\(id): \(guide.exercises)")
        }
    }

    @Test("With no body weight on record, a body-weight task says so instead of guessing a weight")
    func noBodyWeight() throws {
        let library = try Self.library()
        let task = try bench125()
        let guide = try #require(Self.guides([task], Self.evidence(bodyMass: nil), library: library)[task.id])
        #expect(guide.example == nil)
        #expect(guide.note == "Add your body weight in Settings to count this")
        #expect(guide.exercises.contains("Bench Press (Barbell)"))
    }

    @Test("A body weight too old to count is treated as none")
    func staleBodyWeight() throws {
        let library = try Self.library()
        let task = try bench125()
        func guide(daysOld: Double) throws -> DiaryGuidePayload {
            let evidence = DiaryEvidence(sets: [], bodyMass: { _ in
                BodyMassReading(kilograms: 80, measuredAt: Self.now.addingTimeInterval(-daysOld * Self.day), source: .measured)
            }, now: Self.now)
            return try #require(Self.guides([task], evidence, library: library)[task.id])
        }
        #expect(try guide(daysOld: 13).example != nil)
        #expect(try guide(daysOld: 15).example == nil)
    }

    @Test("A ticked task has no guide")
    func tickedTaskHasNone() throws {
        let library = try Self.library()
        let bench = try #require(library.first { $0.title == "Bench Press (Barbell)" })
        let task = try #require(DiaryCatalogue.builtIn.task("barbell.easy.bench-press"))
        let done = Self.evidence(sets: [Self.set(bench, workout: "a", daysAgo: 1, kilograms: 60, repetitions: 5)])
        #expect(Self.guides([task], done, library: library).isEmpty)
        #expect(Self.guides([task], Self.evidence(), library: library)[task.id] != nil)
    }

    // MARK: - Words

    @Test("The example reads as a sentence")
    func sentences() throws {
        let library = try Self.library()
        func sentence(_ id: String) throws -> String {
            let task = try #require(DiaryCatalogue.builtIn.task(id))
            return try #require(Self.guides([task], Self.evidence(bodyMass: 80), library: library)[id]?.example).sentence
        }
        #expect(try sentence("barbell.hard.bench-125pc") == "87.5 kg × 5 in one set")
        #expect(try sentence("calisthenics.hard.weighted-pull-25pc-x5") == "20 kg added × 5 in one set")
        #expect(try sentence("calisthenics.easy.push-ups-10") == "10 reps in one set")
        #expect(try sentence("calisthenics.hard.pull-ups-1000") == "100 sets of 10")
        #expect(try sentence("core.easy.plank-60s") == "60 seconds in one set")
        #expect(try sentence("barbell.easy.sitting-5000kg") == "13 sets of 40 kg × 10")
        // One dumbbell, lighter than a loaded bar.
        #expect(try sentence("dumbbell.medium.volume-50000kg") == "250 sets of 20 kg × 10")
        #expect(try sentence("barbell.medium.total-400pc") == "Squat 92.5 kg, bench press 67.5 kg and deadlift 115 kg, each × 5")
        #expect(try sentence("road.medium.run-10km") == "10 km in one outing")
        #expect(try sentence("water.easy.swim-400m") == "400 m in one outing")
        #expect(try sentence("road.hard.5km-25min") == "5 km in 25:00")
        #expect(try sentence("road.easy.total-25km") == "5 outings of 5 km")
        #expect(try sentence("hills.easy.climb-300m") == "300 m climbed in one outing")
        #expect(try sentence("mobility.easy.ten-minutes") == "10 minutes in one sitting")
        #expect(try sentence("mobility.easy.two-hours") == "4 sittings of 30 minutes")
        #expect(try sentence("mobility.easy.two-weeks") == "10 minutes in each of 2 weeks in a row")
    }

    @Test("Each number reads on its own, with what it counts and how far one press moves it")
    func stepperWords() throws {
        func words(_ unit: DiaryExample.Unit, _ value: Double, step: Double) -> [String] {
            let number = DiaryExample.Number(unit: unit, value: value, step: step, minimum: 1, maximum: 100_000)
            return [number.figure, number.unitWord, number.stepWord]
        }
        #expect(words(.kilograms, 1_102.5, step: 2.5) == ["1,102.5", "kg", "2.5 kg"])
        #expect(words(.addedKilograms, 20, step: 2.5) == ["20", "kg added", "2.5 kg"])
        #expect(words(.repetitions, 5, step: 1) == ["5", "reps", "1 rep"])
        #expect(words(.repetitions, 1, step: 1) == ["1", "rep", "1 rep"])
        #expect(words(.sets, 12, step: 1) == ["12", "sets", "1 set"])
        #expect(words(.seconds, 60, step: 5) == ["60", "seconds", "5 sec"])
        #expect(words(.metres, 2_000, step: 100) == ["2,000", "metres", "100 m"])
        #expect(words(.kilometres, 21_100, step: 500) == ["21.1", "km", "0.5 km"])
        #expect(words(.metresClimbed, 600, step: 50) == ["600", "metres climbed", "50 m"])
        #expect(words(.minutes, 45, step: 5) == ["45", "minutes", "5 min"])
        #expect(words(.clock, 1_500, step: 15) == ["25:00", "time", "15 sec"])
        #expect(words(.outings, 4, step: 1) == ["4", "outings", "1 outing"])
        #expect(words(.sittings, 1, step: 1) == ["1", "sitting", "1 sitting"])
        #expect(words(.weeks, 4, step: 1) == ["4", "weeks in a row", "1 week"])
    }

    @Test("The last hour still to go reads in minutes, rounded up so that it is never nothing")
    func lastHourReadsInMinutes() throws {
        let task = try #require(DiaryCatalogue.builtIn.task("mobility.easy.two-hours"))
        for (done, left) in [(1_800.0, "1.5 hours"), (3_600, "1 hour"), (3_630, "1 hour"), (6_000, "20 minutes"),
                             (7_080, "2 minutes"), (7_190, "1 minute")] {
            let evidence = Self.evidence(outings: [Self.outing("a", .yoga, daysAgo: 1, seconds: done)])
            let note = try #require(Self.guides([task], evidence, library: [])[task.id]?.note)
            #expect(note.hasPrefix("\(left) to go."), "after \(done) seconds: \(note)")
        }
    }

    @Test("What an open goal has left is never nothing, however little it is")
    func leftIsNeverNothing() throws {
        let bench = DiaryLibraryTemplate(id: "bench", title: "Bench Press (Barbell)", type: "weight_reps",
                                         primaryMuscleGroup: "chest", isCustom: false)
        let cases: [(DiaryRequirement, DiaryEvidence, String)] = [
            (.totalDistance([.running], metres: 100_000),
             Self.evidence(outings: [Self.outing("a", .running, daysAgo: 1, seconds: 36_000, metres: 99_999.7)]), "1 m"),
            (.totalDistance([.running], metres: 100_000),
             Self.evidence(outings: [Self.outing("a", .running, daysAgo: 1, seconds: 36_000, metres: 90_001)]), "10 km"),
            (.totalAscent([.hiking], metres: 1_345),
             Self.evidence(outings: [Self.outing("a", .hiking, daysAgo: 1, seconds: 36_000, ascent: 1_344.7)]), "1 m"),
            // 62.4995 × 8 is 499.996 kg.
            (.lifetimeVolume(TestMovements.barbellAny, kilograms: 500),
             Self.evidence(sets: [Self.set(bench, workout: "a", daysAgo: 1, kilograms: 62.4995, repetitions: 8)]), "0.1 kg")
        ]
        for (requirement, evidence, left) in cases {
            let task = DiaryTask("test.left", "road", .easy, "A test task.", requirement)
            let note = try #require(Self.guides([task], evidence, library: [bench])[task.id]?.note)
            #expect(note.hasPrefix("\(left) to go."), "\(note)")
        }
    }

    @Test("The words on and under every stepper are registered with the copy scan")
    func stepperWordsAreRegistered() {
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "diaries" }.map(\.text))
        for unit in DiaryExample.Unit.allCases {
            for count in [1.0, 500] {
                let number = DiaryExample.Number(unit: unit, value: count, step: count, minimum: 1, maximum: 1_000)
                #expect(registered.contains(number.unitWord), "\(unit): \(number.unitWord)")
                #expect(registered.contains(number.stepWord), "\(unit): \(number.stepWord)")
            }
        }
    }

    @Test("Every sentence and note passes the diaries' own copy rules")
    func copyRules() throws {
        let library = try Self.library()
        for bodyMass in [82.4, nil] {
            let tasks = DiaryCatalogue.builtIn.tasks
            let guides = Self.guides(tasks, Self.evidence(bodyMass: bodyMass), library: library)
            #expect(guides.count == tasks.count)
            for (id, guide) in guides {
                for text in [guide.note, guide.example?.sentence].compactMap({ $0 }) + guide.exercises {
                    #expect(!text.isEmpty)
                    #expect(DisplayCopyPolicy.violations(in: text, context: "diaries").isEmpty, "\(id): \(text)")
                }
            }
        }
    }

    // MARK: - The wire

    @Test("A guide survives JSON, and a rule or unit this build does not know steps nowhere")
    func wire() throws {
        let library = try Self.library()
        let task = try bench125()
        let guide = try #require(Self.guides([task], Self.evidence(), library: library)[task.id])
        let data = try APIJSONCoding.encode(guide)
        #expect(try APIJSONCoding.decode(DiaryGuidePayload.self, from: data) == guide)

        let example = try #require(guide.example)
        #expect(example.isReadable)
        var object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(example)) as? [String: Any])
        object["rule"] = "a-later-rule"
        let later = try APIJSONCoding.decode(DiaryExample.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(later.stepped(0, .up) == nil)
        #expect(!later.isReadable)
    }
}
