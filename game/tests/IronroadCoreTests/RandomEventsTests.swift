import Foundation
import Testing

@testable import IronroadCore

// MARK: - Fixtures

private let seed = FNV1a64.hash(Array("user-1".utf8))
private let epoch = Date(timeIntervalSince1970: 1_757_800_000)

private func levels(_ level: Int) -> [Skill: Int] {
    Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
}

/// Everything trained, every path available, an 80 kg player at one level.
private func context(
    level: Int = 50,
    levelsBySkill: [Skill: Int]? = nil,
    trained: Set<Skill> = Set(Skill.allCases),
    coreHold: Bool = true,
    bodyMass: Double? = 80,
    owned: Set<ItemID> = [],
    paths: Set<RandomEventJudgingPath> = Set(RandomEventJudgingPath.allCases)
) -> RandomEventContext {
    RandomEventContext(
        levelsBySkill: levelsBySkill ?? levels(level),
        trainedSkills: trained,
        coreHoldSeenInWindow: coreHold,
        bodyMassKilograms: bodyMass,
        ownedCosmetics: owned,
        availablePaths: paths
    )
}

/// `count` generated visits over distinct source refs, skipping the arrival
/// gate so the theme draws themselves are what is sampled.
private func sample(
    _ count: Int, context: RandomEventContext, rules: RandomEventRules = .default
) -> [GeneratedRandomEvent] {
    (0..<count).compactMap { index in
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "w\(index)")
        return RandomEventGenerator.generate(stream: &stream, context: context, rules: rules)
    }
}

private func params(
    _ id: RandomEventTemplateID, skills: [Skill], level: Int,
    context ctx: RandomEventContext = context(), rules: RandomEventRules = .default
) -> RandomEventParameters? {
    RandomEventTemplates.template(for: id).parameters(skills: skills, targetLevel: level, context: ctx, rules: rules)
}

private func set(
    _ index: Int, skills: [Skill], weight: Double? = nil, reps: Double? = nil,
    duration: Double? = nil, scored: Bool = true
) -> WorkoutSetPayload {
    WorkoutSetPayload(
        index: index, type: "normal", weightKilograms: weight, repetitions: reps,
        distanceMetres: nil, durationSeconds: duration, rpe: nil,
        attributions: skills.map { WorkoutXPAttributionPayload(skill: $0, xp: 1) },
        isScored: scored, message: nil
    )
}

private func exercise(
    _ index: Int, primarySkill: Skill? = nil, isWeightAndReps: Bool = true, sets: [WorkoutSetPayload]
) -> WorkoutExercisePayload {
    WorkoutExercisePayload(
        index: index, title: "Exercise \(index)", templateID: "t\(index)", sets: sets,
        primarySkill: primarySkill, isWeightAndReps: isWeightAndReps
    )
}

private func workout(_ exercises: [WorkoutExercisePayload]) -> WorkoutDetailPayload {
    WorkoutDetailPayload(
        id: "w1", title: "Workout", startedAt: nil, endedAt: epoch, attributions: [],
        exercises: exercises,
        detailsAvailable: true, detailMessage: nil
    )
}

/// One exercise's worth of sets, for the tests that do not care about
/// per-exercise tagging — `primarySkill`/`isWeightAndReps` pass straight
/// through to that one exercise.
private func workout(
    _ sets: [WorkoutSetPayload], primarySkill: Skill? = nil, isWeightAndReps: Bool = true
) -> WorkoutDetailPayload {
    workout([exercise(0, primarySkill: primarySkill, isWeightAndReps: isWeightAndReps, sets: sets)])
}

// MARK: - Registries

@Suite("Random event registries")
struct RandomEventRegistryTests {
    @Test("Every visitor id resolves to exactly one visitor, in declaration order")
    func visitorsResolve() {
        #expect((RandomEventVisitors.all + [RandomEventVisitors.rook]).map(\.id) == RandomEventVisitorID.allCases)
        for id in RandomEventVisitorID.allCases {
            #expect(RandomEventVisitors.visitor(for: id).id == id)
        }
    }

    @Test("Every template id resolves to exactly one template, and every visitor's templates share its path")
    func templatesResolve() {
        #expect(RandomEventTemplates.all.map(\.id) == RandomEventTemplateID.allCases)
        for visitor in RandomEventVisitors.all {
            #expect(!visitor.templates.isEmpty)
            for id in visitor.templates {
                #expect(RandomEventTemplates.template(for: id).path == visitor.path, "\(visitor.id) \(id)")
            }
        }
        let owners = RandomEventTemplateID.allCases.map { id in
            (RandomEventVisitors.all + [RandomEventVisitors.rook]).filter { $0.templates.contains(id) }.count
        }
        #expect(owners.allSatisfy { $0 >= 1 })
    }

    @Test("Every visitor's cosmetic is a catalogue cosmetic and every lamp grade a catalogue lamp")
    func rewardsResolve() {
        for visitor in RandomEventVisitors.all {
            let item = ItemCatalog.item(visitor.cosmeticItemID)
            #expect(item?.kind == .cosmetic, "\(visitor.id)")
            #expect(item?.requirement == nil)
            #expect(item?.slot != nil)
        }
        #expect(Set(RandomEventVisitors.all.map(\.cosmeticItemID)).count == RandomEventVisitors.all.count)
        for grade in RandomEventLampGrade.allCases {
            #expect(ItemCatalog.item(grade.itemID)?.kind == .lamp, "\(grade)")
        }
        #expect(RandomEventLampGrade.lesser.next == .standard)
        #expect(RandomEventLampGrade.radiant.next == .radiant)
        #expect(RandomEventLampGrade.lesser < .radiant)
    }

    @Test("Visitor skills cover the fifteen skills exactly once between them")
    func visitorsPartitionTheSkills() {
        let all = RandomEventVisitors.all.flatMap(\.skills)
        #expect(Set(all).count == all.count)
        #expect(Set(all) == Set(Skill.allCases))
        #expect(Set(RandomEventLiftingGroup.allCases.flatMap(\.skills)) == Set(Skill.lifting).subtracting([.core]))
    }
}

// MARK: - Rules and ladders

@Suite("Random event rules")
struct RandomEventRulesTests {
    @Test("The defaults validate")
    func defaultsValidate() throws {
        try RandomEventRules.default.validate()
    }

