import Foundation
import IronroadCore
import Testing

@Suite("Native level-up notification preview")
struct LevelUpNotificationPreviewTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"
    private static let category = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue

    @Test("Every known skill decodes from the frozen icon token", arguments: Skill.allCases)
    func knownSkill(_ skill: Skill) throws {
        let preview = try #require(Self.parse(Self.metadata(skill: skill)))
        #expect(preview.eventID == Self.eventID)
        #expect(preview.notificationID == Self.eventID + ".level." + skill.rawValue)
        #expect(preview.subject == .skill(skill))
        #expect(preview.finalLevel == 30)
        #expect(preview.title == "Level up!")
        #expect(preview.body == "Stored alert text.")
    }

    @Test("Actual JSON number bridging accepts schema 1 and refuses booleans")
    func jsonNumberBridging() throws {
        for (schema, accepted) in [("1", true), ("true", false), ("1.5", false), ("2", false)] {
            let data = Data("""
                {"schema_version":\(schema),"event_id":"\(Self.eventID)",
                 "route":"workout_outcome","icon_token":"skill.chest","level_up_version":1,
                 "notification_id":"\(Self.eventID).level.chest","final_level":30}
                """.utf8)
            let metadata = try #require(JSONSerialization.jsonObject(with: data) as? [AnyHashable: Any])
            #expect((Self.parse(metadata) != nil) == accepted)
        }
    }

    @Test("Missing, malformed and future metadata has no artwork preview")
    func invalidMetadata() {
        let invalid: [(String, [Any])] = [
            ("schema_version", [true, false, NSNumber(value: true), "1", 0, 2, 1.5, Double.infinity, NSNull()]),
            ("level_up_version", [true, false, "1", 0, 2, 1.5, NSNull()]),
            ("notification_id", [Self.eventID, Self.eventID + ".level.triceps", "../chest", 1, NSNull()]),
            ("final_level", [true, false, "30", 0, 100, 30.5, Double.infinity, NSNull()]),
            ("event_id", ["", "evt_0123", "EVT_0123456789abcdef0123456789abcdef",
                "evt_0123456789ABCDEF0123456789ABCDEF", "../skill.chest", 1, NSNull()]),
            ("route", ["", "skills", "https://example.invalid", 1, NSNull()]),
            ("icon_token", ["", "adventureLog", "chest", "skill.Chest", "skill.unknown",
                "skill.chest/image.png", "skill../chest", "skill.fitness", "Fitness", 1, NSNull()])
        ]
        for (key, values) in invalid {
            var missing = Self.metadata()
            missing.removeValue(forKey: key)
            #expect(Self.parse(missing) == nil)
            for value in values {
                var metadata = Self.metadata()
                metadata[key] = value
                #expect(Self.parse(metadata) == nil)
            }
        }
    }

    @Test("Summary, correction and unknown categories cannot borrow skill art")
    func otherCategories() {
        for category in ["", "IRONROAD_LEVEL_UP_V2", "levelUp",
            WorkoutOutcomeCategoryIdentifier.workoutSummary.rawValue,
            WorkoutOutcomeCategoryIdentifier.correction.rawValue,
            WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue,
            WorkoutOutcomeCategoryIdentifier.rewardReady.rawValue] {
            #expect(Self.parse(Self.metadata(), category: category) == nil)
        }
    }

    @Test("Text keeps its exact value within UTF-8 bounds")
    func boundedExactText() throws {
        let title = String(repeating: "é", count: 64)
        let body = String(repeating: "🟦", count: 128)
        let boundary = try #require(Self.parse(Self.metadata(), title: title, body: body))
        #expect(boundary.title == title)
        #expect(boundary.body == body)
        #expect(Self.parse(Self.metadata(), title: title + "x") == nil)
        #expect(Self.parse(Self.metadata(), body: body + "x") == nil)
        let spaces = try #require(Self.parse(Self.metadata(), title: " Level up! ", body: " Stored copy. "))
        #expect(spaces.title == " Level up! ")
        #expect(spaces.body == " Stored copy. ")
    }

    @Test("Empty, whitespace-only and control-bearing text falls back")
    func invalidText() {
        for text in ["", "  ", "\u{00A0}", "bad\ncopy", "bad\tcopy", "bad\u{0000}copy", "bad\u{007F}copy"] {
            #expect(Self.parse(Self.metadata(), title: text) == nil)
            #expect(Self.parse(Self.metadata(), body: text) == nil)
        }
    }

    @Test("Copy and unrelated numeric fields cannot choose a skill or supply progression")
    func metadataIsOnlyPreview() throws {
        var metadata = Self.metadata(skill: .back)
        metadata["xp"] = 999_999
        metadata["level"] = 99
        metadata["seen_at"] = "untrusted"
        let preview = try #require(Self.parse(metadata, body: "Chest is now level 99."))
        #expect(preview.subject == .skill(.back))
        #expect(preview.finalLevel == 30)
        #expect(preview.body == "Chest is now level 99.")
        metadata.removeValue(forKey: "icon_token")
        #expect(Self.parse(metadata, body: "Chest is now level 99.") == nil)
    }

    @Test("The Fitness headline decodes from its own token and identity")
    func fitnessSubject() throws {
        var metadata = Self.metadata()
        metadata["icon_token"] = WorkoutOutcomeIconToken.fitness.rawValue
        metadata["notification_id"] = Self.eventID + ".level.fitness"
        let preview = try #require(Self.parse(metadata, body: "Your Fitness level is now 30."))
        #expect(preview.subject == .fitness)
        #expect(preview.subject.skill == nil)
        #expect(preview.subject.displayName == "Power")
        #expect(preview.body == "Your Fitness level is now 30.", "Frozen legacy copy survives the rename")
        #expect(preview.notificationID == Self.eventID + ".level.fitness")
        #expect(preview.finalLevel == 30)
        // A skill identity cannot borrow the Fitness art, nor the reverse.
        metadata["notification_id"] = Self.eventID + ".level.chest"
        #expect(Self.parse(metadata) == nil)
        var skillWithFitnessID = Self.metadata(skill: .chest)
        skillWithFitnessID["notification_id"] = Self.eventID + ".level.fitness"
        #expect(Self.parse(skillWithFitnessID) == nil)
        #expect(LevelUpSubject(rawValue: "fitness") == .fitness)
        #expect(LevelUpSubject(rawValue: "chest") == .skill(.chest))
        #expect(LevelUpSubject(rawValue: "Fitness") == nil)
        #expect(LevelUpSubject.allCases.last == .fitness)
        #expect(LevelUpSubject.allCases.count == Skill.allCases.count + 1)
    }

    @Test("An old aggregate alert cannot opt into a per-skill congratulations")
    func legacyAggregateFallsBack() {
        let legacy: [AnyHashable: Any] = ["schema_version": 1, "event_id": Self.eventID,
            "route": "workout_outcome", "icon_token": "skill.chest"]
        #expect(Self.parse(legacy, title: "30 levels gained!", body: "Chest 1 → 30 · Triceps 1 → 2.") == nil)
    }

    @Test("JSON final-level values are bounded integers, never booleans")
    func finalLevelJSONBridging() throws {
        for (level, accepted) in [("1", true), ("30", true), ("99", true), ("true", false),
                                  ("false", false), ("30.5", false), ("0", false), ("100", false)] {
            let data = Data("""
                {"schema_version":1,"event_id":"\(Self.eventID)","route":"workout_outcome",
                 "icon_token":"skill.chest","level_up_version":1,
                 "notification_id":"\(Self.eventID).level.chest","final_level":\(level)}
                """.utf8)
            let metadata = try #require(JSONSerialization.jsonObject(with: data) as? [AnyHashable: Any])
            #expect((Self.parse(metadata) != nil) == accepted)
        }
    }

    private static func metadata(skill: Skill = .chest) -> [AnyHashable: Any] {
        ["schema_version": 1, "event_id": eventID, "route": "workout_outcome",
         "icon_token": WorkoutOutcomeIconToken.skill(skill).rawValue, "level_up_version": 1,
         "notification_id": eventID + ".level." + skill.rawValue, "final_level": 30]
    }

    private static func parse(
        _ userInfo: [AnyHashable: Any], title: String = "Level up!", body: String = "Stored alert text.",
        category: String = category
    ) -> LevelUpNotificationPreview? {
        LevelUpNotificationPreview.parse(userInfo: userInfo, title: title, body: body, categoryIdentifier: category)
    }
}

