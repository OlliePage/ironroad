import APNS
import APNSCore
import Foundation
import IronroadCore
import IronroadServer
import Testing

@testable import APNsKit

@Suite("APNs push provider")
struct APNsPushProviderTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"
    private static let terminalAt = Date(timeIntervalSince1970: 1_780_000_000)
    private static let expiration = terminalAt.addingTimeInterval(86_400)

    @Test("A claim maps to one exact visible-alert request")
    func requestMapping() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let result = await APNsPushProvider(pool: pool).send(Self.claim())

        #expect(result == .accepted)
        let requests = await sandbox.recordedRequests()
        let request = try #require(requests.first)
        #expect(requests.count == 1)
        #expect(await production.recordedRequests().isEmpty)
        #expect(request.method == "POST")
        #expect(request.path == "/3/device/01020304")
        #expect(request.headers == [
            "apns-topic": "uk.co.ollie.ironroad",
            "apns-push-type": "alert",
            "apns-priority": "10",
            "apns-expiration": String(Int(Self.expiration.timeIntervalSince1970)),
            "apns-id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            "apns-collapse-id": Self.eventID
        ])
        // The struct field the real transport actually reads (blocker,
        // review 25 Sep): a visible alert must go out at priority 10.
        #expect(request.priority == 10)
        let wireRequest = APNSwiftTransport.makeWireRequest(request)
        #expect(wireRequest.pushType == .alert)
        #expect(wireRequest.priority == .immediately)
        #expect(request.body.count <= APNsPushProvider.maximumPayloadBytes)

        let root = try #require(
            JSONSerialization.jsonObject(with: request.body) as? [String: Any]
        )
        #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route", "icon_token"])
        #expect(root["schema_version"] as? Int == 1)
        #expect(root["event_id"] as? String == Self.eventID)
        #expect(root["route"] as? String == "workout_outcome")
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(Set(aps.keys) == ["alert", "category", "mutable-content"])
        #expect(aps["category"] as? String == "IRONROAD_LEVEL_UP_V1")
        #expect(aps["mutable-content"] as? Int == 1)
        #expect(root["icon_token"] as? String == "skill.chest")
        let alert = try #require(aps["alert"] as? [String: Any])
        #expect(alert as NSDictionary == [
            "title": "Level up!",
            "body": "Chest reached level 12 · +497 XP."
        ] as NSDictionary)

        let description = String(describing: request)
        #expect(!description.contains("01020304"))
        #expect(!description.contains("Level up!"))
        await pool.shutdown()
    }

    @Test("A diary tier claim nests the exact ironroad payload contract alongside the ordinary aps alert")
    func diaryTierRequestMapping() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let diaryPayload = DiaryTierPushPayload(diary: "barbell", tier: .medium, diaryComplete: false)
        let claim = Self.claim(presentation: Self.diaryTierPresentation(), diaryTierNotification: diaryPayload)
        let result = await APNsPushProvider(pool: pool).send(claim)
        #expect(result == .accepted)

        let requests = await sandbox.recordedRequests()
        let request = try #require(requests.first)
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route", "ironroad"])
        #expect(root["route"] as? String == "diary_tier")
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(aps["category"] as? String == "IRONROAD_DIARY_TIER_V1")
        #expect(aps["mutable-content"] == nil)
        let alert = try #require(aps["alert"] as? [String: Any])
        #expect(alert["title"] as? String == "Barbell Diary: Medium complete")

        let ironroad = try #require(root["ironroad"] as? [String: Any])
        #expect(Set(ironroad.keys) == ["kind", "diary", "tier", "diaryComplete"])
        #expect(ironroad["kind"] as? String == "diaryTier")
        #expect(ironroad["diary"] as? String == "barbell")
        #expect(ironroad["tier"] as? String == "medium")
        #expect(ironroad["diaryComplete"] as? Bool == false)
        await pool.shutdown()
    }

    @Test("A planner nudge carries the screen to open under plan_nudge, beside the ordinary alert")
    func planNudgeRequestMapping() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .planNudge, categoryIdentifier: .planNudge, title: "Push A today",
            body: "Three skills are ready to level.", iconToken: .skill(.chest), actionIdentifier: .viewPlan,
            actionTitle: "View plan", route: .planNudge)
        let nudge = XPForecastNudgePushPayload(nudge: .trainingDay, day: "2026-10-05", planID: "plan-01")
        let result = await APNsPushProvider(pool: pool).send(Self.claim(presentation: presentation, planNudge: nudge))
        #expect(result == .accepted)

        let request = try #require(await sandbox.recordedRequests().first)
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route", "plan_nudge"])
        #expect(root["route"] as? String == "plan_nudge")
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(aps["category"] as? String == "IRONROAD_PLAN_NUDGE_V1")
        let payload = try #require(root["plan_nudge"] as? [String: Any])
        #expect(payload["nudge"] as? String == "trainingDay")
        #expect(payload["day"] as? String == "2026-10-05")
        #expect(payload["planID"] as? String == "plan-01")
        await pool.shutdown()
    }

    @Test("A planner nudge without its payload, or a payload on another kind, never reaches transport")
    func planNudgeMismatchRejected() async throws {
        let sandbox = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let provider = APNsPushProvider(pool: pool)
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .planNudge, categoryIdentifier: .planNudge, title: "Push A today",
            body: "Three skills are ready to level.", iconToken: .adventureLog, actionIdentifier: .viewPlan,
            actionTitle: "View plan", route: .planNudge)
        let nudge = XPForecastNudgePushPayload(nudge: .trainingDay, day: "2026-10-05", planID: nil)
        #expect(await provider.send(Self.claim(presentation: presentation)) != .accepted)
        #expect(await provider.send(Self.claim(planNudge: nudge)) != .accepted)
        #expect(await sandbox.recordedRequests().isEmpty)
        await pool.shutdown()
    }

    @Test("An ordinary (non-diary) claim never carries the ironroad key")
    func nonDiaryClaimOmitsIronroadKey() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        _ = await APNsPushProvider(pool: pool).send(Self.claim())
        let request = try #require(await sandbox.recordedRequests().first)
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(root["ironroad"] == nil)
        await pool.shutdown()
    }

    @Test("A silent quiet-hours claim maps to an invisible, content-available background push")
    func silentBackgroundRequestMapping() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let claim = Self.claim(intent: .silentBackground)
        let result = await APNsPushProvider(pool: pool).send(claim)
        #expect(result == .accepted)

        let request = try #require(await sandbox.recordedRequests().first)
        #expect(request.headers == [
            "apns-topic": "uk.co.ollie.ironroad",
            "apns-push-type": "background",
            "apns-priority": "5",
            "apns-expiration": String(Int(Self.expiration.timeIntervalSince1970)),
            "apns-id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            "apns-collapse-id": Self.eventID
        ])
        // Blocker (review, 25 Sep): the struct field the real
        // `APNSwiftTransport` reads had stayed hard-coded to the alert
        // priority regardless of this header, so every background push went
        // out at priority 10 — which Apple's own docs call an error for
        // `apns-push-type: background`. This checks the field the headers
        // dictionary above cannot stand in for, and the actual `APNSRequest`
        // the transport builds from it.
        #expect(request.priority == 5)
        let wireRequest = APNSwiftTransport.makeWireRequest(request)
        #expect(wireRequest.pushType == .background)
        #expect(wireRequest.priority == .consideringDevicePower)

        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        // schema_version/event_id/route are exactly what an open or
        // backgrounded app needs to fetch and react; no alert content ships.
        #expect(root["schema_version"] as? Int == 1)
        #expect(root["event_id"] as? String == Self.eventID)
        #expect(root["route"] as? String == "workout_outcome")
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(Set(aps.keys) == ["category", "content-available"])
        #expect(aps["content-available"] as? Int == 1)
        #expect(aps["alert"] == nil)
        #expect(aps["mutable-content"] == nil)
        await pool.shutdown()
    }

    @Test("Existing aggregates preserve frozen wire and use ordinary-preview fallback", arguments: PushPlatform.allCases)
    func frozenArtworkAndLegacyEnvelope(_ platform: PushPlatform) throws {
        // Deliberately disagree with the words: artwork comes from the stored
        // icon, never from parsing copy or recomputing the biggest skill.
        let presentation = Self.presentation(icon: .skill(.forearms))
        let claim = Self.claim(platform: platform, presentation: presentation)
        let request = try APNsPushProvider.makeRequest(claim)
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        let aps = try #require(root["aps"] as? [String: Any])
        let alert = try #require(aps["alert"] as? [String: String])
        #expect(root["icon_token"] as? String == "skill.forearms")
        if platform == .ios {
            #expect(aps["mutable-content"] as? Int == 1)
        } else {
            #expect(Set(aps.keys) == ["alert", "category"])
        }
        #expect(alert["title"] == presentation.title)
        #expect(alert["body"] == presentation.body)
        #expect(aps["category"] as? String == presentation.categoryIdentifier.rawValue)
        #expect(request.headers["apns-topic"] == platform.topic)
        #expect(request.headers["apns-expiration"] == String(Int(Self.expiration.timeIntervalSince1970)))
        #expect(request.headers["apns-collapse-id"] == claim.collapseID)
        #expect(request.headers["apns-id"] == claim.apnsID.uuidString.lowercased())

        // A client that only knows the original v1 envelope still decodes it.
        let old = try JSONDecoder().decode(LegacyEnvelope.self, from: request.body)
        #expect(old.schemaVersion == 1)
        #expect(old.eventID == claim.eventID)
        #expect(old.route == presentation.route.rawValue)
        let title = try #require(alert["title"])
        let body = try #require(alert["body"])
        let category = try #require(aps["category"] as? String)
        #expect(LevelUpNotificationPreview.parse(userInfo: root,
            title: title, body: body, categoryIdentifier: category) == nil)
        #expect(root["level_up_version"] == nil)
        #expect(root["notification_id"] == nil)
        #expect(root["final_level"] == nil)
    }

    @Test("A Fitness notice carries its own icon token and the iPhone attachment flag", arguments: PushPlatform.allCases)
    func fitnessNoticeRequest(_ platform: PushPlatform) throws {
        let notice = try LevelUpNotificationContent.make(eventID: Self.eventID, subject: .fitness, finalLevel: 5)
        let claim = Self.claim(platform: platform, collapseID: notice.notificationID,
            presentation: Self.noticePresentation(notice), notice: notice)
        let request = try APNsPushProvider.makeRequest(claim)
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(root["icon_token"] as? String == "fitness")
        #expect(root["notification_id"] as? String == Self.eventID + ".level.fitness")
        #expect(root["final_level"] as? Int == 5)
        let aps = try #require(root["aps"] as? [String: Any])
        let alert = try #require(aps["alert"] as? [String: String])
        #expect(alert == ["title": "Congratulations!", "body": "Your Power level is now 5."])
        #expect(aps["mutable-content"] as? Int == (platform == .ios ? 1 : nil))
        #expect(request.headers["apns-collapse-id"] == notice.notificationID)
        let preview = LevelUpNotificationPreview.parse(userInfo: root, title: try #require(alert["title"]),
            body: try #require(alert["body"]), categoryIdentifier: try #require(aps["category"] as? String))
        #expect(preview?.subject == .fitness)
        // A stored skill presentation cannot be sent under a Fitness identity.
        let mismatched = Self.claim(platform: platform, collapseID: notice.notificationID,
            presentation: Self.noticePresentation(try LevelUpNotificationContent.make(
                eventID: Self.eventID, skill: .chest, finalLevel: 5)), notice: notice)
        #expect(throws: APNsProviderRequestError.invalidDelivery) { try APNsPushProvider.makeRequest(mismatched) }
    }

    @Test("Two final-level notices keep distinct APNs identities and one canonical route", arguments: PushPlatform.allCases)
    func perSkillRequests(_ platform: PushPlatform) throws {
        let notices = try [LevelUpNotificationContent.make(eventID: Self.eventID, skill: .chest, finalLevel: 30),
                           LevelUpNotificationContent.make(eventID: Self.eventID, skill: .triceps, finalLevel: 2)]
        var requests: [APNsTransportRequest] = []
        for (index, notice) in notices.enumerated() {
            let apnsID = UUID(uuidString: index == 0 ? "11111111-1111-1111-1111-111111111111" : "22222222-2222-2222-2222-222222222222")!
            let claim = Self.claim(platform: platform, collapseID: notice.notificationID,
                presentation: Self.noticePresentation(notice), notice: notice, apnsID: apnsID)
            let request = try APNsPushProvider.makeRequest(claim)
            requests.append(request)
            #expect(try APNsPushProvider.makeRequest(claim) == request)
            let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route", "icon_token",
                                      "level_up_version", "notification_id", "final_level"])
            #expect(root["level_up_version"] as? Int == 1)
            #expect(root["notification_id"] as? String == notice.notificationID)
            #expect(root["final_level"] as? Int == notice.finalLevel)
            let aps = try #require(root["aps"] as? [String: Any])
            let alert = try #require(aps["alert"] as? [String: String])
            #expect(alert == ["title": "Congratulations!", "body": notice.body])
            #expect(aps["mutable-content"] as? Int == (platform == .ios ? 1 : nil))
            #expect(request.headers["apns-collapse-id"] == notice.notificationID)
            #expect(request.headers["apns-id"] == apnsID.uuidString.lowercased())
            let old = try JSONDecoder().decode(LegacyEnvelope.self, from: request.body)
            #expect(old.eventID == Self.eventID && old.route == "workout_outcome")
            let parsed = LevelUpNotificationPreview.parse(userInfo: root, title: notice.title, body: notice.body,
                categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue)
            #expect(parsed == notice)
        }
        #expect(Set(requests.compactMap { $0.headers["apns-collapse-id"] }).count == 2)
        #expect(Set(requests.compactMap { $0.headers["apns-id"] }).count == 2)
    }

    @Test("Every iPhone level-up alert lists all of the event's notices within the payload limit",
          arguments: LevelUpSubject.allCases)
    func levelUpListOnEveryPush(_ subject: LevelUpSubject) throws {
        let notices = try LevelUpSubject.allCases.map {
            try LevelUpNotificationContent.make(eventID: Self.eventID, subject: $0, finalLevel: 99)
        }
        let notice = try #require(notices.first { $0.subject == subject })
        func body(_ platform: PushPlatform, _ intent: PushDeliveryIntent = .alert,
                  notices: [LevelUpNotificationPreview]) throws -> Data {
            try APNsPushProvider.makeRequest(Self.claim(platform: platform, collapseID: notice.notificationID,
                presentation: Self.noticePresentation(notice), notice: notice, notices: notices, intent: intent)).body
        }
        let data = try body(.ios, notices: notices)
        #expect(data.count < APNsPushProvider.maximumPayloadBytes)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(LevelUpNotificationPreview.parse(userInfo: root, title: notice.title, body: notice.body,
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue) == notice)
        #expect(LevelUpNoticeList.siblings(of: notice, userInfo: root) == notices.filter { $0 != notice })
        // Nothing reads the list on Apple Watch or in a silent wake-up, and a
        // single notice has no siblings.
        for other in [try body(.watchos, notices: notices), try body(.ios, .silentBackground, notices: notices),
                      try body(.ios, notices: [notice])] {
            let root = try #require(JSONSerialization.jsonObject(with: other) as? [String: Any])
            #expect(root["level_ups"] == nil)
        }
    }

    @Test("A list too long for one push is dropped and the push's own notice still goes out")
    func oversizedLevelUpList() throws {
        let notices = try Skill.allCases.map { skill in
            let short = try LevelUpNotificationContent.make(eventID: Self.eventID, skill: skill, finalLevel: 99)
            return try #require(LevelUpNotificationPreview.parse(userInfo: LevelUpNoticeList.userInfo(for: short),
                title: short.title, body: String(repeating: "x", count: 512),
                categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue))
        }
        let notice = try #require(notices.first)
        let request = try APNsPushProvider.makeRequest(Self.claim(collapseID: notice.notificationID,
            presentation: Self.noticePresentation(notice), notice: notice, notices: notices))
        #expect(request.body.count <= APNsPushProvider.maximumPayloadBytes)
        #expect(request.message.levelUps == nil)
        #expect(request.message.notificationID == notice.notificationID)
    }

    @Test("Notices posted by the phone keep the server's quiet hours")
    func sharedQuietHours() {
        #expect(LevelUpNoticeLedger.quietStartHour == QuietHours.startHour)
        #expect(LevelUpNoticeLedger.quietEndHour == QuietHours.endHour)
    }

    @Test("Mismatched per-skill copy or collapse identity never reaches transport")
    func inconsistentPerSkillClaim() async throws {
        let notice = try LevelUpNotificationContent.make(eventID: Self.eventID, skill: .chest, finalLevel: 30)
        let transport = ScriptedAPNsTransport()
        let pool = APNsProviderPool(sandbox: transport, production: ScriptedAPNsTransport(), refreshFactory: { _ in ScriptedAPNsTransport() })
        let provider = APNsPushProvider(pool: pool)
        for claim in [Self.claim(presentation: Self.noticePresentation(notice), notice: notice),
                      Self.claim(collapseID: notice.notificationID, presentation: Self.presentation(), notice: notice)] {
            #expect(await provider.send(claim) == .permanentFailure(reason: "apns_invalid_delivery"))
        }
        #expect(await transport.recordedRequests().isEmpty)
        await pool.shutdown()
    }

    @Test("Other categories keep their original wire without celebration art", arguments: PushPlatform.allCases)
    func noArtworkForOtherCategories(_ platform: PushPlatform) throws {
        // Decay warning is deliberately absent here: it carries bundled art
        // too now (`nt-decay-warning-ux`, D2), covered by
        // `decayWarningCarriesBundledArtworkWithoutLevelUpFields` below.
        let categories: [(WorkoutOutcomePresentationCategory, WorkoutOutcomeCategoryIdentifier, WorkoutOutcomeActionIdentifier)] = [
            (.workoutSummary, .workoutSummary, .viewWorkout), (.correction, .correction, .viewLevels),
            (.rewardReady, .rewardReady, .openLoot)
        ]
        for (category, identifier, action) in categories {
            let presentation = WorkoutOutcomePresentationPayload(contentVersion: 2, category: category,
                categoryIdentifier: identifier, title: "Stored title", body: "Stored ordinary notification.",
                iconToken: .skill(.chest), actionIdentifier: action, actionTitle: "Open", route: .workoutOutcome)
            let request = try APNsPushProvider.makeRequest(Self.claim(platform: platform, presentation: presentation))
            let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            let aps = try #require(root["aps"] as? [String: Any])
            #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route"])
            #expect(Set(aps.keys) == ["alert", "category"])
            #expect(root["event_id"] as? String == Self.eventID)
            #expect(aps["category"] as? String == identifier.rawValue)
            let alert = try #require(aps["alert"] as? [String: String])
            #expect(alert == ["title": presentation.title, "body": presentation.body])
            #expect(LevelUpNotificationPreview.parse(userInfo: root, title: presentation.title,
                body: presentation.body, categoryIdentifier: identifier.rawValue) == nil)
        }
    }

    @Test("The notice of an event is still seen, and on an iPhone it also wakes the app for the lines on its icon", arguments: PushPlatform.allCases)
    func eventsWakeTheApp(_ platform: PushPlatform) throws {
        let events: [(WorkoutOutcomePresentationCategory, WorkoutOutcomeCategoryIdentifier, WorkoutOutcomeActionIdentifier, WorkoutOutcomePresentationRouteToken)] = [
            (.visitorArrival, .visitorArrival, .viewVisitor, .workoutOutcome), (.bonusWeekend, .bonusWeekend, .viewBonusWeekend, .bonusWeekend)
        ]
        for (category, identifier, action, route) in events {
            let presentation = WorkoutOutcomePresentationPayload(contentVersion: 1, category: category, categoryIdentifier: identifier,
                title: "Stored title", body: "Stored ordinary notification.", iconToken: .adventureLog, actionIdentifier: action,
                actionTitle: "Open", route: route)
            let request = try APNsPushProvider.makeRequest(Self.claim(platform: platform, presentation: presentation))
            let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            let aps = try #require(root["aps"] as? [String: Any])
            #expect(aps["content-available"] as? Int == (platform == .ios ? 1 : nil))
            #expect(Set(aps.keys).subtracting(["content-available"]) == ["alert", "category"])
            #expect(aps["alert"] as? [String: String] == ["title": presentation.title, "body": presentation.body])
            // It stays an alert to Apple: a background push is never shown.
            #expect(request.headers["apns-push-type"] == "alert" && request.headers["apns-priority"] == "10")
            #expect(APNSwiftTransport.makeWireRequest(request).pushType == .alert)
        }
    }

    @Test("Decay warning carries bundled artwork but none of the level-up-only fields (nt-decay-warning-ux, D2)", arguments: PushPlatform.allCases)
    func decayWarningCarriesBundledArtworkWithoutLevelUpFields(_ platform: PushPlatform) throws {
        let presentation = WorkoutOutcomePresentationPayload(contentVersion: 1, category: .decayWarning,
            categoryIdentifier: .decayWarning, title: "Chest is in atrophy",
            body: "Level 5 drops to 4 by Friday. Any effort that earns Chest XP holds it.",
            iconToken: .skill(.chest), actionIdentifier: .viewSkill, actionTitle: "View skills",
            route: .workoutOutcome)
        let request = try APNsPushProvider.makeRequest(Self.claim(platform: platform, presentation: presentation))
        let root = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route", "icon_token"])
        #expect(root["icon_token"] as? String == "skill.chest")
        #expect(root["level_up_version"] == nil)
        #expect(root["notification_id"] == nil)
        #expect(root["final_level"] == nil)
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(aps["category"] as? String == "IRONROAD_DECAY_WARNING_V1")
        #expect(aps["mutable-content"] as? Int == (platform == .ios ? 1 : nil))
        let alert = try #require(aps["alert"] as? [String: String])
        #expect(alert == ["title": presentation.title, "body": presentation.body])

        // The strict level-up preview (final_level, notification_id) never
        // matches a decay push — the rich congratulations layout stays
        // level-up-only.
        #expect(LevelUpNotificationPreview.parse(userInfo: root, title: presentation.title,
            body: presentation.body, categoryIdentifier: "IRONROAD_DECAY_WARNING_V1") == nil)
        // The lighter artwork-only preview the notification service
        // extension actually uses does match, and picks the right subject.
        let artwork = NotificationArtworkPreview.parse(userInfo: root, categoryIdentifier: "IRONROAD_DECAY_WARNING_V1")
        #expect(artwork?.subject == .skill(.chest))
    }

    @Test("Invalid level-up presentation never reaches the provider")
    func invalidLevelUpArtwork() async {
        let transport = ScriptedAPNsTransport()
        let pool = APNsProviderPool(sandbox: transport, production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() })
        let provider = APNsPushProvider(pool: pool)
        #expect(await provider.send(Self.claim(presentation: Self.presentation(icon: .adventureLog)))
            == .permanentFailure(reason: "apns_invalid_delivery"))
        #expect(await transport.recordedRequests().isEmpty)
        await pool.shutdown()
    }

    @Test("Native notification fixtures retain valid routing and bounded artwork fallbacks")
    func notificationFixtures() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources/Fixtures/Notifications")
        for (file, expectedSkill, mutable) in [
            ("multi-level-bench.apns", nil, true),
            ("multi-level-bench-watch.apns", nil, false),
            ("chest-level-30.apns", Skill.chest as Skill?, true),
            ("chest-level-30-watch.apns", Skill.chest as Skill?, false),
            ("triceps-level-2.apns", Skill.triceps as Skill?, true),
            ("triceps-level-2-watch.apns", Skill.triceps as Skill?, false),
            ("malformed-art.apns", nil, true)
        ] {
            let data = try Data(contentsOf: directory.appendingPathComponent(file))
            #expect(data.count <= APNsPushProvider.maximumPayloadBytes)
            let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let aps = try #require(root["aps"] as? [String: Any])
            let alert = try #require(aps["alert"] as? [String: String])
            let old = try JSONDecoder().decode(LegacyEnvelope.self, from: data)
            #expect(old.schemaVersion == 1)
            #expect(WorkoutOutcomeIdentifiers.isValidEventID(old.eventID))
            #expect(old.route == "workout_outcome")
            #expect((aps["mutable-content"] as? Int == 1) == mutable)
            let preview = LevelUpNotificationPreview.parse(userInfo: root,
                title: try #require(alert["title"]), body: try #require(alert["body"]),
                categoryIdentifier: try #require(aps["category"] as? String))
            #expect(preview?.subject == expectedSkill.map { LevelUpSubject.skill($0) })
        }
    }

    @Test("Sandbox and production claims use distinct clients")
    func environmentSelection() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let production = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let provider = APNsPushProvider(pool: pool)

        #expect(await provider.send(Self.claim(environment: .sandbox)) == .accepted)
        #expect(await provider.send(Self.claim(environment: .production)) == .accepted)
        #expect(await sandbox.recordedRequests().count == 1)
        #expect(await production.recordedRequests().count == 1)
        await pool.shutdown()
    }

    @Test("Oversized payloads and invalid collapse IDs are rejected before transport")
    func localRejection() async {
        let sandbox = ScriptedAPNsTransport()
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let provider = APNsPushProvider(pool: pool)

        let hugePresentation = Self.presentation(
            body: String(repeating: "x", count: 4_500)
        )
        #expect(await provider.send(Self.claim(presentation: hugePresentation))
            == .permanentFailure(reason: "apns_payload_too_large"))
        #expect(await provider.send(Self.claim(collapseID: String(repeating: "a", count: 65)))
            == .permanentFailure(reason: "apns_invalid_delivery"))
        #expect(await sandbox.recordedRequests().isEmpty)
        #expect(await production.recordedRequests().isEmpty)
        await pool.shutdown()
    }

    @Test("Provider responses have stable redacted classifications")
    func responseClassification() async {
        let retryAt = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(APNsTransportResponse, PushDeliveryResult)] = [
            (.init(status: 200), .accepted),
            (.init(status: 500, reason: "InternalServerError"),
             .retryable(reason: "apns_transient", retryAfter: nil)),
            (.init(status: 429, reason: "TooManyRequests", retryAfter: retryAt),
             .retryable(reason: "apns_rate_limited", retryAfter: retryAt)),
            (.init(status: 410, reason: "Unregistered"),
             .invalidToken(reason: "apns_invalid_token")),
            (.init(status: 400, reason: "DeviceTokenNotForTopic"),
             .invalidToken(reason: "apns_invalid_token")),
            (.init(status: 403, reason: "InvalidProviderToken"),
             .permanentFailure(reason: "apns_provider_configuration")),
            // Apple's reason for a sandbox-only key on the production host,
            // observed from api.push.apple.com on 2 Oct 2026.
            (.init(status: 403, reason: "BadEnvironmentKeyInToken"),
             .permanentFailure(reason: "apns_provider_configuration")),
            (.init(status: 400, reason: "PayloadTooLarge"),
             .permanentFailure(reason: "apns_payload_or_configuration")),
            (.init(status: 418, reason: "01020304 fixture-secret"),
             .permanentFailure(reason: "apns_payload_or_configuration"))
        ]

        for (response, expected) in cases {
            let sandbox = ScriptedAPNsTransport(steps: [.response(response)])
            let pool = APNsProviderPool(
                sandbox: sandbox,
                production: ScriptedAPNsTransport(),
                refreshFactory: { _ in ScriptedAPNsTransport() }
            )
            let result = await APNsPushProvider(pool: pool).send(Self.claim())
            #expect(result == expected)
            #expect(!String(describing: result).contains("01020304"))
            #expect(!String(describing: response).contains("fixture-secret"))
            await pool.shutdown()
        }

        let failed = ScriptedAPNsTransport(
            steps: [.failure("01020304 fixture-secret")]
        )
        let failedPool = APNsProviderPool(
            sandbox: failed,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let result = await APNsPushProvider(pool: failedPool).send(Self.claim())
        #expect(result == .retryable(reason: "apns_network", retryAfter: nil))
        #expect(!String(describing: result).contains("fixture-secret"))
        await failedPool.shutdown()
    }

    @Test("An expired provider token refreshes its client and retries only once")
    func providerTokenRefresh() async {
        let initial = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let replacement = ScriptedAPNsTransport(steps: [
            .response(.init(status: 200))
        ])
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: initial,
            production: production,
            refreshFactory: { environment in
                environment == .sandbox ? replacement : ScriptedAPNsTransport()
            }
        )

        #expect(await APNsPushProvider(pool: pool).send(Self.claim()) == .accepted)
        #expect(await initial.recordedRequests().count == 1)
        #expect(await replacement.recordedRequests().count == 1)
        #expect(await initial.shutdowns() == 1)
        #expect(await production.recordedRequests().isEmpty)
        await pool.shutdown()

        let expiredAgain = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let freshInitial = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let oneRetryPool = APNsProviderPool(
            sandbox: freshInitial,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in expiredAgain }
        )
        #expect(await APNsPushProvider(pool: oneRetryPool).send(Self.claim())
            == .retryable(reason: "apns_provider_authentication", retryAfter: nil))
        #expect(await freshInitial.recordedRequests().count == 1)
        #expect(await expiredAgain.recordedRequests().count == 1)
        await oneRetryPool.shutdown()
    }

    @Test("Signing configuration parses in memory and redacts every failure")
    func configurationParsingAndRedaction() async throws {
        let encodedKey = Data(Self.testPrivateKey.utf8).base64EncodedString()
        let serverConfiguration = try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-key",
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "BODY_MASS_KG": "80",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3",
            "PUSH_ENABLED": "true",
            "APNS_TEAM_ID": "TEAM123",
            "APNS_KEY_ID": "KEY123",
            "APNS_PRIVATE_KEY_BASE64": encodedKey
        ])
        #expect(serverConfiguration.apnsPrivateKeyPEM == Self.testPrivateKey)
        let configuration = try APNsConfiguration(
            serverConfiguration: serverConfiguration
        )
        let description = String(describing: configuration)
        #expect(!description.contains("TEAM123"))
        #expect(!description.contains("KEY123"))
        #expect(!description.contains("BEGIN PRIVATE KEY"))

        let pool = try configuration.makePool()
        await pool.shutdown()

        let secret = "definitely-not-a-private-key"
        let error = #expect(throws: APNsConfigurationError.self) {
            try APNsConfiguration(
                teamIdentifier: "TEAM123",
                keyIdentifier: "KEY123",
                privateKeyPEM: secret
            )
        }
        #expect(!String(describing: error).contains(secret))
        #expect(!String(describing: error).contains("TEAM123"))
        #expect(!String(describing: error).contains("KEY123"))

        let disabledConfiguration = try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-key",
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "BODY_MASS_KG": "80",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
        ])
        #expect(throws: APNsConfigurationError.pushDisabled) {
            try APNsConfiguration(serverConfiguration: disabledConfiguration)
        }
    }

    private static func claim(
        platform: PushPlatform = .ios,
        environment: PushEnvironment = .sandbox,
        collapseID: String = eventID,
        presentation: WorkoutOutcomePresentationPayload = presentation(),
        notice: LevelUpNotificationPreview? = nil,
        notices: [LevelUpNotificationPreview] = [],
        diaryTierNotification: DiaryTierPushPayload? = nil,
        planNudge: XPForecastNudgePushPayload? = nil,
        apnsID: UUID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!,
        intent: PushDeliveryIntent = .alert
    ) -> ClaimedPushDelivery {
        ClaimedPushDelivery(
            deliveryID: "delivery-1",
            eventID: eventID,
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            platform: platform,
            environment: environment,
            topic: platform.topic,
            token: try! PushToken(hexadecimal: "01020304"),
            registrationRevision: 1,
            apnsID: apnsID,
            collapseID: collapseID,
            presentation: presentation,
            terminalAt: terminalAt,
            expiresAt: expiration,
            leaseID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            attempt: 1,
            levelUpNotification: notice,
            levelUpNotices: notices,
            diaryTierNotification: diaryTierNotification,
            planNudge: planNudge,
            intent: intent
        )
    }

    private static func noticePresentation(_ notice: LevelUpNotificationPreview) -> WorkoutOutcomePresentationPayload {
        .init(contentVersion: LevelUpNotificationContent.contentVersion, category: .levelUp, categoryIdentifier: .levelUp,
              title: notice.title, body: notice.body, iconToken: notice.subject.iconToken, actionIdentifier: .viewLevels,
              actionTitle: "View levels", route: .workoutOutcome)
    }

    private static func diaryTierPresentation() -> WorkoutOutcomePresentationPayload {
        WorkoutOutcomePresentationPayload(
            contentVersion: 1, category: .diaryTier, categoryIdentifier: .diaryTier,
            title: "Barbell Diary: Medium complete",
            body: "Congratulations! You have completed all of the medium tasks in the Barbell Diary. "
                + "Your Standard Lamp is ready to claim.",
            iconToken: .adventureLog, actionIdentifier: .viewDiary, actionTitle: "View diary", route: .diaryTier
        )
    }

    private static func presentation(
        body: String = "Chest reached level 12 · +497 XP.",
        icon: WorkoutOutcomeIconToken = .skill(.chest)
    ) -> WorkoutOutcomePresentationPayload {
        WorkoutOutcomePresentationPayload(
            contentVersion: 1,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Level up!",
            body: body,
            iconToken: icon,
            actionIdentifier: .viewLevels,
            actionTitle: "View levels",
            route: .workoutOutcome
        )
    }

    private static let testPrivateKey = """
    -----BEGIN PRIVATE KEY-----
    MIGTAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBHkwdwIBAQQg2sD+kukkA8GZUpmm
    jRa4fJ9Xa/JnIG4Hpi7tNO66+OGgCgYIKoZIzj0DAQehRANCAATZp0yt0btpR9kf
    ntp4oUUzTV0+eTELXxJxFvhnqmgwGAm1iVW132XLrdRG/ntlbQ1yzUuJkHtYBNve
    y+77Vzsd
    -----END PRIVATE KEY-----
    """
}

private struct LegacyEnvelope: Decodable {
    let schemaVersion: Int
    let eventID: String
    let route: String

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case eventID = "event_id"
        case route
    }
}

private actor ScriptedAPNsTransport: APNsTransport {
    enum Step: Sendable {
        case response(APNsTransportResponse)
        case failure(String)
    }

    private var steps: [Step]
    private var requests: [APNsTransportRequest] = []
    private var shutdownCount = 0

    init(steps: [Step] = []) {
        self.steps = steps
    }

    func send(_ request: APNsTransportRequest) throws -> APNsTransportResponse {
        requests.append(request)
        guard !steps.isEmpty else { return APNsTransportResponse(status: 200) }
        switch steps.removeFirst() {
        case .response(let response):
            return response
        case .failure(let secret):
            throw SecretTransportError(secret: secret)
        }
    }

    func shutdown() {
        shutdownCount += 1
    }

    func recordedRequests() -> [APNsTransportRequest] { requests }
    func shutdowns() -> Int { shutdownCount }
}

private struct SecretTransportError: Error, Sendable, CustomStringConvertible {
    let secret: String
    var description: String { secret }
}