    @Test("validate() refuses each malformed field")
    func validation() {
        var bad = RandomEventRules.default
        bad.arrivalChancePercent = 101
        #expect(throws: RandomEventRules.ValidationError.invalidArrivalChance) { try bad.validate() }

        bad = .default
        bad.maximumLiveEvents = 0
        #expect(throws: RandomEventRules.ValidationError.invalidMaximumLiveEvents) { try bad.validate() }

        bad = .default
        bad.windowDays = 0
        #expect(throws: RandomEventRules.ValidationError.invalidWindowDays) { try bad.validate() }

        bad = .default
        bad.windowDays = nil
        #expect(throws: Never.self) { try bad.validate() }

        bad = .default
        bad.lampGradeWeights = [1, 1, 1]
        #expect(throws: RandomEventRules.ValidationError.invalidLampGradeWeights) { try bad.validate() }

        bad = .default
        bad.lampGradeWeights = [0, 0, 0, 0]
        #expect(throws: RandomEventRules.ValidationError.invalidLampGradeWeights) { try bad.validate() }

        bad = .default
        bad.strengthGoalSmallSkillShare = 1.5
        #expect(throws: RandomEventRules.ValidationError.invalidStrengthGoalSmallSkillShare) { try bad.validate() }

        bad = .default
        bad.strengthGoalRepsLarge = 0
        #expect(throws: RandomEventRules.ValidationError.invalidStrengthGoalReps) { try bad.validate() }

        bad = .default
        bad.strengthGoalRepsSmall = 0
        #expect(throws: RandomEventRules.ValidationError.invalidStrengthGoalReps) { try bad.validate() }

        bad = .default
        bad.strengthGoalSkills.insert(.prayer)
        #expect(throws: RandomEventRules.ValidationError.invalidStrengthGoalSkills) { try bad.validate() }

        bad = .default
        bad.strengthGoalRoundingDeciKilograms = 0.5
        #expect(throws: RandomEventRules.ValidationError.invalidRounding) { try bad.validate() }

        bad = .default
        bad.ladders.coreHoldSeconds = RandomEventLadder([(1, 60), (50, 30), (99, 90)])
        #expect(throws: RandomEventRules.ValidationError.invalidLadder) { try bad.validate() }
    }

    @Test("A ladder interpolates between anchors and clamps outside them")
    func ladderShape() {
        let ladder = RandomEventRules.default.ladders.prayerSittingMinutes
        #expect(ladder.value(atLevel: 1) == 5)
        #expect(ladder.value(atLevel: 0) == 5)
        #expect(ladder.value(atLevel: 50) == 20)
        #expect(ladder.value(atLevel: 99) == 45)
        #expect(ladder.value(atLevel: 120) == 45)
        #expect(abs(ladder.value(atLevel: 20) - (5 + 7 * 19 / 24.0)) < 1e-9)
        #expect(RandomEventLadder(anchors: []).value(atLevel: 50) == 0)
        #expect(!RandomEventLadder([(1, 5)]).isWellFormed)
        #expect(!RandomEventLadder([(1, 5), (1, 6)]).isWellFormed)
        #expect(!RandomEventLadder([(1, 5), (50, 3), (99, 9)]).isWellFormed)
        #expect(RandomEventLadder([(1, 40), (50, 28), (99, 20)]).isWellFormed)
        #expect(RandomEventLadder([(1, 5), (50, 5), (99, 9)]).isWellFormed)
    }

    @Test("Rounding is half up to the unit and never below one unit")
    func rounding() {
        #expect(RandomEventRules.round(10.5, toUnit: 1) == 11)
        #expect(RandomEventRules.round(10.49, toUnit: 1) == 10)
        #expect(RandomEventRules.round(0.2, toUnit: 1) == 1)
        #expect(RandomEventRules.round(4_824, toUnit: 50) == 4_800)
        #expect(RandomEventRules.round(4_825, toUnit: 50) == 4_850)
        #expect(RandomEventRules.round(3, toUnit: 500) == 500)
        #expect(RandomEventRules.round(.nan, toUnit: 1) == 0)
    }

    @Test("The targets match the design document's table")
    func documentedTargets() {
        let table: [(Int, Int, Int, Int, Int, Int, Int, Int, Int)] = [
            // level, prayer min, endurance m, paced min, conditioning, flexibility, efforts small, hold s,
            // strength goal at 80 kg (deci-kilograms, large skill, 5 reps)
            (1, 5, 3_000, 40, 6, 10, 4, 60, 275),
            (20, 11, 4_500, 34, 11, 18, 6, 135, 400),
            (35, 15, 6_000, 31, 15, 24, 8, 180, 550),
            (50, 20, 8_000, 28, 20, 30, 10, 240, 675),
            (65, 26, 10_500, 26, 26, 39, 12, 315, 800),
            (80, 33, 13_500, 23, 32, 48, 14, 390, 900),
            (99, 45, 18_000, 20, 40, 60, 16, 480, 1_025)
        ]
        for row in table {
            let level = row.0
            #expect(params(.mindfulSitting, skills: [.prayer], level: level)?.target == row.1, "prayer @\(level)")
            #expect(params(.distanceOuting, skills: [.endurance], level: level)?.target == row.2, "distance @\(level)")
            if level >= RandomEventRules.default.pacedDistanceMinimumLevel {
                let paced = params(.pacedDistance, skills: [.endurance], level: level)
                #expect(paced?.limitMinutes == row.3, "paced @\(level)")
                #expect(paced?.target == 5_000)
            } else {
                #expect(params(.pacedDistance, skills: [.endurance], level: level) == nil)
            }
            #expect(params(.conditioningOuting, skills: [.conditioning], level: level)?.target == row.4, "conditioning @\(level)")
            #expect(params(.flexibilityOuting, skills: [.flexibility], level: level)?.target == row.5, "flexibility @\(level)")
            #expect(params(.effortsOnSkill, skills: [.core], level: level)?.target == row.6, "core efforts @\(level)")
            #expect(params(.coreHold, skills: [.core], level: level)?.target == row.7, "hold @\(level)")
            let goal = params(.strengthGoal, skills: [.chest], level: level)
            #expect(goal?.target == row.8, "strength goal @\(level)")
            #expect(goal?.reps == RandomEventRules.default.strengthGoalRepsLarge, "strength goal reps @\(level)")
        }
        // Large against small efforts, and the small-skill strength-goal share.
        #expect(params(.effortsOnSkill, skills: [.chest], level: 50)?.target == 14)
        #expect(params(.effortsAcrossGroup, skills: RandomEventLiftingGroup.lower.skills, level: 50)?.target == 22)
        let smallGoal = params(.strengthGoal, skills: [.biceps], level: 50)
        #expect(smallGoal?.target == 375)
        #expect(smallGoal?.reps == RandomEventRules.default.strengthGoalRepsSmall)
    }

