import IronroadCore
import SwiftUI
import Vision
import XCTest
@testable import Ironroad

@MainActor
final class PhoneWorkoutPresentationTests: XCTestCase {
    func testDepartingJourneyHistoryCannotReplaceNewerWorkoutCache() async throws {
        let reads = WorkoutReadFixture()
        defer { reads.removeCache() }
        let oldAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "initial-journey"))
        let old = reads.history(api: oldAPI)
        let revision = JourneyHistoryRevision()
        let host = try WorkoutViewHost(JourneyHistoryHost(settings: reads.settings,
            model: old, revision: revision).environment(\.scenePhase, .active))
        defer { host.close() }
        try await settle()
        try await oldAPI.waitForCalls(1)
        await oldAPI.succeed(workoutHistoryFixture(id: "late-journey"))
        await oldAPI.holdNext()
        revision.value += 1
        try await settle()
        try await oldAPI.waitForCalls(2)
        host.close()
        try await settle()
        let currentAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "new-workouts"))
        let current = reads.history(api: currentAPI)
        await current.refresh()
        await oldAPI.release(2)
        try await settle()
        XCTAssertEqual(reads.history(api: currentAPI).workouts.map(\.id), ["new-workouts"])
        XCTAssertEqual(current.workouts.map(\.id), ["new-workouts"])
    }

    func testWorkoutFactoryRendersSeedStatsWithoutConstructingJourney() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let preference = try makePreference()
        var journeyConstructions = 0
        let host = try WorkoutViewHost(PhoneExperienceRoot(preference: preference, workouts: {
            PhoneWorkoutRootScreen(settings: fixture.reads.settings,
                notifications: self.notifications(fixture.inbox), experience: preference,
                runsLiveRefreshes: false, coordinator: fixture.coordinator)
        }, journey: {
            journeyConstructions += 1
            return Text("Journey factory")
        }))
        defer { host.close() }
        try await settle()
        XCTAssertEqual(journeyConstructions, 0)
        let text = try host.renderedText(test: self, name: "workout-seed-stats")
        assertRenderedTotal(15, in: text)
        XCTAssertTrue(text.contains("chest") && text.contains("prayer"), text)
        XCTAssertTrue(text.contains("not connected to apple health"), text)
        preference.select(.journey)
        try await settle()
        XCTAssertGreaterThan(journeyConstructions, 0)
        XCTAssertTrue(try host.renderedText(test: self, name: "explicit-journey-factory").contains("journey factory"))
    }

    func testCachedStatsRetainNumbersTimestampAndOfflineError() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.skills.refresh()
        await fixture.skillsAPI.fail(.transport)
        let restored = fixture.reads.skills(api: fixture.skillsAPI)
        await restored.refresh()
        let host = try WorkoutViewHost(NavigationStack {
            PhoneSkillGridScreen(viewModel: restored, settings: fixture.reads.settings,
                                 showsReadStatus: true)
        })
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-offline-stats")
        assertRenderedTotal(16, in: text)
        XCTAssertTrue(text.contains("last updated"), text)
        XCTAssertTrue(text.contains("reach the server"), text)
        XCTAssertFalse(text.contains("hevy synced"), text)
    }

    func testCachedHistoryAndEmptyHistoryRenderTheirReadState() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.history.refresh()
        await fixture.historyAPI.fail(.transport)
        let restored = fixture.reads.history(api: fixture.historyAPI)
        await restored.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restored,
            isWorkoutExperience: true))
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-offline-history")
        XCTAssertTrue(text.contains("bench day"), text)
        XCTAssertTrue(text.contains("83") && text.contains("last updated"), text)
        XCTAssertTrue(text.contains("reach the server"), text)
        host.close()

        await fixture.historyAPI.succeed(.init(workouts: []))
        await restored.refresh()
        let empty = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restored,
            isWorkoutExperience: true))
        defer { empty.close() }
        try await settle()
        let emptyText = try empty.renderedText(test: self, name: "workout-empty-history")
        XCTAssertTrue(emptyText.contains("no workouts yet"), emptyText)
        XCTAssertTrue(emptyText.contains("last updated"), emptyText)
        XCTAssertFalse(emptyText.contains("reach the server"), emptyText)
    }

    func testStoredSupportedUnsupportedAndTimedSetFactsRenderUnchanged() async throws {
        let fixtures: [(String, WorkoutSetPayload, String)] = [
            ("Bench press", .init(index: 0, type: "normal", weightKilograms: 60,
                repetitions: 8, distanceMetres: nil, durationSeconds: nil, rpe: nil,
                attributions: [.init(skill: .chest, xp: 83)], isScored: true, message: nil), "83"),
            ("Custom movement", .init(index: 0, type: "normal", weightKilograms: nil,
                repetitions: 8, distanceMetres: nil, durationSeconds: nil, rpe: nil,
                attributions: [], isScored: false, message: "Custom exercise templates are not supported."),
                "custom exercise templates are not supported"),
            ("Plank", .init(index: 0, type: "normal", weightKilograms: nil,
                repetitions: nil, distanceMetres: nil, durationSeconds: 60, rpe: nil,
                attributions: [], isScored: false, message: "Duration-only sets do not award lifting XP."),
                "duration-only sets do not award lifting xp")
        ]
        for (title, set, expected) in fixtures {
            let host = try WorkoutViewHost(NavigationStack {
                PhoneSetDetailScreen(set: set, exerciseTitle: title)
            })
            try await settle()
            let text = try host.renderedText(test: self, name: "workout-source-" + title)
            XCTAssertTrue(text.contains(expected), text)
            if !set.isScored { XCTAssertTrue(text.contains("set not scored"), text) }
            host.close()
        }
    }

    func testLiveWorkoutRootUsesCoordinatorWithNotificationsDenied() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let notifications = notifications(fixture.inbox)
        await notifications.refreshAuthorizationAndRegistration()
        let host = try WorkoutViewHost(PhoneWorkoutRootScreen(settings: fixture.reads.settings,
            notifications: notifications, experience: try makePreference(),
            coordinator: fixture.coordinator).environment(\.scenePhase, .active))
        defer { host.close() }
        try await settle()
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.clock.waitForSleeps(1)
        XCTAssertEqual(notifications.authorizationState, .denied)
        let outcome = try phoneOutcomeFixture()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.outcomesAPI.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        // No delivered notification: the ordinary active cadence discovers
        // the canonical outcome and triggers its post-arrival progress read.
        await fixture.clock.advance()
        try await settle()
        XCTAssertTrue(fixture.coordinator.isActive)
        try await fixture.clock.waitForSleeps(2)
        try await settle()
        XCTAssertEqual(fixture.coordinator.skills.totalLevel, 17)
        let text = try host.renderedText(test: self, name: "workout-live-outcome-with-denied-push")
        XCTAssertTrue(text.contains(outcome.presentation.title.lowercased()), text)
        host.close()
        try await settle()
        XCTAssertFalse(fixture.coordinator.isActive)
    }

    func testFullScreenOutcomeKeepsForegroundReadsActive() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let host = try WorkoutViewHost(PhoneWorkoutRootScreen(settings: fixture.reads.settings,
            notifications: notifications(fixture.inbox), experience: try makePreference(),
            coordinator: fixture.coordinator).environment(\.scenePhase, .active))
        defer { fixture.inbox.presentedDetail = nil; host.close() }
        try await settle()
        try await fixture.clock.waitForSleeps(1)
        let outcome = try phoneOutcomeFixture()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        try await settle()
        XCTAssertTrue(fixture.coordinator.isActive)
        XCTAssertEqual(fixture.coordinator.skills.totalLevel, 17)
        let before = await fixture.skillsAPI.calls
        await fixture.clock.advance()
        try await fixture.skillsAPI.waitForCalls(before + 1)
        XCTAssertTrue(fixture.coordinator.isActive)
        fixture.inbox.presentedDetail = nil
        try await settle()
    }

    func testSavedReadIdentityClearsRenderedStatsBeforeReplacementReturns() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let host = try WorkoutViewHost(PhoneWorkoutRootScreen(settings: fixture.reads.settings,
            notifications: notifications(fixture.inbox), experience: try makePreference(),
            coordinator: fixture.coordinator).environment(\.scenePhase, .active))
        defer { host.close() }
        try await settle()
        try await fixture.clock.waitForSleeps(1)
        XCTAssertEqual(fixture.coordinator.skills.totalLevel, 16)
        XCTAssertFalse(fixture.coordinator.history.workouts.isEmpty)
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        defer {
            Task { await fixture.skillsAPI.release(2); await fixture.historyAPI.release(2) }
        }
        XCTAssertTrue(fixture.reads.settings.save(serverURLString: "https://other-w3.invalid",
            readKey: "different-read-account", appWriteKey: "test-app-key", notificationWriteKey: "test-notification-key"))
        // The mounted NavigationStack resets in a SwiftUI transaction before
        // its replacement content's read tasks are scheduled.
        try await settle()
        XCTAssertTrue(fixture.coordinator.isActive, "A connection change must keep the visible Workouts root active.")
        try await fixture.skillsAPI.waitForCalls(2)
        try await fixture.historyAPI.waitForCalls(2)
        try await settle()
        XCTAssertTrue(fixture.coordinator.history.workouts.isEmpty)
        let text = try host.renderedText(test: self, name: "workout-new-account-awaiting-first-read")
        assertRenderedTotal(15, in: text)
        XCTAssertTrue(text.contains("waiting for your workout progress"), text)
        XCTAssertFalse(text.contains("last updated"), text)
        await fixture.skillsAPI.release(2)
        await fixture.historyAPI.release(2)
        try await waitForWorkoutRefresh(fixture.coordinator)
    }

    private func makePreference() throws -> PhoneExperiencePreference {
        let name = "w3-presentation-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return PhoneExperiencePreference(defaults: defaults)
    }

    private func notifications(_ inbox: PhoneOutcomeInbox) -> PhoneNotificationCoordinator {
        PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios,
                storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "W3-test", inbox: inbox)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(350)) }

    private func assertRenderedTotal(_ expected: Int, in text: String) {
        // Vision reads this font's V as Y. Keep the numeric assertion exact;
        // the real UI acceptance also checks the exact accessibility label.
        XCTAssertNotNil(text.range(of: "\\btotal le[vy]el \(expected)\\b", options: .regularExpression), text)
    }
}

@MainActor
private final class JourneyHistoryRevision: ObservableObject {
    @Published var value = 0
}

@MainActor
private struct JourneyHistoryHost: View {
    let settings: ConnectionSettings
    let model: PhoneAdventureLogViewModel
    @ObservedObject var revision: JourneyHistoryRevision
    var body: some View {
        PhoneAdventureLogScreen(settings: settings, xpFinalizationRevision: revision.value,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model, managesLifecycle: true)
    }
}

@MainActor
private final class WorkoutViewHost {
    let window: UIWindow
    private let previousKeyWindow: UIWindow?

    init<Content: View>(_ content: Content) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
        previousKeyWindow?.makeKeyAndVisible()
    }

    func renderedText(test: XCTestCase, name: String) throws -> String {
        window.layoutIfNeeded()
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways; test.add(attachment)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-GB"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(image.cgImage)).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ").lowercased() ?? ""
    }
}
