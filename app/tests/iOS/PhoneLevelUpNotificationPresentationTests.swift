import IronroadCore
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
final class PhoneLevelUpNotificationPresentationTests: XCTestCase {
    /// Looks until it is so, twenty seconds at the most. A busy Mac can take longer over the
    /// first picture than any short sleep, and what is asked afterwards is asked as strictly.
    private func until(_ isSo: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await isSo() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    func testCanonicalGainedLevelBannerShowsOnlyFirstSkillFinalLevel() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: inbox.presentationIdentity, open: {}, dismiss: {},
            didRenderCanonical: { await inbox.didRenderCanonical($0) })
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await until { await api.markedEventIDs() == [outcome.id] }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThan(try notificationPaperFraction(in: host.window), 0.035)
        let text = try await host.renderedText(test: self, name: "phone-parchment-level-up-banner",
            until: { $0.contains("your chest level is now 4") })
        XCTAssertTrue(text.contains("your chest level is now 4"), text)
        XCTAssertFalse(text.contains("triceps") || text.contains("359") || text.contains("levels gained"), text)
        XCTAssertFalse(text.contains("continue"), "Notification cards contain only their message: \(text)")
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testCanonicalGainedLevelTrayShowsRecordedTransitions() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
        let chestGain = #"1\s*[^0-9\s]+\s*4"#, tricepsGain = #"1\s*[^0-9\s]+\s*2"#
        let text = try await host.renderedText(test: self, name: "phone-parchment-level-up-inbox", until: { text in
            [chestGain, tricepsGain].allSatisfy { text.range(of: $0, options: .regularExpression) != nil }
        })
        XCTAssertFalse(text.contains("levels gained") || text.contains("stored workout result"),
                       "The stored level-count aggregate is not shown in the tray: \(text)")
        XCTAssertTrue(text.contains("congratulations!"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("triceps"), text)
        XCTAssertNotNil(text.range(of: chestGain, options: .regularExpression), text)
        XCTAssertNotNil(text.range(of: tricepsGain, options: .regularExpression), text)
        XCTAssertTrue(text.contains("notifications"), text)
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty, "A list row must not acknowledge a receipt.")
    }

    func testEightSkillInboxFitsOverTheRealHomeShell() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let outcome = try phoneInboxTileFixture([
            .chest: (41, 42), .back: (47, 51), .shoulders: (35, 36), .biceps: (26, 27),
            .triceps: (33, 34), .forearms: (27, 28), .quads: (33, 34), .hamstrings: (30, 31)])
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let archive = PhoneNotificationArchive()
        try archive.save(.init(entries: [.outcome(outcome)]), scope: PhoneOutcomeConnectionIdentity.isolated.readScope)
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, notificationArchive: archive)
        let reads = WorkoutReadFixture()
        defer { reads.removeCache() }
        let settings = reads.settings
        let notifications = PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "inbox-tiles-test", inbox: inbox)
        let host = try WorkoutViewHost(PhoneRootScreen(viewModel: .preview(), settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }),
            notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false, initialDestination: .home)
            .preferredColorScheme(.dark))
        defer { host.close() }
        // Finish the shell's reveal before opening the independently animated inbox.
        try await Task.sleep(for: .milliseconds(600))
        inbox.openInbox()
        try await Task.sleep(for: .milliseconds(350))
        let text = try await host.renderedText(test: self, name: "inbox-eight-skills-real-home", until: {
            $0.contains("chest") && $0.contains("back")
        })
        let scroll = try XCTUnwrap(inboxScroll(in: host.window))
        if host.window.bounds.height >= 874 {
            // The reader sometimes sees "shoulder's" in the pixel letters. No skill has an apostrophe.
            let words = text.filter { !"'\u{2019}".contains($0) }
            for skill in ["chest", "back", "shoulders", "biceps", "triceps", "forearms", "quads", "hamstrings"] {
                XCTAssertTrue(words.contains(skill), text)
            }
            XCTAssertNotNil(text.range(of: #"47\s*[^0-9\s]+\s*51"#, options: .regularExpression), text)
            XCTAssertLessThanOrEqual(scroll.contentSize.height, scroll.bounds.height + 1,
                "All eight skill tiles and Power should fit without scrolling on the reference phone")
            XCTAssertLessThan(scroll.bounds.height + 95, host.window.bounds.height / 2,
                "The eight-skill panel should occupy less than half the screen")
        } else {
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            let bottom = try await host.renderedText(test: self, name: "inbox-eight-skills-small-home-bottom",
                until: { $0.contains("power level") })
            XCTAssertTrue(bottom.contains("hamstrings") && bottom.contains("power level"), bottom)
        }
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty)
    }

    func testAllSkillsRemainReachableInShortPanelAndMixedHistory() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let outcome = try phoneInboxTileFixture(Dictionary(uniqueKeysWithValues:
            Skill.allCases.map { ($0, (9, 12)) }))
        let neutral = try phoneLevelUpFixture(noLevel: true, id: phoneEventID(902))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome, neutral], unseenCount: 2))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true,
            topInset: 0, availableHeight: 350).frame(width: 320)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        _ = try await host.renderedText(test: self, name: "inbox-all-skills-narrow-top", until: { $0.contains("chest") })
        let scroll = try XCTUnwrap(inboxScroll(in: host.window))
        XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
        var names = Set<String>()
        // Down the list again if a page was read before it was drawn. Every skill still has to be read.
        let offsets = Array(stride(from: CGFloat(0), through: scroll.contentSize.height, by: scroll.bounds.height / 2))
        for offset in offsets + offsets + offsets where names.count < Skill.allCases.count {
            scroll.setContentOffset(CGPoint(x: 0, y: min(offset, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            try await Task.sleep(for: .milliseconds(100))
            let text = try host.renderedText(test: self, name: "inbox-all-skills-narrow-\(Int(offset))")
            for skill in Skill.allCases where text.contains(skill.displayName.lowercased()) { names.insert(skill.rawValue) }
        }
        XCTAssertEqual(names, Set(Skill.allCases.map(\.rawValue)))
        inbox.markAllNotificationsRead()
        XCTAssertEqual(inbox.unreadNotificationCount, 0)
        inbox.clearNotifications()
        let empty = try await host.renderedText(test: self, name: "inbox-empty-undo", until: { $0.contains("undo") && $0.contains("all clear") })
        XCTAssertTrue(empty.contains("all clear") && empty.contains("undo"), empty)
        inbox.undoClearNotifications()
        XCTAssertEqual(inbox.notifications.count, 2)
        inbox.openNotification(.outcome(outcome))
        XCTAssertEqual(inbox.presentedDetail?.id, outcome.id)
    }

    func testSingleLegacySkillAndPowerOnlyUseCompactTransitions() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let outcome = try phoneInboxTileFixture([.conditioning: (9, 12)], legacy: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true,
            topInset: 0, availableHeight: 700).frame(width: 320)
            .onAppear { inbox.openInbox() })
        try await Task.sleep(for: .milliseconds(350))
        let text = try await host.renderedText(test: self, name: "inbox-legacy-single-skill", until: { $0.contains("conditioning") })
        XCTAssertTrue(text.contains("conditioning"), text)
        XCTAssertNotNil(text.range(of: #"9\s*[^0-9\s]+\s*12"#, options: .regularExpression), text)
        XCTAssertFalse(text.contains("power level"), text)
        let scroll = try XCTUnwrap(inboxScroll(in: host.window))
        XCTAssertLessThan(scroll.bounds.height, 130, "A single skill must not reserve empty grid rows")
        host.close()

        // No valid current receipt can raise Power without raising a skill;
        // exercise the reusable renderer directly to keep that case well formed.
        let power = try WorkoutViewHost(PhoneNotificationLevelTiles(gains: [.init(subject: .fitness, before: 28, after: 29)])
            .padding(16).frame(width: 320).background(IronroadStyle.background))
        defer { power.close() }
        let powerText = try await power.renderedText(test: self, name: "inbox-power-only", until: { $0.contains("power level") })
        XCTAssertNotNil(powerText.range(of: #"28\s*[^0-9\s]+\s*29"#, options: .regularExpression), powerText)
        XCTAssertFalse(powerText.contains("chest"), powerText)
    }

    func testLongRetainedHistoryScrollsToTheOldestReceipt() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let entries = try (0..<300).map { index in
            ProgressionInboxItem.outcome(try phoneInboxTileFixture(
                index == 299 ? [.prayer: (9, 99)] : [.chest: (41, 42)], id: phoneEventID(1000 + index)))
        }
        let archive = PhoneNotificationArchive()
        try archive.save(.init(entries: entries), scope: PhoneOutcomeConnectionIdentity.isolated.readScope)
        let inbox = PhoneOutcomeInbox(notificationArchive: archive)
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true,
            topInset: 0, availableHeight: 350).onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        _ = try await host.renderedText(test: self, name: "inbox-300-history-top", until: { $0.contains("chest") })
        let scroll = try XCTUnwrap(inboxScroll(in: host.window))
        XCTAssertGreaterThan(scroll.contentSize.height, 10 * scroll.bounds.height)
        // A lazy stack refines its total height as newly visible rows lay out.
        var bottom = ""
        for _ in 0..<4 {
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            bottom = try await host.renderedText(test: self, name: "inbox-300-history-bottom", timeout: .seconds(1),
                until: { $0.contains("prayer") })
            if bottom.contains("prayer"), scroll.contentOffset.y + scroll.bounds.height >= scroll.contentSize.height - 1 { break }
        }
        XCTAssertTrue(bottom.contains("prayer") && bottom.contains("power level"), bottom)
        XCTAssertGreaterThanOrEqual(scroll.contentOffset.y + scroll.bounds.height, scroll.contentSize.height - 1,
            "The oldest receipt's footer must also remain reachable")
        inbox.clearNotifications()
        let empty = try await host.renderedText(test: self, name: "inbox-300-clear", until: {
            $0.contains("all clear") && $0.contains("undo")
        })
        XCTAssertTrue(empty.contains("all clear") && inbox.canUndoClear, empty)
        inbox.undoClearNotifications()
        _ = try await host.renderedText(test: self, name: "inbox-300-undo", until: { $0.contains("chest") })
        XCTAssertEqual(inbox.notifications.count, 300)
        let restored = try XCTUnwrap(inboxScroll(in: host.window))
        XCTAssertGreaterThan(restored.contentSize.height, 10 * restored.bounds.height)
    }

    func testLevelUpWithoutStructuredGainsKeepsStoredCopy() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        // Current wire validation rejects this combination. Keep the defensive
        // rendering path covered with an in-memory historical item.
        let outcome = try phoneInboxTileFixture([:], validates: false)
        let archive = PhoneNotificationArchive()
        try archive.save(.init(entries: [.outcome(outcome)]), scope: PhoneOutcomeConnectionIdentity.isolated.readScope)
        let inbox = PhoneOutcomeInbox(notificationArchive: archive)
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true,
            topInset: 0, availableHeight: 350).onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        let text = try await host.renderedText(test: self, name: "inbox-level-up-without-gains",
            until: { $0.contains("stored workout result") })
        XCTAssertTrue(text.contains("level up!") && text.contains("stored workout result"), text)
        XCTAssertFalse(text.contains("congratulations") || text.contains("power level"), text)
    }

    private func inboxScroll(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.isScrollEnabled, scroll.bounds.height > 0,
           scroll.contentSize.height > 0 { return scroll }
        return view.subviews.reversed().lazy.compactMap { self.inboxScroll(in: $0) }.first
    }

    func testNoLevelAndCorrectionBannersKeepNeutralSurfaces() async throws {
        try ReleaseCheck.leavesOut("measures the colour behind a notice")
        let contents: [PhoneOutcomeBannerContent] = [
            .canonical(try phoneLevelUpFixture(noLevel: true)),
            .correction(try phoneCorrectionFixture())
        ]
        for content in contents {
            let host = try WorkoutViewHost(PhoneOutcomeBanner(content: content,
                renderIdentity: .init(readScope: "neutral-notification-style", configurationVersion: 0, generation: 0),
                open: {}, dismiss: {}, didRenderCanonical: { _ in })
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background))
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
            host.close()
        }
    }

    func testNoLevelAndCorrectionInboxRowsKeepNeutralSurfaces() async throws {
        try ReleaseCheck.leavesOut("measures the colour behind a notice")
        let items: [ProgressionInboxItem] = [
            .outcome(try phoneLevelUpFixture(noLevel: true)), .correction(try phoneCorrectionFixture())
        ]
        for item in items {
            let server = MixedInboxHTTPServer(items: [item])
            let client = server.client()
            let inbox = PhoneOutcomeInbox(clientProvider: { client })
            await inbox.refresh()
            let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
            let marked = await server.acknowledgedIDs()
            XCTAssertTrue(marked.isEmpty)
            host.close()
        }
    }

    func testEnvelopeWordsCannotOptIntoCanonicalParchmentOrSeen() async throws {
        let envelope = CachedNotificationEnvelope(eventID: phoneEventID(304),
            title: "4 levels gained!", body: "Chest reached level 4.", receivedAt: Date())
        var acknowledgements = 0
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .connectionRequired(eventID: envelope.id, envelope: envelope),
            renderIdentity: .init(readScope: "unconnected", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in acknowledgements += 1 })
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
        XCTAssertEqual(acknowledgements, 0)
    }

    func testConnectionFallbackBannerKeepsTheStrictPreviewSkillIcon() async throws {
        try ReleaseCheck.leavesOut("compares pictures of one small icon")
        for skill in [Skill.chest, .triceps] {
            let payload = try phoneLevelUpPreviewPayload(skill: skill, finalLevel: skill == .chest ? 30 : 2)
            var invalid = payload
            invalid["icon_token"] = "skill.unknown"
            let generic = try await fallbackPixels(payload: invalid, banner: true,
                name: "phone-fallback-banner-generic-\(skill.rawValue)")
            let valid = try await fallbackPixels(payload: payload, banner: true,
                name: "phone-fallback-banner-\(skill.rawValue)")
            assertOnlyIconChanged(generic, valid, maximumSize: 50)
        }
    }

    func testOfflineAndUnavailableDetailsKeepTheStrictPreviewSkillIcon() async throws {
        try ReleaseCheck.leavesOut("compares pictures of one small icon")
        for (failure, label) in [(WorkoutOutcomeClientError.transport, "offline"), (.notFound, "unavailable")] {
            for skill in [Skill.chest, .triceps] {
                let payload = try phoneLevelUpPreviewPayload(skill: skill, finalLevel: skill == .chest ? 30 : 2)
                var invalid = payload
                invalid["icon_token"] = "skill.unknown"
                let generic = try await fallbackPixels(payload: invalid, banner: false, failure: failure,
                    name: "phone-fallback-\(label)-generic-\(skill.rawValue)")
                let valid = try await fallbackPixels(payload: payload, banner: false, failure: failure,
                    name: "phone-fallback-\(label)-\(skill.rawValue)")
                assertOnlyIconChanged(generic, valid, maximumSize: 78)
            }
        }
    }

    func testLargeJumpShowsOneChestThirtyMessage() async throws {
        try ReleaseCheck.leavesOut("reads the words of one notice")
        let outcome = try phoneLevelUpFixture(chestLevel: 30)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "large-jump", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, levelUps: sequence)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await until { sequence.currentPage != nil }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sequence.currentPage?.count, 2)
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        let text = try await host.renderedText(test: self, name: "phone-banner-chest-30",
            until: { $0.contains("your chest level is now 30") })
        XCTAssertTrue(text.contains("your chest level is now 30"), text)
        XCTAssertFalse(text.contains("29") || text.contains("xp") || text.contains("triceps"), text)
        XCTAssertNil(text.range(of: "[vy]iew levels", options: .regularExpression), text)
    }

    func testNinetyNineIsFeltAsTheLargestRewardAndThePowerAfterItIsNot() async throws {
        let outcome = try phoneLevelUpFixture(chestLevel: 99)
        let sequence = PhoneLevelUpSequence()
        let feedback = CelebrationFeedbackRecorder()
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "ninety-nine", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, levelUps: sequence)
            .environment(\.celebrationFeedback, feedback))
        defer { host.close() }
        try await until { sequence.currentPage != nil && !feedback.sizes.isEmpty }
        try await Task.sleep(for: .milliseconds(200))
        let chest = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(chest.gain.after, 99)
        XCTAssertEqual(feedback.sizes, [.large])
        XCTAssertFalse(sequence.dismissNotice(chest))
        try await until { feedback.sizes.count > 1 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sequence.currentPage?.gain.subject, .fitness)
        XCTAssertEqual(feedback.sizes, [.large, .medium])
    }

    func testBannerSequenceEndsWithTheFitnessCongratulations() async throws {
        try ReleaseCheck.leavesOut("reads the words of two notices")
        // Chest alone to level 60 lifts weighted Power from 1 to 7.
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "fitness-sequence", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, levelUps: sequence)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await until { sequence.currentPage != nil }
        try await Task.sleep(for: .milliseconds(200))
        let chest = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(chest.gain.subject, .skill(.chest))
        XCTAssertEqual(chest.count, 2)
        let first = try await host.renderedText(test: self, name: "phone-banner-sequence-1-chest-60",
            until: { $0.contains("your chest level is now 60") })
        XCTAssertTrue(first.contains("your chest level is now 60"), first)
        XCTAssertFalse(first.contains("fitness"), first)
        XCTAssertFalse(sequence.dismissNotice(chest), "Dismissing the skill reveals the Fitness notice.")
        try await until { sequence.currentPage?.number == 2 }
        try await Task.sleep(for: .milliseconds(200))
        let fitness = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(fitness.gain.subject, .fitness)
        XCTAssertEqual(fitness.number, 2)
        let second = try await host.renderedText(test: self, name: "phone-banner-sequence-2-fitness-2",
            until: { $0.contains("your power level is now 7") })
        XCTAssertTrue(second.contains("your power level is now 7"), second)
        XCTAssertFalse(second.contains("chest") || second.contains("xp"), second)
        XCTAssertTrue(sequence.dismissNotice(fitness), "Fitness is the last notice.")
        XCTAssertNil(sequence.currentPage)
    }

    /// Every level first, with its medium feel, and then the pet, which has the large one once.
    func testAWonPetFollowsTheLevelAndIsFeltOnce() async throws {
        let outcome = try phoneLevelUpFixture(petWins: [.chest, .conditioning])
        let sequence = PhoneLevelUpSequence(), feedback = CelebrationFeedbackRecorder()
        var owed = true
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "won-pet", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, celebratesPets: { defer { owed = false }; return owed }, levelUps: sequence)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background)
            .environment(\.celebrationFeedback, feedback)
            .environment(\.scenePhase, .active))
        defer { host.close() }
        try await until { sequence.currentPage != nil && !feedback.sizes.isEmpty }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(feedback.sizes, [.medium])
        XCTAssertFalse(sequence.dismissNotice(try XCTUnwrap(sequence.currentPage)))
        let text = try await host.renderedText(test: self, name: "phone-banner-won-pet", until: { $0.contains("chest pet found") })
        XCTAssertTrue(text.contains("chest pet found"), text)
        XCTAssertEqual(feedback.sizes, [.medium, .large])
        XCTAssertFalse(sequence.dismissNotice(try XCTUnwrap(sequence.currentPetPage)))
        try await until { sequence.currentPetPage?.pet == .conditioning }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sequence.currentPetPage?.pet, .conditioning)
        XCTAssertEqual(feedback.sizes, [.medium, .large])
    }

    func testTrayRowNamesTheFitnessLevelLast() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        let text = try await host.renderedText(test: self, name: "phone-tray-row-fitness", until: { text in
            [#"1\s*[^0-9\s]+\s*60"#, #"1\s*[^0-9\s]+\s*7"#].allSatisfy { text.range(of: $0, options: .regularExpression) != nil }
        })
        XCTAssertTrue(text.contains("congratulations!"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("power level"), text)
        XCTAssertNotNil(text.range(of: #"1\s*[^0-9\s]+\s*60"#, options: .regularExpression), text)
        XCTAssertNotNil(text.range(of: #"1\s*[^0-9\s]+\s*7"#, options: .regularExpression), text)
        XCTAssertFalse(text.contains("levels gained") || text.contains("level up!"), text)
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty, "A list row must not acknowledge a receipt.")
    }

    func testSeenSuccessKeepsRemainingSkillAndOnlyOneCanonicalReceipt() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        await api.holdNextSeen()
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(NotificationBannerHost(inbox: inbox, sequence: sequence))
        defer { host.close() }
        await api.waitForSeenRequest()
        let first = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(first.gain.subject, .skill(.chest))
        XCTAssertFalse(sequence.dismissNotice(first))
        await api.releaseSeen()
        try await until { await api.markedEventIDs() == [outcome.id] }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, outcome.id)
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps))
        XCTAssertEqual(sequence.currentPage?.number, 2)
        XCTAssertFalse(sequence.dismissNotice(first))
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps), "A stale dismissal cannot consume a later page.")
        let text = try await host.renderedText(test: self, name: "phone-banner-triceps-after-seen",
            until: { $0.contains("your triceps level is now 2") })
        XCTAssertTrue(text.contains("your triceps level is now 2"), text)
        XCTAssertFalse(text.contains("chest") || text.contains("xp"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testDismissingEachSkillThenRevealsNextWorkoutAndRejectsOldActions() async throws {
        let first = try phoneLevelUpFixture(multiple: true)
        let next = try phoneLevelUpFixture(id: phoneEventID(305), chestLevel: 30)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [first.id: first, next.id: next])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: next.id), origin: .foreground)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(NotificationBannerHost(inbox: inbox, sequence: sequence))
        defer { host.close() }
        try await until { sequence.currentPage != nil }
        try await Task.sleep(for: .milliseconds(200))
        let oldPage = try XCTUnwrap(sequence.currentPage)
        if sequence.dismissNotice(oldPage) { inbox.dismissBanner(eventID: first.id) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, first.id)
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps))
        let second = try XCTUnwrap(sequence.currentPage)
        if sequence.dismissNotice(second) { inbox.dismissBanner(eventID: first.id) }
        try await until { sequence.currentPage?.gain.after == 30 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, next.id)
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        XCTAssertFalse(sequence.dismissNotice(oldPage))
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        XCTAssertEqual(sequence.currentPage?.number, 1)
        let text = try await host.renderedText(test: self, name: "phone-banner-dismiss-all-next-workout",
            until: { $0.contains("your chest level is now 30") })
        XCTAssertTrue(text.contains("your chest level is now 30"), text)
        XCTAssertFalse(text.contains("triceps"), text)
    }

    private func fallbackPixels(
        payload: [AnyHashable: Any], banner: Bool,
        failure: WorkoutOutcomeClientError? = nil, name: String
    ) async throws -> NotificationPixels {
        let id = try XCTUnwrap(payload["event_id"] as? String)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomeErrors: failure.map { [id: $0] } ?? [:])
        let inbox = PhoneOutcomeInbox(clientProvider: { failure == nil ? nil : api })
        await inbox.handle(userInfo: payload, origin: banner ? .foreground : .response)
        let view: AnyView
        if banner {
            let content = try XCTUnwrap(inbox.banner)
            XCTAssertNil(content.item)
            view = AnyView(PhoneOutcomeBanner(content: content, renderIdentity: inbox.presentationIdentity,
                open: {}, dismiss: {}, didRenderCanonical: { await inbox.didRenderCanonical($0) })
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background))
        } else {
            let detail = try XCTUnwrap(inbox.presentedDetail)
            XCTAssertNil(detail.item)
            view = AnyView(PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}))
        }
        let host = try WorkoutViewHost(view.preferredColorScheme(.dark))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(220))
        _ = try host.renderedText(test: self, name: name)
        let pixels = try NotificationPixels(window: host.window)
        let seen = await api.markedEventIDs()
        XCTAssertTrue(seen.isEmpty, "A preview icon must never acknowledge canonical content.")
        XCTAssertTrue(inbox.outcomes.isEmpty)
        XCTAssertEqual(inbox.unseenCount, 0)
        return pixels
    }

    private func assertOnlyIconChanged(
        _ generic: NotificationPixels, _ valid: NotificationPixels, maximumSize: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(generic.width, valid.width, file: file, line: line)
        XCTAssertEqual(generic.values.count, valid.values.count, file: file, line: line)
        var points: [(x: Int, y: Int)] = []
        for offset in stride(from: 0, to: min(generic.values.count, valid.values.count), by: 4) {
            if (0..<3).contains(where: { abs(Int(generic.values[offset + $0]) - Int(valid.values[offset + $0])) > 8 }) {
                let pixel = offset / 4
                points.append((pixel % valid.width, pixel / valid.width))
            }
        }
        XCTAssertGreaterThan(points.count, 100, "Validated skill art must replace the generic book.", file: file, line: line)
        if let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
           let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() {
            XCTAssertLessThanOrEqual(maxX - minX + 1, maximumSize, "Only the icon may change.", file: file, line: line)
            XCTAssertLessThanOrEqual(maxY - minY + 1, maximumSize, "Only the icon may change.", file: file, line: line)
        }
    }
}