    @Test("The strength goal needs a body mass and an eligible skill; a group needs two skills")
    func parameterGuards() {
        #expect(params(.strengthGoal, skills: [.chest], level: 50, context: context(bodyMass: nil)) == nil)
        #expect(params(.strengthGoal, skills: [.chest], level: 50, context: context(bodyMass: 0)) == nil)
        #expect(params(.strengthGoal, skills: [.core], level: 50) == nil)
        #expect(params(.strengthGoal, skills: [.forearms], level: 50) == nil)
        #expect(params(.effortsAcrossGroup, skills: [.chest], level: 50) == nil)
        #expect(params(.effortsOnSkill, skills: [.prayer], level: 50) == nil)
        #expect(params(.coreHold, skills: [.chest], level: 50) == nil)
    }
}

// MARK: - Arrival and generation

@Suite("Random event arrival and generation")
struct RandomEventGenerationTests {
    @Test("Arrival respects the live cap, the cooldown and the chance")
    func arrivalGates() {
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "a")
        let rules = RandomEventRules.default
        #expect(RandomEventGenerator.arrives(stream: &stream, liveEventCount: 1, lastArrivalAt: nil, now: epoch, rules: rules) == false)
        let twoDaysAgo = epoch.addingTimeInterval(-2 * RandomEventRules.secondsPerDay)
        #expect(RandomEventGenerator.arrives(stream: &stream, liveEventCount: 0, lastArrivalAt: twoDaysAgo, now: epoch, rules: rules) == false)