/// The lighter, artwork-only preview the notification service extension uses
/// to decide whether to attach bundled pixel art (`nt-decay-warning-ux`, D2).
/// It accepts both a level-up notice and an Atrophy warning — neither of
/// which need the level-up-only fields `LevelUpNotificationPreview` requires
/// — and fails closed for everything else, the same as that stricter type.
@Suite("Notification artwork preview")
struct NotificationArtworkPreviewTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("A per-skill level-up push and a decay warning push both resolve their skill's art")
    func artworkCategoriesResolveSubject() {
        let base: [AnyHashable: Any] = ["schema_version": 1, "route": "workout_outcome", "icon_token": "skill.chest"]
        // Level-up needs `level_up_version`: without it, this is the legacy
        // pre-schema aggregate shape (below), not a per-skill notice.
        var levelUp = base; levelUp["level_up_version"] = 1
        #expect(NotificationArtworkPreview.parse(
            userInfo: levelUp, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
        )?.subject == .skill(.chest))
        // Decay never carries `level_up_version` at all, and still resolves.
        #expect(NotificationArtworkPreview.parse(
            userInfo: base, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        )?.subject == .skill(.chest))
    }

    @Test("A pre-schema aggregate level-up alert has no single subject to show art for")
    func legacyAggregateLevelUpHasNoArtwork() {
        // Same shape a pre-`nt-level-up-art-payload` alert covering several
        // skills at once would carry: no `level_up_version` at all.
        let legacy: [AnyHashable: Any] = ["schema_version": 1, "route": "workout_outcome", "icon_token": "skill.chest"]
        #expect(NotificationArtworkPreview.parse(
            userInfo: legacy, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
        ) == nil)
    }

    @Test("A decay warning needs none of the level-up-only fields")
    func decayWarningNeedsNoLevelUpFields() {
        let metadata: [AnyHashable: Any] = ["schema_version": 1, "event_id": Self.eventID,
            "route": "workout_outcome", "icon_token": "skill.biceps"]
        let preview = NotificationArtworkPreview.parse(
            userInfo: metadata, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        )
        #expect(preview?.subject == .skill(.biceps))
    }

    @Test("Categories not reviewed for bundled art, and malformed metadata, resolve to nothing")
    func otherCategoriesAndMalformedMetadataFailClosed() {
        let metadata: [AnyHashable: Any] = ["schema_version": 1, "route": "workout_outcome", "icon_token": "skill.chest"]
        for category in [WorkoutOutcomeCategoryIdentifier.workoutSummary, .correction, .rewardReady,
                         .equipmentFound, .visitorArrival] {
            #expect(NotificationArtworkPreview.parse(userInfo: metadata, categoryIdentifier: category.rawValue) == nil)
        }
        #expect(NotificationArtworkPreview.parse(
            userInfo: metadata, categoryIdentifier: "IRONROAD_DECAY_WARNING_V2"
        ) == nil)

        var missingSchema = metadata; missingSchema.removeValue(forKey: "schema_version")
        #expect(NotificationArtworkPreview.parse(
            userInfo: missingSchema, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        ) == nil)

        var wrongRoute = metadata; wrongRoute["route"] = "skills"
        #expect(NotificationArtworkPreview.parse(
            userInfo: wrongRoute, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        ) == nil)

        var booleanSchema = metadata; booleanSchema["schema_version"] = true
        #expect(NotificationArtworkPreview.parse(
            userInfo: booleanSchema, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        ) == nil)

        var unknownIcon = metadata; unknownIcon["icon_token"] = "skill.unknown"
        #expect(NotificationArtworkPreview.parse(
            userInfo: unknownIcon, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        ) == nil)

        var adventureLog = metadata; adventureLog["icon_token"] = "adventureLog"
        #expect(NotificationArtworkPreview.parse(
            userInfo: adventureLog, categoryIdentifier: WorkoutOutcomeCategoryIdentifier.decayWarning.rawValue
        ) == nil)
    }
}