private struct NotificationPixels {
    let width: Int
    let values: [UInt8]

    @MainActor
    init(window: UIWindow) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.width = width
        values = pixels
    }
}

func phoneLevelUpPreviewPayload(skill: Skill, eventID: String = phoneEventID(306), finalLevel: Int = 30) throws -> [AnyHashable: Any] {
    let notice = try LevelUpNotificationContent.make(eventID: eventID, skill: skill, finalLevel: finalLevel)
    return ["schema_version": 1, "event_id": eventID, "route": "workout_outcome",
            "level_up_version": 1, "notification_id": notice.notificationID,
            "final_level": finalLevel, "icon_token": "skill." + skill.rawValue,
            "aps": ["category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
                    "alert": ["title": notice.title, "body": notice.body]]]
}

private struct NotificationBannerHost: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let sequence: PhoneLevelUpSequence

    var body: some View {
        Group {
            if let banner = inbox.banner {
                PhoneOutcomeBanner(content: banner, renderIdentity: inbox.presentationIdentity,
                    open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: banner.id) },
                    didRenderCanonical: { await inbox.didRenderCanonical($0) }, levelUps: sequence)
                    .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
    }
}

/// Checks actual light paper coverage in a mounted dark phone surface. The old
/// gold text/icons occupy too few pixels to satisfy this visible-style contract.
@MainActor
func notificationPaperFraction(in window: UIWindow) throws -> Double {
    window.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let cgImage = try XCTUnwrap(image.cgImage)
    let width = cgImage.width, height = cgImage.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    try pixels.withUnsafeMutableBytes { bytes in
        let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    var matching = 0
    for offset in stride(from: 0, to: pixels.count, by: 4) {
        if (175...235).contains(Int(pixels[offset])),
           (165...220).contains(Int(pixels[offset + 1])),
           (130...190).contains(Int(pixels[offset + 2])) { matching += 1 }
    }
    return Double(matching) / Double(width * height)
}