        var always = rules
        always.arrivalChancePercent = 100
        let fiveDaysAgo = epoch.addingTimeInterval(-5 * RandomEventRules.secondsPerDay)
        #expect(RandomEventGenerator.arrives(stream: &stream, liveEventCount: 0, lastArrivalAt: fiveDaysAgo, now: epoch, rules: always) == true)
        var never = rules
        never.arrivalChancePercent = 0
        #expect(RandomEventGenerator.arrives(stream: &stream, liveEventCount: 0, lastArrivalAt: nil, now: epoch, rules: never) == false)
    }

    @Test("The default arrival rate lands near eight per cent over many sessions")
    func arrivalRate() {
        var hits = 0
        let trials = 20_000
        for index in 0..<trials {
            var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "s\(index)")
            if RandomEventGenerator.arrives(stream: &stream, liveEventCount: 0, lastArrivalAt: nil, now: epoch) { hits += 1 }
        }
        let rate = Double(hits) / Double(trials)
        #expect(abs(rate - 0.08) < 0.01, "\(rate)")
    }

    @Test("A roll is a function of seed and source ref")
    func deterministic() {
        let ctx = context()
        let a = RandomEventGenerator.roll(seed: seed, sourceRef: "w42", context: ctx, liveEventCount: 0, lastArrivalAt: nil, now: epoch, rules: RandomEventRules(arrivalChancePercent: 100))
        let b = RandomEventGenerator.roll(seed: seed, sourceRef: "w42", context: ctx, liveEventCount: 0, lastArrivalAt: nil, now: epoch, rules: RandomEventRules(arrivalChancePercent: 100))
        #expect(a != nil)
        #expect(a == b)
        let events = sample(300, context: ctx)
        #expect(events.count == 300)
        #expect(Set(events.map(\.visitorID)) == Set(RandomEventVisitors.all.map(\.id)))
        #expect(Set(events.map(\.templateID)) == Set(RandomEventTemplateID.allCases).subtracting([.rookMatch]))
    }

    @Test("Nothing is generated when nothing is trained or no path is available")
    func nothingEligible() {
        #expect(sample(20, context: context(trained: [])).isEmpty)
        #expect(sample(20, context: context(paths: [])).isEmpty)
        #expect(RandomEventGenerator.eligibleVisitors(context: context(trained: [.prayer])).map(\.id) == [.floatingLlama])
    }

    @Test("Only visitors whose judging path is available are ever picked")
    func pathsGate() {
        let server = sample(200, context: context(paths: [.serverTrace]))
        #expect(!server.isEmpty)
        #expect(server.allSatisfy { [.quarryman, .ironbelly].contains($0.visitorID) && $0.path == .serverTrace })
        let device = sample(200, context: context(paths: [.deviceHealth]))
        #expect(!device.isEmpty)
        #expect(device.allSatisfy { [.floatingLlama, .roadwarden, .stoker, .willow].contains($0.visitorID) && $0.path == .deviceHealth })
    }

    @Test("A visitor is only themed on a skill trained inside the window")
    func trainedGate() {
        let events = sample(200, context: context(trained: [.chest, .core, .endurance]))
        #expect(!events.isEmpty)
        for event in events {
            #expect(Set(event.params.themedSkills).isSubset(of: [.chest, .core, .endurance]) || event.templateID == .effortsAcrossGroup)
            if event.templateID == .effortsAcrossGroup {
                Issue.record("a group challenge needs two trained skills in the group; only chest was trained")
            }
        }
        let grouped = sample(300, context: context(trained: [.quads, .calves]))
        #expect(grouped.contains { $0.templateID == .effortsAcrossGroup })
        #expect(grouped.filter { $0.templateID == .effortsAcrossGroup }.allSatisfy { $0.params.skills == RandomEventLiftingGroup.lower.skills })
    }

    @Test("Without a body mass the Drystone Waller never asks for a strength goal, and Core or forearms never receive one")
    func strengthGoalGates() {
        let noMass = sample(200, context: context(trained: Set(Skill.lifting), bodyMass: nil, paths: [.serverTrace]))
        #expect(!noMass.isEmpty)
        #expect(noMass.allSatisfy { $0.templateID != .strengthGoal })
        let forearms = sample(100, context: context(trained: [.forearms], paths: [.serverTrace]))
        #expect(!forearms.isEmpty)
        #expect(forearms.allSatisfy { $0.templateID == .effortsOnSkill && $0.params.skill == .forearms })
        let core = sample(100, context: context(trained: [.core], coreHold: false, paths: [.serverTrace]))
        #expect(!core.isEmpty)
        #expect(core.allSatisfy { $0.templateID == .effortsOnSkill && $0.params.skill == .core })
    }

    @Test("The paced challenge only appears from level 20")
    func pacedGate() {
        let low = sample(100, context: context(level: 15, trained: [.endurance]))
        #expect(!low.isEmpty)
        #expect(low.allSatisfy { $0.templateID == .distanceOuting })
        let high = sample(100, context: context(level: 25, trained: [.endurance]))
        #expect(high.contains { $0.templateID == .pacedDistance })
    }

    @Test("The target level is the floor of the mean, plus the stretch, capped at 99")
    func targetLevel() {
        var mixed = levels(50)
        mixed[.quads] = 50
        mixed[.hamstrings] = 41
        mixed[.glutes] = 47
        mixed[.calves] = 30
        let ctx = context(levelsBySkill: mixed)
        let lower = RandomEventLiftingGroup.lower.skills
        #expect(RandomEventGenerator.targetLevel(skills: lower, context: ctx, pitch: .atLevel) == 42)
        #expect(RandomEventGenerator.targetLevel(skills: lower, context: ctx, pitch: .stretch) == 52)
        #expect(RandomEventGenerator.targetLevel(skills: [.calves], context: ctx, pitch: .atLevel) == 30)
        #expect(RandomEventGenerator.targetLevel(skills: [.prayer], context: context(level: 95), pitch: .stretch) == 99)
        #expect(RandomEventGenerator.targetLevel(skills: [], context: ctx, pitch: .stretch) == 1)
    }

    @Test("A stretch visit is themed ten levels up and pays one grade higher; Radiant stays Radiant")
    func stretch() {
        var rules = RandomEventRules.default
        rules.stretchChancePercent = 100
        rules.lampGradeWeights = [1, 0, 0, 0]
        let stretched = sample(50, context: context(level: 40, trained: [.prayer]), rules: rules)
        #expect(!stretched.isEmpty)
        #expect(stretched.allSatisfy { $0.pitch == .stretch && $0.targetLevel == 50 && $0.lampGrade == .standard })
        #expect(stretched.allSatisfy { $0.target == 20 })

        rules.lampGradeWeights = [0, 0, 0, 1]
        #expect(sample(20, context: context(trained: [.prayer]), rules: rules).allSatisfy { $0.lampGrade == .radiant })

        rules.stretchChancePercent = 0
        rules.lampGradeWeights = [1, 0, 0, 0]
        let level = sample(50, context: context(level: 40, trained: [.prayer]), rules: rules)
        #expect(level.allSatisfy { $0.pitch == .atLevel && $0.targetLevel == 40 && $0.lampGrade == .lesser && $0.target == 17 })
    }

    @Test("Lamp grades follow their weights")
    func lampOdds() {
        var counts: [RandomEventLampGrade: Int] = [:]
        let draws = 20_000
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "lamps")
        for _ in 0..<draws {
            counts[RandomEventGenerator.drawLampGrade(stream: &stream), default: 0] += 1
        }
        let expected: [RandomEventLampGrade: Double] = [.lesser: 0.60, .standard: 0.27, .greater: 0.10, .radiant: 0.03]
        for (grade, share) in expected {
            let observed = Double(counts[grade] ?? 0) / Double(draws)
            #expect(abs(observed - share) < 0.015, "\(grade) \(observed)")
        }
        var bad = RandomEventRules.default
        bad.lampGradeWeights = []
        #expect(RandomEventGenerator.drawLampGrade(stream: &stream, rules: bad) == .lesser)
    }

    @Test("The cosmetic is offered at its chance and never once owned")
    func cosmetics() {
        let owned = Set(RandomEventVisitors.all.map(\.cosmeticItemID))
        #expect(sample(300, context: context(owned: owned)).allSatisfy { $0.cosmeticItemID == nil })
        let fresh = sample(2_000, context: context(trained: [.prayer]))
        let offered = fresh.filter { $0.cosmeticItemID != nil }
        #expect(offered.allSatisfy { $0.cosmeticItemID == "llama_wool_scarf" })
        let share = Double(offered.count) / Double(fresh.count)
        #expect(abs(share - 0.15) < 0.03, "\(share)")
    }

    @Test("Departure follows the window, and nil means never")
    func departure() {
        let leaves = RandomEventGenerator.departure(arrivedAt: epoch)
        #expect(leaves == epoch.addingTimeInterval(14 * RandomEventRules.secondsPerDay))
        #expect(RandomEventGenerator.departure(arrivedAt: epoch, rules: RandomEventRules(windowDays: nil)) == nil)

        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "r")
        let event = try! #require(RandomEventGenerator.generate(stream: &stream, context: context()))
        let record = RandomEventRecord(id: 1, sourceRef: "r", event: event, arrivedAt: epoch)
        #expect(record.isLive(at: epoch))
        #expect(record.isLive(at: epoch.addingTimeInterval(13 * RandomEventRules.secondsPerDay)))
        #expect(!record.isLive(at: try! #require(leaves)))
        #expect(!record.isLive(at: epoch.addingTimeInterval(-1)))
        #expect(record.reward.first == ItemStack(itemID: event.lampGrade.itemID, quantity: 1))
        #expect(record.reward.count == (event.cosmeticItemID == nil ? 1 : 2))

        let forever = RandomEventRecord(id: 2, sourceRef: "r", event: event, arrivedAt: epoch, rules: RandomEventRules(windowDays: nil))
        #expect(forever.departsAt == nil)
        #expect(forever.isLive(at: epoch.addingTimeInterval(365 * RandomEventRules.secondsPerDay)))
    }

    @Test("A visit that departs unfinished says goodbye once (Ollie, 2026-09-24): never silent by disappearing")
    func farewell() {
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "goodbye")
        let event = try! #require(RandomEventGenerator.generate(stream: &stream, context: context()))
        let record = RandomEventRecord(id: 3, sourceRef: "goodbye", event: event, arrivedAt: epoch)
        let leaves = try! #require(record.departsAt)

        // Not departed while live, nor once it is completed.
        #expect(!record.hasDeparted(at: epoch))
        #expect(!record.hasDeparted(at: epoch.addingTimeInterval(13 * RandomEventRules.secondsPerDay)))
        #expect(record.hasDeparted(at: leaves))
        #expect(record.hasDeparted(at: leaves.addingTimeInterval(1)))
        let completed = RandomEventRecord(
            id: 3, sourceRef: "goodbye", visitorID: event.visitorID, templateID: event.templateID,
            path: event.path, pitch: event.pitch, targetLevel: event.targetLevel, params: event.params,
            conditionText: event.conditionText, lampGrade: event.lampGrade, cosmeticItemID: event.cosmeticItemID,
            arrivedAt: epoch, departsAt: leaves, completedAt: leaves, completedRef: "w1"
        )
        #expect(!completed.hasDeparted(at: leaves.addingTimeInterval(1)))

        // A visit that never departs (`windowDays: nil`) never says goodbye.
        let forever = RandomEventRecord(id: 4, sourceRef: "goodbye", event: event, arrivedAt: epoch, rules: RandomEventRules(windowDays: nil))
        #expect(!forever.hasDeparted(at: epoch.addingTimeInterval(365 * RandomEventRules.secondsPerDay)))

        // Every visitor has a farewell line, distinct from its arrival line.
        for visitor in RandomEventVisitors.all {
            #expect(!visitor.farewellLine.isEmpty, "\(visitor.id)")
            #expect(visitor.farewellLine != visitor.arrivalLine, "\(visitor.id)")
        }
    }
}

// MARK: - Legacy decoding

