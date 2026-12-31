import Foundation

/// A registry of every user-visible string table the app knows about, keyed
/// by context, so one test can enumerate the lot and assert that none of it
/// names a training action (`DisplayCopyPolicy.violations(in:)`). Any target
/// that owns display copy registers its own table here — this type only
/// holds the shared mechanism; the orchestration target registers
/// `FightCopy.line` samples from its own module, and later targets (the
/// prologue, the digest, the Watch live copy) do the same from theirs.
///
/// `register(context:strings:)` is idempotent per `context`: calling it
/// again with the same context name replaces the earlier closure rather
/// than adding a duplicate entry, so a table's registration call can safely
/// run more than once — from more than one test in the same process, or
/// from a lazy "register at first use" call site — without the registry
/// ever listing a context twice.
public enum DisplayCopyRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tables: [String: @Sendable () -> [String]] = [:]
    nonisolated(unsafe) private static var order: [String] = []
    nonisolated(unsafe) private static var didRegisterCoreTables = false

    /// Registers `strings` under `context`. Calling this again with the
    /// same `context` replaces the earlier closure in place — the registry
    /// stays idempotent no matter how many times a table's owner calls in.
    public static func register(context: String, strings: @escaping @Sendable () -> [String]) {
        lock.lock()
        defer { lock.unlock() }
        registerLocked(context: context, strings: strings)
    }

    /// The body of `register(context:strings:)`, without its own locking —
    /// callers that already hold `lock` (namely `registerCoreTables()`) call
    /// this instead, so a whole batch of registrations happens under one
    /// lock acquisition rather than one each. That matters here, not just
    /// for tidiness: `register(context:strings:)` acquiring and releasing
    /// the lock once per call would let a second, concurrent caller of
    /// `registerCoreTables()` observe `didRegisterCoreTables` already `true`
    /// (set at the start of the first call) while the first call was still
    /// only partway through registering its tables — swift-testing runs
    /// `@Test` functions concurrently by default, and this raced in
    /// practice: `everyRegisteredStringPasses` sometimes observed an empty
    /// registry because `registryIsIdempotent`'s own call to
    /// `registerCoreTables()` had already flipped the flag.
    private static func registerLocked(context: String, strings: @escaping @Sendable () -> [String]) {
        if tables[context] == nil {
            order.append(context)
        }
        tables[context] = strings
    }

    /// Every registered context's strings, context first, in registration
    /// order. Registers Core's own tables first if nothing has touched the
    /// registry yet (`registerCoreTables()` is idempotent, so this is safe
    /// to call from every caller, not only the first). Each context's
    /// closure is called fresh every time, so results always reflect
    /// current registry content rather than a snapshot frozen at
    /// registration time.
    public static func allDisplayStrings() -> [(context: String, text: String)] {
        registerCoreTables()
        lock.lock()
        let snapshot = order.map { ($0, tables[$0]!) }
        lock.unlock()
        return snapshot.flatMap { context, strings in strings().map { (context, $0) } }
    }

    /// Every registered context's name. Registers Core's own tables first,
    /// the same as `allDisplayStrings()`.
    public static func registeredContexts() -> Set<String> {
        registerCoreTables()
        lock.lock()
        defer { lock.unlock() }
        return Set(tables.keys)
    }

    /// Registers every one of Core's own display-copy tables: species,
    /// prayers, items and cards (reusing `FightSurfaceStyle.allDisplayStrings()`
    /// rather than re-enumerating the fight registries a second time),
    /// `EnglishWorkoutOutcomeContentV1`'s rendered copy, a sample of every
    /// clue-scroll template's condition text, a sample of every random-event
    /// template's condition text plus the visitors' names and arrival lines,
    /// the gather tables, the
    /// fragment sets, every strength standard's title and requirement text,
    /// every derived-award source's title, `IngestCopy`'s messages, the
    /// equipment catalogue's item names, lore and a sample of its
    /// active-effect detail text, `skillRecords`
    /// (`LiftRecordCopy.sampleStrings()`): the lift page, list and count
    /// lines every registered sample of the record's own vocabulary, and
    /// `neglectBonus`: the skill page's line for every muscle that can fall
    /// behind.
    ///
    /// Idempotent and safe to call more than once: `register(context:
    /// strings:)` itself replaces rather than duplicates, and this method
    /// additionally short-circuits after its first call so the (mildly
    /// expensive) `FightSurfaceStyle.allDisplayStrings()` call and the
    /// outcome-content rendering only ever run once per process.
    public static func registerCoreTables() {
        lock.lock()
        defer { lock.unlock() }
        guard !didRegisterCoreTables else { return }
        didRegisterCoreTables = true

        // Computed once and captured by all four closures below, rather
        // than re-walking every species/prayer/item/card combination once
        // per context.
        let fightDisplayStrings = FightSurfaceStyle.allDisplayStrings()
        registerLocked(context: "species") {
            fightDisplayStrings.filter { $0.context.hasPrefix("species ") }.map(\.text)
        }
        registerLocked(context: "prayers") {
            fightDisplayStrings.filter { $0.context.hasPrefix("prayer ") }.map(\.text)
        }
        registerLocked(context: "items") {
            fightDisplayStrings.filter { $0.context.hasPrefix("item ") }.map(\.text)
        }
        registerLocked(context: "cards") {
            fightDisplayStrings.filter { $0.context.hasPrefix("card ") }.map(\.text)
        }
        registerLocked(context: "trainMachines") { MachineCopy.all }
        registerLocked(context: "outcomeContent") {
            outcomeContentStrings()
        }
        registerLocked(context: "outcomeContentV3") {
            outcomeContentV3Strings()
        }
        registerLocked(context: "correctionContent") {
            let changes = Skill.allCases.map {
                WorkoutOutcomeSkillProgression(skill: $0, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
            }
            return CorrectionCause.allCases.flatMap { cause -> [String] in
                guard let content = try? CorrectionContentV1.make(cause: cause, skills: changes) else { return [] }
                return [content.title, content.body, content.actionTitle]
            }
        }
        registerLocked(context: "decayDigestContent") {
            let changes = Skill.allCases.map {
                WorkoutOutcomeSkillProgression(skill: $0, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1)
            }
            // Fixed sample data, never the wall clock (`outcomeContentStrings`'s
            // own rule): an arbitrary but stable forecast instant so results
            // never change from run to run.
            let sampleForecastAt = Date(timeIntervalSince1970: 1_700_000_000)
            return [DecayDigestContentV1.forecastAssumption(forecastAt: sampleForecastAt)]
                + (1...changes.count).flatMap { count -> [String] in
                    guard let content = try? DecayDigestContentV1.make(
                        skills: Array(changes.prefix(count)), forecastAt: sampleForecastAt
                    ) else { return [] }
                    return [content.title, content.body, content.actionTitle]
                }
        }
        registerLocked(context: "clueScrolls") {
            clueScrollStrings()
        }
        registerLocked(context: "randomEvents") {
            randomEventStrings()
        }
        registerLocked(context: "randomEventVisitors") {
            RandomEventVisitors.all.flatMap { [$0.name, $0.arrivalLine, $0.farewellLine, $0.failureLine] }
                + [RandomEventVisitors.stretchLine, RandomEventArrivalContentV1.actionTitle]
        }
        registerLocked(context: "gatherTables") {
            GatherTables.all.values.map(\.name).sorted()
        }
        registerLocked(context: "fragmentSets") {
            FragmentSets.all.map(\.name)
        }
        registerLocked(context: "strengthStandards") {
            StrengthStandardsRegistry.standards.flatMap {
                [$0.title, StrengthStandards.requirementText($0.requirement)]
            }
        }
        registerLocked(context: "derivedAwards") {
            DerivedAwardSources.all.map(\.title)
        }
        registerLocked(context: "activities") {
            ActivityDisplayCopy.allTitles + ActivityReceiptCopy.allCases.map(\.message)
                + ActivityReceiptCopy.sampleStrings()
        }
        registerLocked(context: "ingest") {
            IngestCopy.allCases.map(\.message) + ActivityScoreCopy.allCases.map(\.message)
        }
        registerLocked(context: "equipment") {
            equipmentStrings()
        }
        registerLocked(context: "diaries") {
            DiaryCopy.recordStrings()
        }
        registerLocked(context: "diaryNotices") {
            DiaryCopy.noticeStrings()
        }
        registerLocked(context: "skillRecords") {
            LiftRecordCopy.sampleStrings()
        }
        registerLocked(context: "drinks") {
            ItemDrinking.sampleStrings() + [XPForecast.Assumption.waitingShake, .waitingPotion].map(\.copy)
        }
        registerLocked(context: "whetstones") {
            Whetstone.sampleStrings()
        }
        registerLocked(context: "itemDescriptions") {
            ItemCatalog.all.map { ItemExamine.text(for: $0.id) }
        }
        registerLocked(context: "sessionBonuses") {
            SessionBonus.earned(weekend: BonusWeekend(startsAt: .distantPast), comeback: Comeback(gapStartedAt: .distantPast))
                .flatMap { [$0.name, $0.figure] } + [XPForecast.Assumption.comebackBonus.copy]
        }
        registerLocked(context: "neglectBonus") {
            // Each skill untouched while the other ten stand at level 99.
            Skill.lifting.flatMap { behind -> [String] in
                let totals = Dictionary(uniqueKeysWithValues: Skill.lifting.filter { $0 != behind }.map {
                    ($0, SkillTotals(skill: $0, earned: Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel)), granted: 0))
                })
                return [ScoringVersion.v8, .v9].compactMap { NeglectBonus.activeEffect(for: behind, totals: totals, version: $0) }
                    .flatMap { [$0.title, $0.detail] }
            }
        }
    }

    /// `EnglishWorkoutOutcomeContentV1`'s rendered title, body and action
    /// title for every content key it actually supports — `.decayWarning`
    /// and `.bonusEvent` throw `unsupportedContentKey` and are never
    /// rendered by this provider, so they are not sampled. Arguments are
    /// fixed, unremarkable sample data — never the wall clock, never a
    /// fixture read at runtime — so results are stable from call to call.
    private static func outcomeContentStrings() -> [String] {
        let provider = EnglishWorkoutOutcomeContentV1()
        let oneAward = WorkoutOutcomeSkillAward(
            skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100,
            levelBefore: 1, levelAfter: 2
        )
        let twoAwards = [
            oneAward,
            WorkoutOutcomeSkillAward(
                skill: .back, xpAwarded: 50, totalXPBefore: 0, totalXPAfter: 50,
                levelBefore: 3, levelAfter: 4
            )
        ]
        let noAwardArguments = WorkoutOutcomeContentArguments(
            workoutTitle: "Sample", wholeXP: 0, skillAwards: []
        )
        let singleArguments = WorkoutOutcomeContentArguments(
            workoutTitle: "Sample", wholeXP: 100, skillAwards: [oneAward]
        )
        let multiArguments = WorkoutOutcomeContentArguments(
            workoutTitle: "Sample", wholeXP: 150, skillAwards: twoAwards
        )
        let samples: [(WorkoutOutcomeContentKey, WorkoutOutcomeContentArguments)] = [
            (.summary, noAwardArguments),
            (.zeroXP, noAwardArguments),
            (.singleLevel, singleArguments),
            (.multiLevel, multiArguments),
            (.sealedReward, noAwardArguments)
        ]
        return samples.flatMap { key, arguments -> [String] in
            guard let content = try? provider.content(for: key, arguments: arguments) else {
                return []
            }
            return [content.title, content.body, content.actionTitle]
        }
    }

    /// `EnglishWorkoutOutcomeContentV3`, the live catalogue: every content key
    /// it renders, with both sealed-reward forms at whole and zero XP. Its
    /// other keys are version two's wording, which was never registered on
    /// its own, so this context covers both catalogues.
    private static func outcomeContentV3Strings() -> [String] {
        let provider = EnglishWorkoutOutcomeContentV3()
        let award = WorkoutOutcomeSkillAward(
            skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2
        )
        let second = WorkoutOutcomeSkillAward(
            skill: .back, xpAwarded: 50, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2
        )
        func regained(best: Int) -> WorkoutOutcomeSkillAward {
            .init(skill: .chest, xpAwarded: 100, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2, bestLevelBefore: best)
        }
        var samples: [(WorkoutOutcomeContentKey, WorkoutOutcomeContentArguments)] = [
            (.singleLevel, .init(workoutTitle: "Sample", wholeXP: 100, skillAwards: [regained(best: 2)])),
            (.singleLevel, .init(workoutTitle: "Sample", wholeXP: 100, skillAwards: [regained(best: 5)])),
            (.multiLevel, .init(workoutTitle: "Sample", wholeXP: 150, skillAwards: [regained(best: 5), second])),
            (.multiLevel, .init(workoutTitle: "Sample", wholeXP: 150, skillAwards: [regained(best: 5),
                .init(skill: .back, xpAwarded: 50, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2, bestLevelBefore: 2)])),
            (.summary, .init(workoutTitle: "Sample", wholeXP: 100, skillAwards: [])),
            (.zeroXP, .init(workoutTitle: "Sample", wholeXP: 0, skillAwards: [])),
            (.singleLevel, .init(workoutTitle: "Sample", wholeXP: 100, skillAwards: [award])),
            (.multiLevel, .init(workoutTitle: "Sample", wholeXP: 150, skillAwards: [award, second])),
            (.summary, .init(workoutTitle: "Sample", wholeXP: 150, skillAwards: [], wholeActivityXP: 50,
                             activities: [.rowing, .running])),
            (.zeroXP, .init(workoutTitle: "Sample", wholeXP: 0, skillAwards: [], activities: [.rowing, .running])),
            (.multiLevel, .init(workoutTitle: "Sample", wholeXP: 150, skillAwards: [award, second], wholeActivityXP: 50,
                                activities: [.rowing, .running, .cycling]))
        ]
        for clueCasket in [false, true] {
            for wholeXP in [0, 100] {
                samples.append((.sealedReward, .init(workoutTitle: "Sample", wholeXP: wholeXP, skillAwards: [],
                    reward: .sealed(dropID: "sample", clueCasket: clueCasket))))
            }
        }
        return [SealedRewardWords.openedAction] + samples.flatMap { key, arguments -> [String] in
            guard let content = try? provider.content(for: key, arguments: arguments) else { return [] }
            return [content.title, content.body, content.actionTitle] + [SealedRewardWords.opened(content.body), SealedRewardWords.unknown(content.body)].compactMap { $0 }
        }
    }

    /// One representative condition string per clue-scroll template, the
    /// same shape `ClueScrollsTests.conditionTextPassesBannedWordScan`
    /// already samples for the fight's own stricter rule. `DisplayCopyPolicy`
    /// allows every `Skill.displayName` by construction, so — unlike that
    /// test — no subtraction of the named skill is needed here.
    private static func clueScrollStrings() -> [String] {
        let cases: [(ClueScrollTemplateID, ClueScrollParameters)] = [
            (.setsOnSkill, ClueScrollParameters(skill: .chest, target: 10)),
            (.untrainedSkills, ClueScrollParameters(skills: [.back, .quads], target: 2, windowDays: 30)),
            (.volumeOnSkill, ClueScrollParameters(skill: .shoulders, target: 1_100)),
            (.sessionsSinceIssue, ClueScrollParameters(target: 3))
        ]
        return cases.map { id, params in
            ClueScrollTemplates.template(for: id).conditionText(params: params)
        }
    }

    /// One instance of every random-event template's condition text, so the
    /// quest-tier scan sees each sentence shape (`it-random-events`). The
    /// visitors' names, arrival lines and the stretch line register
    /// separately under `randomEventVisitors`, judged at the strict tier.
    private static func randomEventStrings() -> [String] {
        let cases: [(RandomEventTemplateID, RandomEventParameters)] = [
            (.mindfulSitting, RandomEventParameters(skill: .prayer, target: 20)),
            (.distanceOuting, RandomEventParameters(skill: .endurance, target: 7_500)),
            (.pacedDistance, RandomEventParameters(skill: .endurance, target: 5_000, limitMinutes: 28)),
            (.conditioningOuting, RandomEventParameters(skill: .conditioning, target: 20)),
            (.flexibilityOuting, RandomEventParameters(skill: .flexibility, target: 30)),
            (.strengthGoal, RandomEventParameters(skill: .chest, target: 700, reps: 5)),
            (.effortsOnSkill, RandomEventParameters(skill: .core, target: 10)),
            (.effortsAcrossGroup, RandomEventParameters(skills: RandomEventLiftingGroup.lower.skills, target: 22)),
            (.rookMatch, RandomEventParameters(target: 2)),
            (.coreHold, RandomEventParameters(skill: .core, target: 240))
        ]
        return cases.map { id, params in
            RandomEventTemplates.template(for: id).conditionText(params: params)
        }
    }

    /// Every equipment item's name and lore, plus a sample of the XP-boost
    /// detail text `EquipmentCatalog.activeEffects` renders on the skill
    /// detail screen — each item's own first boost is enough to catch the
    /// shared detail sentence shape; enumerating every skill/item
    /// combination would only repeat it. Then what is said about lifting
    /// outfits and the Prayer and Endurance gear, and each wearable item's facts.
    private static func equipmentStrings() -> [String] {
        var strings = EquipmentCatalog.all.flatMap { [$0.name, $0.lore] }
        for item in EquipmentCatalog.all {
            guard let boost = item.xpBoosts.first else { continue }
            strings += EquipmentCatalog.activeEffects(
                for: boost.skill,
                equippedItemIDs: [item.id]
            ).map(\.detail)
        }
        let outfit = OutfitRules.current.grades[.early]?.fullOutfitMultiplier
        strings += EquipmentBoostSummary.rows(equippedItems: [], liftingXPMultiplier: outfit).map(\.text)
        strings += EquipmentCatalog.activeEffects(for: .chest, equippedItemIDs: [], liftingXPMultiplier: outfit).flatMap { [$0.title, $0.detail] }
        strings += OutfitCopy.guide()
        let raised: [SkillGearBoost] = [.init(skill: .prayer, activity: nil, multiplier: 1.18),
                                        .init(skill: .endurance, activity: .swimming, multiplier: 1.1)]
        strings += EquipmentBoostSummary.rows(equippedItems: [], skillGear: raised).map(\.text)
        for skill in [Skill.prayer, .endurance] {
            strings += EquipmentCatalog.activeEffects(for: skill, equippedItemIDs: [], skillGear: raised).flatMap { [$0.title, $0.detail] }
        }
        strings += SkillGearCopy.guide() + GearWearCopy.samples()
        for barbell in Barbells.all.map(\.itemID) {
            strings += EquipmentBoostSummary.rows(equippedItems: [], barbell: barbell).map(\.text)
            for skill in Skill.lifting {
                strings += EquipmentCatalog.activeEffects(for: skill, equippedItemIDs: [], barbell: barbell).flatMap { [$0.title, $0.detail] }
            }
        }
        strings += ItemCatalog.all.filter { $0.slot != nil }.flatMap {
            EquipmentBoostSummary.facts($0, liftingXPMultiplier: OutfitLadder.live.multiplier(for: $0.id), skillGear: .live)
        }
        return strings
    }
}
