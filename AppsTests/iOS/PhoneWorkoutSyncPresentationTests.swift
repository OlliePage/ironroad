import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneWorkoutSyncPresentationTests: XCTestCase {
    func testSourceAndPhoneReadDatesRenderSeparatelyBesideRealHistory() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let status = fixture.model()
        await status.refresh()
        let history = fixture.reads.history(api: ControlledWorkoutRead(workoutHistoryFixture()))
        await history.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: history,
            isWorkoutExperience: true, syncStatus: status))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-source-and-phone-dates")
        XCTAssertTrue(text.contains("hevy check complete"), text)
        XCTAssertTrue(text.contains("last source contact") && text.contains("last completed check"), text)
        XCTAssertTrue(text.contains("last workout import") && text.contains("status last read"), text)
        XCTAssertTrue(text.contains("2023") && text.contains("2027"), text)
        XCTAssertTrue(text.contains("bench day") && text.contains("83"), text)
        XCTAssertTrue(text.contains("last updated"), text)
        XCTAssertFalse(text.contains("showing saved source status"), text)
    }

    func testUnsupportedDisconnectedAndFirstCheckAreDistinctStates() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        await fixture.api.fail(.server(status: 404))
        let status = fixture.model()
        await status.refresh()
        let host = try WorkoutViewHost(PhoneWorkoutSyncStatusView(viewModel: status))
        defer { host.close() }
        try await settle()
        let unsupported = try host.renderedText(test: self, name: "workout-source-route-unavailable")
        XCTAssertTrue(unsupported.contains("available on this server yet"), unsupported)
        XCTAssertFalse(unsupported.contains("connected") || unsupported.contains("check complete"), unsupported)

        await fixture.api.succeed(.init(configured: false))
        await status.refresh()
        try await settle()
        let disconnected = try host.renderedText(test: self, name: "workout-source-not-configured")
        XCTAssertTrue(disconnected.contains("connected to this server"), disconnected)
        XCTAssertFalse(disconnected.contains("check complete") || disconnected.contains("import"), disconnected)

        await fixture.api.succeed(.init(configured: true))
        await status.refresh()
        try await settle()
        let waiting = try host.renderedText(test: self, name: "workout-source-first-check")
        XCTAssertTrue(waiting.contains("waiting for the first hevy check"), waiting)
        XCTAssertTrue(waiting.contains("no workout import recorded yet"), waiting)
        XCTAssertFalse(waiting.contains("check complete"), waiting)
    }

    func testOfflineRelaunchShowsSavedSourceFactsAndSeparateReadFailure() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        await fixture.api.succeed(.init(configured: true,
            lastCompletedSourceCheckAt: Date(timeIntervalSince1970: 1_700_000_210),
            queuedCount: 2, processingCount: 1, failedCount: 3, scanPending: true,
            failureCode: .sourceUnavailable))
        await fixture.model().refresh()
        await fixture.api.fail(.transport)
        let restored = fixture.model()
        await restored.refresh()
        let host = try WorkoutViewHost(PhoneWorkoutSyncStatusView(viewModel: restored))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-source-offline-pending")
        XCTAssertTrue(text.contains("showing saved source status"), text)
        XCTAssertTrue(text.contains("hevy could not be checked. ironroad will retry"), text)
        XCTAssertTrue(text.contains("checking for missed workouts"), text)
        XCTAssertTrue(text.contains("2 queued") && text.contains("1 processing") && text.contains("3 waiting to retry"), text)
        XCTAssertTrue(text.contains("source status") && text.contains("updated. ironroad will try again"), text)
        XCTAssertTrue(text.contains("status last read") && text.contains("last completed check"), text)
        XCTAssertFalse(text.contains("check complete") || text.contains("seconds") || text.contains("minutes"), text)
    }

    func testSourceFailureLeavesRenderedStatsAndHistoryUsable() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.syncAPI.succeed(.init(configured: true, failureCode: .invalidSourceResponse))
        fixture.coordinator.setActive(true)
        await fixture.coordinator.refresh()
        let grid = try WorkoutViewHost(NavigationStack {
            PhoneSkillGridScreen(viewModel: fixture.coordinator.skills, settings: fixture.reads.settings,
                                 showsReadStatus: true)
        })
        try await settle()
        let stats = try grid.renderedText(test: self, name: "workout-source-failed-stats-retained")
        XCTAssertNotNil(stats.range(of: "\\btotal le[vy]el 16\\b", options: .regularExpression), stats)
        grid.close()
        let history = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: fixture.coordinator.history,
            isWorkoutExperience: true, syncStatus: fixture.coordinator.syncStatus))
        defer { history.close() }
        try await settle()
        let text = try history.renderedText(test: self, name: "workout-source-failed-history-retained")
        XCTAssertTrue(text.contains("hevy returned an incomplete workout list. ironroad will retry"), text)
        XCTAssertTrue(text.contains("bench day") && text.contains("83"), text)
        XCTAssertFalse(text.contains("check complete"), text)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(350)) }
}
