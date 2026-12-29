import Foundation
import Testing

@testable import IronroadCore

@Suite("Workout outcome presentation")
struct WorkoutOutcomePresentationTests {
    @Test("Equipment notices have their own category, action and saved find route")
    func equipmentFoundRoute() throws {
        let id = "evt_0123456789abcdef0123456789abcdef"
        let notice = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .equipmentFound, categoryIdentifier: .equipmentFound,
            title: "Item found", body: "Road Amulet", iconToken: .adventureLog,
            actionIdentifier: .viewEquipment, actionTitle: "View item", route: .workoutOutcome
        )
        #expect(try notice.validated() == notice)
        #expect(WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue == "IRONROAD_EQUIPMENT_FOUND_V1")
        #expect(WorkoutOutcomeActionIdentifier.viewEquipment.rawValue == "VIEW_EQUIPMENT")
        #expect(EquipmentDiscoveryNotificationRoute.parse(
            schemaVersion: 1, route: "workout_outcome", category: "IRONROAD_EQUIPMENT_FOUND_V1", eventID: id
        ) == id)
        #expect(EquipmentDiscoveryNotificationRoute.parse(
            schemaVersion: 1, route: "workout_outcome", category: "IRONROAD_REWARD_READY_V1", eventID: id
        ) == nil)
        #expect(EquipmentDiscoveryNotificationRoute.parse(
            schemaVersion: 1, route: "workout_outcome", category: "IRONROAD_EQUIPMENT_FOUND_V1", eventID: "../bad"
        ) == nil)
    }
    @Test("Diary tier notices have their own category, action and route, and reject the outcome route")
    func diaryTierRoute() throws {
        let notice = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .diaryTier, categoryIdentifier: .diaryTier,
            title: "Barbell Diary: Medium complete",
            body: "Congratulations! You have completed all of the medium tasks in the Barbell Diary. "
                + "Your Standard Lamp is ready to claim.",
            iconToken: .adventureLog, actionIdentifier: .viewDiary, actionTitle: "View diary", route: .diaryTier
        )
        #expect(try notice.validated() == notice)
        #expect(WorkoutOutcomeCategoryIdentifier.diaryTier.rawValue == "IRONROAD_DIARY_TIER_V1")
        #expect(WorkoutOutcomeActionIdentifier.viewDiary.rawValue == "VIEW_DIARY")
        #expect(WorkoutOutcomePresentationRouteToken.diaryTier.rawValue == "diary_tier")

        let wrongRoute = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .diaryTier, categoryIdentifier: .diaryTier,
            title: "Barbell Diary: Medium complete", body: "Your Standard Lamp is ready to claim.",
            iconToken: .adventureLog, actionIdentifier: .viewDiary, actionTitle: "View diary", route: .workoutOutcome
        )
        #expect(throws: WorkoutOutcomeContentError.inconsistentPresentation) { try wrongRoute.validated() }

        let wrongAction = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .diaryTier, categoryIdentifier: .diaryTier,
            title: "Barbell Diary: Medium complete", body: "Your Standard Lamp is ready to claim.",
            iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View diary", route: .diaryTier
        )
        #expect(throws: WorkoutOutcomeContentError.inconsistentPresentation) { try wrongAction.validated() }
    }

    @Test("The `\"ironroad\"` diary tier payload round-trips through JSON exactly")
    func diaryTierPushPayloadRoundTrips() throws {
        let tierPayload = DiaryTierPushPayload(diary: "barbell", tier: .medium, diaryComplete: false)
        let tierData = try APIJSONCoding.encode(tierPayload)
        let decodedTier = try APIJSONCoding.decode(DiaryTierPushPayload.self, from: tierData)
        #expect(decodedTier == tierPayload)
        #expect(decodedTier.kind == "diaryTier")
        #expect(decodedTier.diary == "barbell")
        #expect(decodedTier.tier == "medium")
        #expect(decodedTier.diaryComplete == false)

        let diaryPayload = DiaryTierPushPayload(diary: "barbell", tier: .elite, diaryComplete: true)
        let diaryData = try APIJSONCoding.encode(diaryPayload)
        let decodedDiary = try APIJSONCoding.decode(DiaryTierPushPayload.self, from: diaryData)
        #expect(decodedDiary == diaryPayload)
        #expect(decodedDiary.diaryComplete == true)

        let object = try JSONSerialization.jsonObject(with: diaryData) as? [String: Any]
        #expect(object?["kind"] as? String == "diaryTier")
        #expect(object?["diary"] as? String == "barbell")
        #expect(object?["tier"] as? String == "elite")
        #expect(object?["diaryComplete"] as? Bool == true)
    }

    @Test("The fresh bench fixture uses one frozen multi-level presentation")
    func benchFixture() throws {
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(
                workoutTitle: "Workout",
                totalXP: 497.5621736206198,
                skillAwards: [
                    .init(skill: .chest, xpAwarded: 374.10689745911264, totalXPBefore: 0, totalXPAfter: 374.10689745911264, levelBefore: 1, levelAfter: 4),
                    .init(skill: .triceps, xpAwarded: 123.45527616150717, totalXPBefore: 0, totalXPAfter: 123.45527616150717, levelBefore: 1, levelAfter: 2)
                ],
                reward: nil
            ),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )

        #expect(result.isPushEligible)
        #expect(result.presentation.title == "4 levels gained!")
        #expect(result.presentation.body == "Chest 1 → 4 · Triceps 1 → 2 · +498 XP.")
        #expect(result.presentation.categoryIdentifier == .levelUp)
        #expect(result.presentation.contentVersion == 1)
    }

    @Test("Summary and zero XP copy are selected deterministically")
    func summaries() throws {
        let summary = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Morning Run", totalXP: 1_234.9, skillAwards: [], reward: nil),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(summary.presentation.title == "Scored")
        #expect(summary.presentation.body == "+1,235 XP from Morning Run.")

        let zero = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Mystery session", totalXP: 0, skillAwards: [], reward: nil),
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(zero.presentation.title == "Checked")
        #expect(zero.presentation.body == "No XP was awarded for Mystery session. Open the log to see why.")
    }

    /// The page of a workout rounds to the nearest. Rounded down here, its
    /// notification said one XP less.
    @Test("Every sentence shows the XP that the pages show", arguments: [0.75, 1.5, 2.5, 497.56, 16_434.61, 16_434.4])
    func sameFigureAsThePages(xp: Double) throws {
        let levelUp = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: xp, totalXPBefore: 0, totalXPAfter: xp, levelBefore: 1, levelAfter: 4)
        for content in [EnglishWorkoutOutcomeContentV1(), EnglishWorkoutOutcomeContentV3()] as [any WorkoutOutcomeContentProviding] {
            for facts in [
                WorkoutOutcomePresentationFacts(workoutTitle: "Leg day", totalXP: xp, skillAwards: [], reward: nil),
                WorkoutOutcomePresentationFacts(workoutTitle: "Leg day", totalXP: xp, skillAwards: [levelUp], reward: nil),
                WorkoutOutcomePresentationFacts(workoutTitle: "Leg day", totalXP: xp, skillAwards: [], reward: .sealed(dropID: "drop", clueCasket: false))
            ] {
                let body = try WorkoutOutcomePresenter.make(facts: facts, preferences: .defaults, content: content).presentation.body
                #expect(body.replacingOccurrences(of: "+", with: " ").contains(" \(XPFormat.whole(xp)) XP")
                        || body.hasPrefix("\(XPFormat.whole(xp)) XP"), "\(body)")
            }
        }
    }

    /// Each is paid under an id of its own, so the workout's own XP leaves it out. The
    /// result's pages show the workout's own, so the sentence says where the rest came from.
    @Test("A sentence about a workout counts the runs, rides and rows inside it")
    func activitiesInside() throws {
        func sentence(own: Double, inside: Double, _ activities: [ActivityType], levels: [Skill] = [],
                      loot: Bool = false) throws -> WorkoutOutcomePresentationResult {
            let awards = levels.map {
                WorkoutOutcomeSkillAward(skill: $0, xpAwarded: own, totalXPBefore: 0, totalXPAfter: own, levelBefore: 1, levelAfter: 4)
            }
            return try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: "Evening session", totalXP: own, skillAwards: awards,
                             reward: loot ? .sealed(dropID: "w1") : nil, activityXP: inside, activities: activities),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV3())
        }
        let mixed = try sentence(own: 1_402.4, inside: 742.4, [.rowing])
        #expect(mixed.presentation.title == "Scored")
        #expect(mixed.presentation.body == "2,145 XP earned from Evening session (742 from Rowing). Current stats updated.")
        #expect(try sentence(own: 1_402, inside: 743, [.rowing], loot: true).presentation.body
                == "2,145 XP earned from Evening session (743 from Rowing). A loot box is waiting.")
        #expect(try sentence(own: 1_402, inside: 743, [.rowing], levels: [.chest]).presentation.body
                == "Chest is now level 4. 2,145 XP earned from Evening session (743 from Rowing).")
        #expect(try sentence(own: 1_402, inside: 743, [.rowing], levels: [.chest, .triceps]).presentation.body
                == "Chest 1 → 4 · Triceps 1 → 4 · 2,145 XP earned (743 from Rowing).")

        // Named once each, and counted when there are too many to name.
        #expect(try sentence(own: 1_402, inside: 1_243, [.rowing, .running, .rowing]).presentation.body
                == "2,645 XP earned from Evening session (1,243 from Rowing and Running). Current stats updated.")
        #expect(try sentence(own: 1_402, inside: 1_900, [.rowing, .running, .cycling, .running]).presentation.body
                == "3,302 XP earned from Evening session (1,900 from 4 activities). Current stats updated.")

        // Nothing but a row: scored, never "No XP was awarded", and worth a notification.
        let rowOnly = try sentence(own: 0, inside: 743, [.rowing])
        #expect(rowOnly.presentation.title == "Scored" && rowOnly.isPushEligible)
        #expect(rowOnly.presentation.body == "743 XP earned from Evening session. Current stats updated.")
        // A row that paid nothing changes nothing.
        #expect(try sentence(own: 1_402, inside: 0, [.rowing]).presentation.body
                == "1,402 XP earned from Evening session. Current stats updated.")
        #expect(try sentence(own: 0, inside: 0, [.rowing]).presentation.title == "Checked")
    }

    /// Apple Health's copy was paid and announced on its own, and stands on its own in the Log.
    @Test("A workout of nothing but a row Apple Health sent first says so, without an alert")
    func activitiesSentBefore() throws {
        func result(own: Double = 0, _ activities: [ActivityType], levels: [Skill] = []) throws -> WorkoutOutcomePresentationResult {
            let progression = WorkoutOutcomeProgressionSnapshot(asOf: Date(timeIntervalSince1970: 0), skills: Skill.allCases.map {
                .init(skill: $0, totalXPBefore: 100, totalXPAfter: levels.contains($0) ? 400 : 100,
                      levelBefore: 1, levelAfter: levels.contains($0) ? 4 : 1)
            })
            return try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: "Evening session", totalXP: own, skillAwards: [], reward: nil,
                             progression: progression, forged: 0, sentBefore: activities),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV3())
        }
        let row = try result([.rowing])
        #expect(row.presentation.title == "Checked" && !row.isPushEligible)
        #expect(row.presentation.body == "Apple Health had already sent the rowing in Evening session, so nothing is counted twice.")
        #expect(try result([.rowing, .running]).presentation.body
                == "Apple Health had already sent the rowing and running in Evening session, so nothing is counted twice.")
        #expect(try result([.rowing, .running, .cycling]).presentation.body
                == "Apple Health had already sent the 3 activities in Evening session, so nothing is counted twice.")
        // Beside sets, the sentence is about the sets.
        #expect(try result(own: 1_402, [.rowing]).presentation.body
                == "1,402 XP earned from Evening session. Current stats updated.")
        // Hevy's copy can raise what the row pays. A level reached that way is news, but not "0 XP earned".
        let level = try result([.rowing], levels: [.chest])
        #expect(level.presentation.body == "Chest is now level 4." && level.isPushEligible)
        #expect(try result([.rowing], levels: [.chest, .triceps]).presentation.body == "Chest 1 → 4 · Triceps 1 → 4.")
    }

    /// The iPhone's forge shows only what the sets forged, just before this sentence.
    @Test("A sentence says how many of the Kinetics came from a run, ride or row")
    func kineticsFromActivities() throws {
        func ending(own: Int64?, inside: Int64, xp: Double = 1_402) throws -> String {
            let body = try WorkoutOutcomePresenter.make(
                facts: .init(workoutTitle: "Evening session", totalXP: xp, skillAwards: [], reward: nil, forged: own,
                             activityXP: 743, activityForged: inside, activities: [.rowing]),
                preferences: .defaults, content: EnglishWorkoutOutcomeContentV3()).presentation.body
            return String(try #require(body.range(of: "Current stats updated.").map { body[$0.upperBound...] }))
        }
        #expect(try ending(own: 14, inside: 7) == " Forged 21 Kinetics (7 from Rowing).")
        #expect(try ending(own: 0, inside: 1) == " Forged 1 Kinetics (1 from Rowing).")
        #expect(try ending(own: 14, inside: 0) == " Forged 14 Kinetics.")
        #expect(try ending(own: 0, inside: 1, xp: 0) == " Forged 1 Kinetics.")
        #expect(try ending(own: 0, inside: 0) == "")
        #expect(try ending(own: nil, inside: 0) == "")
    }

    @Test("Preferences control interruption without removing stored presentation")
    func preferences() throws {
        let disabled = NotificationPreferenceSet(
            workoutSummaries: false,
            levelUps: false,
            lootReady: false,
            zeroXPDiagnostics: false,
            decayWarnings: false,
            bonusEvents: false
        )
        let result = try WorkoutOutcomePresenter.make(
            facts: .init(workoutTitle: "Workout", totalXP: 12, skillAwards: [], reward: nil),
            preferences: disabled,
            content: EnglishWorkoutOutcomeContentV1()
        )
        #expect(!result.isPushEligible)
        #expect(result.presentation.title == "Scored")
    }

    @Test("Deep links accept only the canonical event grammar")
    func routeParsing() {
        #expect(
            WorkoutOutcomeRoute.parse(URL(string: "ironroad://outcomes/evt_0123456789abcdef0123456789abcdef")!)
                == .workoutOutcome(eventID: "evt_0123456789abcdef0123456789abcdef")
        )
        #expect(WorkoutOutcomeRoute.parse(URL(string: "https://evil.invalid/outcomes/evt_0123456789abcdef0123456789abcdef")!) == .inbox)
        #expect(WorkoutOutcomeRoute.parse(URL(string: "ironroad://skills/chest")!) == .inbox)
    }

    @Test("A replacement catalogue affects only newly presented outcomes")
    func injectedProvider() throws {
        let facts = WorkoutOutcomePresentationFacts(
            workoutTitle: "Workout",
            totalXP: 12,
            skillAwards: [],
            reward: nil
        )
        let old = try WorkoutOutcomePresenter.make(
            facts: facts,
            preferences: .defaults,
            content: EnglishWorkoutOutcomeContentV1()
        ).presentation
        let new = try WorkoutOutcomePresenter.make(
            facts: facts,
            preferences: .defaults,
            content: FixtureContentProvider()
        ).presentation

        #expect(old.contentVersion == 1)
        #expect(new.contentVersion == 2)
        #expect(old.title == "Scored")
        #expect(new.title == "Future wording")
        #expect(try APIJSONCoding.encode(old) == APIJSONCoding.encode(old))
    }
}

private struct FixtureContentProvider: WorkoutOutcomeContentProviding {
    let contentVersion = 2

    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent {
        WorkoutOutcomeContent(
            title: "Future wording",
            body: "Stored for this outcome only.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout"
        )
    }
}