@Suite("Random event payload decoding")
struct RandomEventPayloadDecodingTests {
    /// A `/events` body and a `payload_json` shaped exactly as this build
    /// wrote them before `departed` and `strength_goal` (with its `reps`
    /// field) existed. PR #168 review, 2026-09-24: the phone persists
    /// `RandomEventsPayload` to disk on every refresh, so a document (or a
    /// server row) in this older shape is already sitting on Ollie's phone;
    /// a missing key must default, never throw, or `PhoneRandomEventPersistence.load`
    /// fails closed on every launch.
    private static let legacyEventsBody = #"""
        {
            "enabled": true,
            "active": {
                "id": 1,
                "visitorID": "quarryman",
                "templateID": "efforts_on_skill",
                "params": {"skill": "chest", "target": 5, "skills": [], "limitMinutes": 0},
                "conditionText": "Log 5 scored efforts for Chest in one sitting",
                "pitch": "at_level",
                "targetLevel": 40,
                "lampGrade": 1,
                "cosmeticAlreadyOwned": false,
                "arrivedAt": "2026-09-01T00:00:00Z",
                "departsAt": null,
                "completedAt": null,
                "reward": [],
                "rewardWorkoutID": null
            },
            "completed": [],
            "serverNow": "2026-09-02T00:00:00Z"
        }
        """#

    @Test("A pre-`departed` /events body decodes: the bucket defaults empty and the active visit's pre-`reps` params default to 0")
    func legacyEventsBodyDecodes() throws {
        let result = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(Self.legacyEventsBody.utf8))
        #expect(result.departed == [])
        #expect(result.active?.params.reps == 0)
        #expect(result.active?.visitorID == .quarryman)
    }

    @Test("A pre-`strength_goal` params object with no `reps` key decodes to 0, not a thrown error")
    func legacyParametersDecode() throws {
        let params = try JSONDecoder().decode(RandomEventParameters.self, from: Data(#"{"skill":"endurance","target":5000}"#.utf8))
        #expect(params.reps == 0)
        #expect(params.skills == [])
        #expect(params.limitMinutes == 0)
        #expect(params.skill == .endurance)
    }

    @Test("A cached document with no `departed` key at all — not just an empty array — still decodes")
    func missingDepartedKeyEntirely() throws {
        let noDeparted = #"{"enabled":false,"active":null,"completed":[]}"#
        let result = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(noDeparted.utf8))
        #expect(result.departed == [])
        #expect(result.active == nil)
    }
}

// MARK: - Judging

@Suite("Random event judging")
struct RandomEventJudgingTests {
    @Test("A session is read from the trace: scored sets only, one effort per set, volume and holds per skill")
    func sessionFromTrace() {
        // The one exercise here is tagged chest-primary, as Bench Press's own
        // Hevy template is (chest primary, triceps and shoulders secondary):
        // set 0's chest/triceps attribution resolves to chest because the
        // exercise says so, never because the test helper happens to give
        // every attribution equal xp (PR #168 review, 2026-09-24 — see
        // `primarySkillIgnoresLevelScaledXP` below for a case where a real
        // player's XP shares would have picked the wrong muscle under the
        // old, xp-share-driven rule).
        let session = RandomEventSession.from(workout: workout([
            set(0, skills: [.chest, .triceps], weight: 100, reps: 5),
            set(1, skills: [.chest], weight: 80, reps: 10),
            set(2, skills: [.core], duration: 60),
            set(3, skills: [.core], weight: 20, reps: 12, duration: 45),
            set(4, skills: [.chest], weight: 999, reps: 999, scored: false),
            set(5, skills: [], weight: 50, reps: 5)
        ], primarySkill: .chest))
        #expect(session.efforts.count == 4)
        #expect(session.effortCount(for: .chest) == 2)
        #expect(session.effortCount(for: .triceps) == 1)
        #expect(session.effortCount(touchingAnyOf: Set(RandomEventLiftingGroup.push.skills)) == 2)
        #expect(session.effortCount(touchingAnyOf: [.core, .chest]) == 4)
        #expect(session.volumeKilograms(for: .chest) == 1_300)
        #expect(session.volumeKilograms(for: .triceps) == 500)
        #expect(session.volumeKilograms(for: .core) == 240)
        #expect(session.holdSeconds(for: .core) == 105)
        #expect(session.holdSeconds(for: .chest) == 0)

        // `bestWeightKilograms` is read off a real trace, not a hand-built
        // `Effort` literal: set 0's chest/triceps set counts toward a Chest
        // goal and never a Triceps one, because the exercise is tagged
        // chest-primary (PR #168 review, 2026-09-24: nothing previously
        // asserted the server actually extracts weight and reps from a
        // workout at all).
        #expect(session.bestWeightKilograms(for: .chest, atLeastReps: 5) == 100)
        #expect(session.bestWeightKilograms(for: .chest, atLeastReps: 11) == 0)
        #expect(session.bestWeightKilograms(for: .triceps, atLeastReps: 5) == 0)
    }

    @Test("A set's primary muscle comes from the exercise's own tag, never from a player's own scored XP shares")
    func primarySkillIgnoresLevelScaledXP() {
        // A Romanian Deadlift: Hevy tags it hamstrings-primary, back- and
        // glutes-secondary. `ScoringWorkoutProcessor` scores XP by
        // multiplying each skill's share by that skill's own level
        // multiplier (1x at level 1 to 10x at level 99), so a back-heavy,
        // hamstrings-light player's *scored* xp on this exact set can come
        // out higher for Back than for Hamstrings — this trace reproduces
        // that shape directly with unequal xp, without needing a real
        // level-scaling pass. Under the old xp-share rule this set would
        // have counted for Back; under the exercise's own tag it counts for
        // Hamstrings regardless (PR #168 review, 2026-09-24).
        let rdl = exercise(0, primarySkill: .hamstrings, sets: [
            WorkoutSetPayload(
                index: 0, type: "normal", weightKilograms: 120, repetitions: 5,
                distanceMetres: nil, durationSeconds: nil, rpe: nil,
                attributions: [
                    WorkoutXPAttributionPayload(skill: .back, xp: 283),
                    WorkoutXPAttributionPayload(skill: .hamstrings, xp: 247)
                ],
                isScored: true, message: nil
            )
        ])
        let session = RandomEventSession.from(workout: workout([rdl]))
        #expect(session.bestWeightKilograms(for: .hamstrings, atLeastReps: 5) == 120)
        #expect(session.bestWeightKilograms(for: .back, atLeastReps: 5) == 0)
    }

    @Test("An assisted set's logged weight is the counterweight, not the load lifted, so it never satisfies a strength goal")
    func assistedSetNeverCountsAsWeightLifted() {
        // Pull Up (Assisted): lats-primary (-> Back), `bodyweight_assisted`.
        // Hevy's `weight_kg` on this template is the assistance subtracted
        // from body mass, so a heavier-looking number is actually an easier
        // set (PR #168 review, 2026-09-24).
        let assistedPullUp = exercise(0, primarySkill: .back, isWeightAndReps: false, sets: [
            set(0, skills: [.back], weight: 30, reps: 5)
        ])
        let session = RandomEventSession.from(workout: workout([assistedPullUp]))
        #expect(session.bestWeightKilograms(for: .back, atLeastReps: 5) == 0)
    }

    @Test("Lifting templates judge a session and ignore an outing")
    func liftingJudging() {
        let session = RandomEventSession(efforts: [
            .init(skills: [.core], volumeKilograms: 0, holdSeconds: 90),
            .init(skills: [.core], volumeKilograms: 0, holdSeconds: 60),
            .init(skills: [.core, .back], volumeKilograms: 400, holdSeconds: 0),
            .init(skills: [.quads], weightKilograms: 100, repetitions: 5, volumeKilograms: 500, holdSeconds: 0)
        ])
        let efforts = RandomEventParameters(skill: .core, target: 3)
        #expect(RandomEventJudge.evaluate(templateID: .effortsOnSkill, params: efforts, session: session) == .init(progress: 3, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .effortsOnSkill, params: RandomEventParameters(skill: .core, target: 4), session: session) == .init(progress: 3, satisfied: false))

        let hold = RandomEventParameters(skill: .core, target: 150)
        #expect(RandomEventJudge.evaluate(templateID: .coreHold, params: hold, session: session) == .init(progress: 150, satisfied: true))

        // 100 kg for 5 reps qualifies a 5-rep, 1,000 deci-kilogram goal but not a 6-rep one.
        let goal = RandomEventParameters(skill: .quads, target: 1_000, reps: 5)
        #expect(RandomEventJudge.evaluate(templateID: .strengthGoal, params: goal, session: session) == .init(progress: 1_000, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .strengthGoal, params: RandomEventParameters(skill: .quads, target: 1_000, reps: 6), session: session) == .init(progress: 0, satisfied: false))
        #expect(RandomEventJudge.evaluate(templateID: .strengthGoal, params: RandomEventParameters(skill: .back, target: 500, reps: 5), session: session) == .init(progress: 0, satisfied: false))

        // Weight and reps must land in the SAME set (PR #168 review,
        // 2026-09-24): a heavy-but-short set and a long-but-light set of the
        // same skill never combine into a pass, even though each alone
        // supplies half of what an 800 deci-kilogram, 5-rep goal needs.
        let splitEfforts = RandomEventSession(efforts: [
            .init(skills: [.hamstrings], weightKilograms: 100, repetitions: 3, volumeKilograms: 300, holdSeconds: 0),
            .init(skills: [.hamstrings], weightKilograms: 60, repetitions: 8, volumeKilograms: 480, holdSeconds: 0)
        ])
        let splitGoal = RandomEventParameters(skill: .hamstrings, target: 800, reps: 5)
        // The 100×3 set fails the rep floor outright; the 60×8 set clears
        // the rep floor but not the weight, so its weight alone is the best
        // (still short) progress — never the heavier set's weight combined
        // with the higher-rep set's reps.
        #expect(RandomEventJudge.evaluate(templateID: .strengthGoal, params: splitGoal, session: splitEfforts) == .init(progress: 600, satisfied: false))
        // A third set that actually carries both qualifies.
        let bothInOne = RandomEventSession(efforts: splitEfforts.efforts + [
            .init(skills: [.hamstrings], weightKilograms: 90, repetitions: 5, volumeKilograms: 450, holdSeconds: 0)
        ])
        #expect(RandomEventJudge.evaluate(templateID: .strengthGoal, params: splitGoal, session: bothInOne) == .init(progress: 900, satisfied: true))

        let group = RandomEventParameters(skills: RandomEventLiftingGroup.lower.skills, target: 1)
        #expect(RandomEventJudge.evaluate(templateID: .effortsAcrossGroup, params: group, session: session) == .init(progress: 1, satisfied: true))
        let pull = RandomEventParameters(skills: RandomEventLiftingGroup.pull.skills, target: 2)
        #expect(RandomEventJudge.evaluate(templateID: .effortsAcrossGroup, params: pull, session: session) == .init(progress: 1, satisfied: false))

        let outing = RandomEventOuting(skill: .core, minutes: 60, distanceMetres: 10_000)
        #expect(RandomEventJudge.evaluate(templateID: .effortsOnSkill, params: efforts, outing: outing) == .none)
        #expect(RandomEventJudge.evaluate(templateID: .coreHold, params: hold, outing: outing) == .none)
    }

    @Test("Health templates judge an outing on its skill, minutes and distance, and ignore a session")
    func healthJudging() {
        let sitting = RandomEventParameters(skill: .prayer, target: 20)
        #expect(RandomEventJudge.evaluate(templateID: .mindfulSitting, params: sitting, outing: .init(skill: .prayer, minutes: 20.9)) == .init(progress: 20, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .mindfulSitting, params: sitting, outing: .init(skill: .prayer, minutes: 19.99)) == .init(progress: 19, satisfied: false))
        #expect(RandomEventJudge.evaluate(templateID: .mindfulSitting, params: sitting, outing: .init(skill: .flexibility, minutes: 60)) == .none)

        let distance = RandomEventParameters(skill: .endurance, target: 7_500)
        #expect(RandomEventJudge.evaluate(templateID: .distanceOuting, params: distance, outing: .init(skill: .endurance, minutes: 50, distanceMetres: 7_600.4)) == .init(progress: 7_600, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .distanceOuting, params: distance, outing: .init(skill: .endurance, minutes: 50)) == .none)
        #expect(RandomEventJudge.evaluate(templateID: .distanceOuting, params: distance, outing: .init(skill: .conditioning, minutes: 50, distanceMetres: 9_000)) == .none)

        let paced = RandomEventParameters(skill: .endurance, target: 5_000, limitMinutes: 28)
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, outing: .init(skill: .endurance, minutes: 27.5, distanceMetres: 5_010)) == .init(progress: 5_010, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, outing: .init(skill: .endurance, minutes: 28, distanceMetres: 5_000)) == .init(progress: 5_000, satisfied: true))
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, outing: .init(skill: .endurance, minutes: 28.1, distanceMetres: 5_000)) == .init(progress: 5_000, satisfied: false))
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, outing: .init(skill: .endurance, minutes: 20, distanceMetres: 4_990)) == .init(progress: 4_990, satisfied: false))
        // A longer outing at a faster pace is not extrapolated to 5 km.
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, outing: .init(skill: .endurance, minutes: 50, distanceMetres: 10_000)) == .init(progress: 10_000, satisfied: false))

        let hard = RandomEventParameters(skill: .conditioning, target: 20)
        #expect(RandomEventJudge.evaluate(templateID: .conditioningOuting, params: hard, outing: .init(skill: .conditioning, minutes: 25)) == .init(progress: 25, satisfied: true))
        let bend = RandomEventParameters(skill: .flexibility, target: 30)
        #expect(RandomEventJudge.evaluate(templateID: .flexibilityOuting, params: bend, outing: .init(skill: .flexibility, minutes: 29)) == .init(progress: 29, satisfied: false))

        let session = RandomEventSession(efforts: [.init(skills: [.core], volumeKilograms: 0, holdSeconds: 600)])
        #expect(RandomEventJudge.evaluate(templateID: .mindfulSitting, params: sitting, session: session) == .none)
        #expect(RandomEventJudge.evaluate(templateID: .pacedDistance, params: paced, session: session) == .none)
    }

    @Test("A record judges through its own template and params")
    func recordJudging() {
        var stream = RandomEventGenerator.stream(seed: seed, sourceRef: "core")
        let event = try! #require(RandomEventGenerator.generate(stream: &stream, context: context(trained: [.core], coreHold: false, paths: [.serverTrace])))
        #expect(event.templateID == .effortsOnSkill)
        let record = RandomEventRecord(id: 7, sourceRef: "core", event: event, arrivedAt: epoch)
        let enough = RandomEventSession(efforts: Array(repeating: .init(skills: [.core], volumeKilograms: 0, holdSeconds: 0), count: event.target))
        #expect(RandomEventJudge.evaluate(event: record, session: enough).satisfied)
        let short = RandomEventSession(efforts: Array(repeating: .init(skills: [.core], volumeKilograms: 0, holdSeconds: 0), count: event.target - 1))
        #expect(!RandomEventJudge.evaluate(event: record, session: short).satisfied)
        #expect(RandomEventJudge.evaluate(event: record, outing: .init(skill: .core, minutes: 90)) == .none)
    }
}

// MARK: - Copy

@Suite("Random event copy")
struct RandomEventCopyTests {
    @Test("Kilometres and skill lists render as the design shows them")
    func rendering() {
        #expect(RandomEventCopy.kilometres(metres: 5_000) == "5")
        #expect(RandomEventCopy.kilometres(metres: 7_500) == "7.5")
        #expect(RandomEventCopy.kilometres(metres: 10_000) == "10")
        #expect(RandomEventCopy.kilograms(deciKilograms: 250) == "25")
        #expect(RandomEventCopy.kilograms(deciKilograms: 575) == "57.5")
        #expect(RandomEventCopy.kilograms(deciKilograms: 900) == "90")
        #expect(RandomEventCopy.list(RandomEventLiftingGroup.lower.skills) == "Quads, Hamstrings, Glutes and Calves")
        #expect(RandomEventCopy.list([.triceps, .chest]) == "Chest and Triceps")
        #expect(RandomEventCopy.list([.core]) == "Core")
        #expect(RandomEventCopy.list([]) == "")
    }

    @Test("Every condition text is quest-tier clean and names its skill")
    func conditionTextsPass() {
        for event in sample(400, context: context()) {
            let violations = DisplayCopyPolicy.violations(in: event.conditionText, tier: .quest)
            #expect(violations.isEmpty, "\(event.templateID): \"\(event.conditionText)\" contains \(violations)")
            if event.templateID != .mindfulSitting, event.templateID != .distanceOuting, event.templateID != .pacedDistance {
                for skill in event.params.themedSkills {
                    #expect(event.conditionText.contains(skill.displayName), "\(event.conditionText)")
                }
            }
            #expect(event.conditionText.contains(String(event.target)) || [.distanceOuting, .pacedDistance, .strengthGoal].contains(event.templateID))
            // strength_goal's target is deci-kilograms, so it never appears
            // as a literal integer in the text; check the rendered decimal
            // and rep count that replace it instead.
            if event.templateID == .strengthGoal {
                #expect(event.conditionText.contains(RandomEventCopy.kilograms(deciKilograms: event.target)), "\(event.conditionText)")
                #expect(event.conditionText.contains("\(event.params.reps) reps"), "\(event.conditionText)")
            }
        }
    }

    @Test("Visitor names, arrival lines, farewell lines, what a visitor crows and the stretch line are clean at the strict tier")
    func visitorCopyPasses() {
        for visitor in RandomEventVisitors.all {
            #expect(visitor.failureLine.contains("lamp"), "\(visitor.id) must say who keeps the lamp")
            #expect(visitor.failureLine.count <= 70, "\(visitor.id)")
        }
        let strings = RandomEventVisitors.all.flatMap { [$0.name, $0.arrivalLine, $0.farewellLine, $0.failureLine] } + [RandomEventVisitors.stretchLine]
        for text in strings {
            let violations = DisplayCopyPolicy.violations(in: text, tier: .instruction)
            #expect(violations.isEmpty, "\"\(text)\" contains \(violations)")
            #expect(FightSurfaceStyle.violations(in: text).isEmpty, "\"\(text)\" fails the fight scan")
        }
        for item in RandomEventVisitors.all.compactMap({ ItemCatalog.item($0.cosmeticItemID) }) {
            #expect(FightSurfaceStyle.violations(in: item.name).isEmpty, "\(item.name)")
        }
    }

    @Test("An arrival push is the visitor's name over its arrival line, in its own category")
    func arrivalContent() throws {
        for visitor in RandomEventVisitors.all {
            let presentation = try RandomEventArrivalContentV1.make(visitorID: visitor.id)
            #expect(presentation.category == .visitorArrival)
            #expect(presentation.categoryIdentifier.rawValue == "IRONROAD_VISITOR_ARRIVAL_V1")
            #expect(presentation.actionIdentifier.rawValue == "VIEW_VISITOR")
            #expect(presentation.title == visitor.name)
            #expect(presentation.body == visitor.arrivalLine)
            let decoded = try JSONDecoder().decode(WorkoutOutcomePresentationPayload.self,
                                                   from: JSONEncoder().encode(presentation))
            #expect(decoded == presentation)
        }
        #expect(DisplayCopyPolicy.violations(in: RandomEventArrivalContentV1.actionTitle, tier: .instruction).isEmpty)
        #expect(DisplayCopyRegistry.allDisplayStrings().contains {
            $0.context == "randomEventVisitors" && $0.text == RandomEventArrivalContentV1.actionTitle
        })
        // The category and its action travel together, like every other pair.
        for action in [WorkoutOutcomeActionIdentifier.viewLevels, .openLoot] {
            let mismatched = WorkoutOutcomePresentationPayload(contentVersion: 1, category: .visitorArrival,
                categoryIdentifier: .visitorArrival, title: "The Drystone Waller", body: "A line.",
                iconToken: .adventureLog, actionIdentifier: action, actionTitle: "View", route: .workoutOutcome)
            #expect(throws: WorkoutOutcomeContentError.inconsistentPresentation) { try mismatched.validated() }
        }
    }

    @Test("Both random-event contexts are registered at the intended tiers")
    func registered() {
        let contexts = DisplayCopyRegistry.registeredContexts()
        #expect(contexts.contains("randomEvents"))
        #expect(contexts.contains("randomEventVisitors"))
        #expect(DisplayCopyPolicy.Contexts.tier(for: "randomEvents") == .quest)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "randomEventVisitors") == .instruction)
        let registeredConditions = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "randomEvents" }.map(\.text)
        #expect(registeredConditions.count == RandomEventTemplateID.allCases.count)
    }
}

// MARK: - The visitors who ask for minutes

@Suite("Health visitors: names, minutes and what the phone and server say")
struct RandomEventHealthVisitorTests {
    @Test("Every text is built from the visitor's one name, and reads as it always did")
    func namesInTexts() {
        let texts = RandomEventVisitors.all.flatMap { [$0.arrivalLine, $0.farewellLine] }
        for line in ["A llama drifts down beside you, a little above the ground.", "The llama drifts off into the mist. Till next time.",
                     "A roadwarden falls into step with you and eyes the horizon.", "The roadwarden moves on. Till next time.",
                     "A stoker looks up from the furnace and hands you the shovel.", "The stoker banks the furnace and moves on. Till next time.",
                     "A withy bends low over the path, though there is no wind.", "The withy straightens and moves on. Till next time."] {
            #expect(texts.contains(line), "\(line)")
        }
        #expect(RandomEventCopy.called(.floatingLlama) == "the llama")
        // A person's name reads the same in every place.
        #expect(RandomEventVisitorNames.called("Bram Ashby") == "Bram Ashby")
        #expect(RandomEventVisitorNames.unmet("Bram Ashby") == "Bram Ashby")
        #expect(RandomEventVisitorNames.unmet("The Old Ostler") == "an ostler")
    }

    @Test("An outing counts for the one skill it paid most, and a timer set for whole minutes gives them all")
    func minutes() {
        #expect(RandomEventOuting.mainSkill(paying: [.endurance: 900, .conditioning: 200, .calves: 2_000]) == .endurance)
        #expect(RandomEventOuting.mainSkill(paying: [.conditioning: 900, .endurance: 200]) == .conditioning)
        #expect(RandomEventOuting.mainSkill(paying: [.core: 500, .flexibility: 500]) == .flexibility)
        #expect(RandomEventOuting.mainSkill(paying: [.chest: 500, .endurance: 0]) == nil)
        let params = RandomEventParameters(skill: .prayer, target: 20)
        func judge(_ seconds: Double) -> RandomEventJudgement {
            RandomEventJudge.evaluate(templateID: .mindfulSitting, params: params, outing: .init(skill: .prayer, seconds: seconds))
        }
        #expect(judge(1_199.6) == .init(progress: 20, satisfied: true))
        #expect(judge(1_199.4) == .init(progress: 19, satisfied: false))
    }

    @Test("The tally counts the visits that are over, and says what each one asked and reached")
    func tally() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(_ id: Int64, _ visitorID: RandomEventVisitorID, leftDaysAgo: Double, isMet: Bool = false, reached: Int?) -> RandomEventPastVisit? {
            let departsAt = now.addingTimeInterval(-leftDaysAgo * 86_400)
            return RandomEventPastVisit(.init(id: id, visitorID: visitorID, templateID: .distanceOuting,
                params: .init(skill: .endurance, target: 5_000), conditionText: "Cover 5 km in one outing", pitch: .atLevel,
                targetLevel: 20, lampGrade: .greater, cosmeticAlreadyOwned: false, arrivedAt: departsAt.addingTimeInterval(-1_209_600),
                departsAt: departsAt, completedAt: isMet ? departsAt.addingTimeInterval(-60) : nil, reward: [],
                rewardWorkoutID: nil, progress: reached), at: now)
        }
        #expect(visit(5, .roadwarden, leftDaysAgo: -1, reached: 0) == nil)
        let visits = [visit(4, .stoker, leftDaysAgo: 0, reached: nil), visit(3, .roadwarden, leftDaysAgo: 20, reached: 600),
                      visit(2, .stoker, leftDaysAgo: 40, reached: 12), visit(1, .roadwarden, leftDaysAgo: 60, isMet: true, reached: 5_400)]
        let records = RandomEventVisitorRecord.all(in: visits.compactMap { $0 })
        let sent = RandomEventsPayload(enabled: true, active: nil, completed: [], records: records)
        let read = try #require(try APIJSONCoding.decode(RandomEventsPayload.self, from: APIJSONCoding.encode(sent)).records)
        #expect(read.map(\.visitorID) == [.stoker, .roadwarden])
        #expect(read.map(\.met) == [0, 1] && read.map(\.failed) == [2, 1])
        #expect(read.last?.visits.map(\.id) == [3, 1] && read.last?.visits.map(\.reached) == [600, 5_400])
        #expect(read.first?.visits.first?.reached == nil && read.first?.visits.first?.endedAt == now)
        #expect(read.last?.visits.last?.endedAt == now.addingTimeInterval(-60 * 86_400 - 60))
    }

    @Test("A server without them says what it said before, and a phone's answer for the Roadwarden is the same bytes")
    func theWire() throws {
        let quiet = RandomEventsPayload(enabled: true, active: nil, completed: [])
        let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(quiet)) as? [String: Any])
        #expect(object["healthVisitors"] == nil && object["records"] == nil && quiet.records == nil)
        #expect(!quiet.offers(.stoker) && !quiet.shows(.stoker) && quiet.shows(.roadwarden))
        let on = RandomEventsPayload(enabled: false, active: nil, completed: [], healthVisitors: [.stoker: true, .willow: false])
        let read = try APIJSONCoding.decode(RandomEventsPayload.self, from: APIJSONCoding.encode(on))
        #expect(read.shows(.stoker) && read.offers(.willow) && !read.shows(.willow) && !read.offers(.floatingLlama))
        #expect(!read.shows(.roadwarden))

        #expect(String(decoding: try APIJSONCoding.encode(RandomEventCapabilityRequest(roadwardenHealth: true)), as: UTF8.self)
            == #"{"roadwardenHealth":true}"#)
        let answers: [RandomEventVisitorID: Bool] = [.stoker: false, .floatingLlama: true]
        #expect(RandomEventCapabilityRequest(answers).answers == answers)
    }
}
