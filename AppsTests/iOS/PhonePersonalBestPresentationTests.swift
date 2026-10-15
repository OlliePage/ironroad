import IronroadCore
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
final class PhonePersonalBestPresentationTests: XCTestCase {
    private static let key = "personal-best-test-history"
    private static var best: WorkoutNewBestPayload {
        .init(key: "bench", name: "Bench press", skill: .chest, templateID: "bench",
              exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 5,
              previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
    }
    private static var exercise: WorkoutExercisePayload {
        .init(index: 0, title: "Bench press", templateID: "bench", sets: [
            .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                  distanceMetres: nil, durationSeconds: nil, rpe: nil,
                  attributions: [.init(skill: .chest, xp: 120)], isScored: true, message: nil)])
    }
    private static func detail(best: Bool) -> WorkoutDetailPayload {
        var value = WorkoutDetailPayload(id: "same-workout", title: "Bench day", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_800_000_000), attributions: [.init(skill: .chest, xp: 120)],
            exercises: [exercise], detailsAvailable: true, detailMessage: nil)
        value.newBests = best ? [Self.best] : nil
        return value
    }
    private static func summary(best: Bool) -> WorkoutSummaryPayload {
        var value = WorkoutSummaryPayload(id: "same-workout", title: "Bench day", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
            attributions: [.init(skill: .chest, xp: 120)], detailsAvailable: true)
        value.hasNewBest = best
        return value
    }
    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let name = "rosette-tests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return (defaults, name)
    }
    private func hasClaim(_ defaults: UserDefaults, account: String = "account-a") throws -> Bool {
        guard let data = defaults.data(forKey: Self.key) else { return false }
        var history = try JSONDecoder().decode(PersonalBestSheenHistory.self, from: data)
        return !history.claim(workoutID: "same-workout", hasNewBest: true, accountScope: account)
    }

    func testApprovedAssetAndStrictExerciseEvidence() throws {
        XCTAssertTrue(PhoneNewBestPresentation.approvedArtworkAvailable)
        let image = try XCTUnwrap(UIImage(named: "PersonalBestRosette"))
        XCTAssertEqual(image.cgImage?.width, 1254)
        XCTAssertEqual(image.cgImage?.height, 1254)
        XCTAssertEqual(PhoneNewBestPresentation.evidence(in: Self.detail(best: true), for: Self.exercise), Self.best)
        XCTAssertNil(PhoneNewBestPresentation.evidence(in: Self.detail(best: false), for: Self.exercise))
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.best)) as? [String: Any])
        for (field, value) in [("ruleVersion", 99), ("provenance", "partial"), ("exerciseIndex", 1),
                               ("setIndex", 99), ("templateID", "another-template"),
                               ("previousEstimatedOneRepMaxKilograms", 116.7), ("weightKilograms", 99)] as [(String, Any)] {
            var invalidFields = fields; invalidFields[field] = value
            let invalid = try JSONDecoder().decode(WorkoutNewBestPayload.self,
                from: JSONSerialization.data(withJSONObject: invalidFields))
            var detail = Self.detail(best: true); detail.newBests = [invalid]
            XCTAssertNil(PhoneNewBestPresentation.evidence(in: detail, for: Self.exercise), field)
        }
        fields.removeAll()
        XCTAssertEqual(Self.detail(best: true).totalXP, Self.detail(best: false).totalXP)
    }

    func testSheenStorePersistsOncePerAccountAndIgnoresNonBests() throws {
        let (defaults, _) = try isolatedDefaults()
        let first = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        XCTAssertFalse(first.claim(workoutID: "same-workout", hasNewBest: false, accountScope: "account-a"))
        XCTAssertFalse(first.claim(workoutID: "same-workout", hasNewBest: true, accountScope: ""))
        XCTAssertTrue(first.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-a"))
        let restarted = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        XCTAssertFalse(restarted.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-a"))
        XCTAssertTrue(restarted.claim(workoutID: "same-workout", hasNewBest: true, accountScope: "account-b"))
        XCTAssertTrue(try hasClaim(defaults))
        XCTAssertTrue(try hasClaim(defaults, account: "account-b"))
    }

    func testSheenTaskIdentityIncludesEvidenceAndAccount() {
        let before = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: false, accountScope: "a")
        let arrived = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: true, accountScope: "a")
        let switched = PhonePersonalBestSheen(workoutID: "same-workout", hasNewBest: true, accountScope: "b")
        XCTAssertNotEqual(before.taskIdentity, arrived.taskIdentity)
        XCTAssertNotEqual(arrived.taskIdentity, switched.taskIdentity)
    }

    func testDetailClearsAndRejectsLateOldAccountRosette() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let old = ControlledWorkoutRead(Self.detail(best: true))
        let current = ControlledWorkoutRead(Self.detail(best: false))
        let model = PhoneWorkoutDetailViewModel(workoutID: "same-workout", settings: fixture.settings,
            request: { _, key, _ in try await (key == "account-a" ? old : current).read() })
        await model.refresh()
        XCTAssertEqual(model.detail?.newBests, [Self.best])
        await old.holdNext()
        let late = Task { await model.refresh() }
        addTeardownBlock { late.cancel(); await old.releaseAll(); await late.value }
        try await old.waitForCalls(2)
        fixture.settings.readKey = "account-b"
        XCTAssertNil(model.detail, "An account change must synchronously remove the prior account's evidence")
        await model.refresh()
        XCTAssertNil(model.detail?.newBests)
        await old.release(2)
        await late.value
        XCTAssertNil(model.detail?.newBests, "Late old-account data must not restore its badge")
        XCTAssertEqual(model.detail?.totalXP, 120)
    }

    func testCancelledDetailAndDisconnectedAccountCannotRestoreOldRosette() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(Self.detail(best: true))
        let model = PhoneWorkoutDetailViewModel(workoutID: "same-workout", settings: fixture.settings,
            request: { _, _, _ in try await api.read() })
        await api.holdNext()
        let cancelled = Task { await model.refresh() }
        addTeardownBlock { cancelled.cancel(); await api.releaseAll(); await cancelled.value }
        try await api.waitForCalls(1)
        cancelled.cancel()
        await api.release(1)
        await cancelled.value
        XCTAssertNil(model.detail, "A cancelled read must not publish its old account's rosette")
        await model.refresh()
        XCTAssertEqual(model.detail?.newBests, [Self.best])
        fixture.settings.readKey = ""
        XCTAssertNil(model.detail, "Disconnect clears evidence synchronously, even before another refresh")
        XCTAssertFalse(model.isLoading)
    }

    func testLogColdReentryUsesOnlyItsAccountCacheAndRefreshesOnMount() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(WorkoutListPayload(workouts: [Self.summary(best: true)]))
        let first = fixture.history(api: api)
        await first.refresh()
        XCTAssertEqual(first.workouts.first?.hasNewBest, true)
        let restarted = fixture.history(api: api)
        XCTAssertEqual(restarted.workouts.first?.hasNewBest, true, "Normal model construction restores the scoped cache")
        await api.holdNext()
        addTeardownBlock { await api.releaseAll() }
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restarted, managesLifecycle: true)
            .environment(\.scenePhase, .active))
        defer { host.close() }
        try await api.waitForCalls(2)
        let text = try await host.renderedText(test: self, name: "personal-best-hosted-Log-cold-reentry",
            until: { $0.contains("bench day") && $0.contains("120") })
        XCTAssertTrue(text.contains("bench day"), text)
        host.close()
        await api.release(2)
        fixture.settings.readKey = "account-b"
        XCTAssertTrue(restarted.workouts.isEmpty, "Another account cannot inherit a cached row or its best flag")
        fixture.settings.readKey = "account-a"
        XCTAssertEqual(restarted.workouts.first?.hasNewBest, true)
    }

    func testActualLogRowAndDetailUseApprovedArtAndKeepXP() async throws {
        let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
        let model = fixture.history(api: ControlledWorkoutRead(.init(workouts: [Self.summary(best: true)])))
        let log = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model, managesLifecycle: true)
            .environment(\.scenePhase, .active))
        defer { log.close() }
        let rowText = try await log.renderedText(test: self, name: "personal-best-hosted-actual-Log-row",
            until: { $0.contains("bench day") && $0.contains("120") })
        XCTAssertTrue(rowText.contains("bench day") && rowText.contains("120"), rowText)
        log.close()
        let detailPayload = Self.detail(best: true)
        let detail = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: Self.summary(best: true), settings: fixture.settings,
                xpFinalizationRevision: 0, detailRequest: { _, _, _ in detailPayload })
        })
        defer { detail.close() }
        let text = try await detail.renderedText(test: self, name: "personal-best-hosted-actual-Log-detail",
            until: { $0.contains("new best") })
        XCTAssertTrue(text.contains("new best") && text.contains("110") && text.contains("116"), text)
        XCTAssertTrue(text.contains("120"), text)
        XCTAssertEqual(model.workouts.first?.totalXP, 120)
    }

    func testActualCachedRowGainsOneSheenThenDoesNotReplayAfterRemount() async throws {
        let (defaults, _) = try isolatedDefaults()
        let store = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        let state = RosetteRowState()
        let host = try WorkoutViewHost(RosetteRowFixture(state: state, store: store))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(try hasClaim(defaults))
        state.workout = Self.summary(best: true)
        try await Task.sleep(for: .milliseconds(550))
        let activeFrame = try captureRowFrame(host, name: "personal-best-sheen-active-after-evidence-arrives")
        XCTAssertTrue(try hasClaim(defaults), "The actual modifier must react when an existing cached row gains evidence")
        try await Task.sleep(for: .milliseconds(1100))
        let finishedFrame = try captureRowFrame(host, name: "personal-best-sheen-finished")
        XCTAssertNotEqual(activeFrame, finishedFrame, "A new best must visibly sweep across the actual row")
        host.close()
        let restartedStore = PhonePersonalBestSheenStore(defaults: defaults, key: Self.key)
        let remount = try WorkoutViewHost(RosetteRowFixture(state: state, store: restartedStore))
        defer { remount.close() }
        try await Task.sleep(for: .milliseconds(550))
        let reentryFrame = try captureRowFrame(remount, name: "personal-best-no-repeat-on-remount")
        XCTAssertEqual(finishedFrame, reentryFrame, "Cold persistent-store reconstruction must not replay the sheen")
        XCTAssertTrue(try hasClaim(defaults))
    }

    func testMountedDetailRetiresVisibleSummaryEnergyAndResultAcrossLiveAccounts() async throws {
        for replacement in ["account-b", ""] {
            let fixture = WorkoutReadFixture(); defer { fixture.removeCache() }
            let outcome = try phoneOutcomeFixture()
            let workoutID = try XCTUnwrap(outcome.workoutID)
            let debit = RecoveryEnergyWorkoutDebit(workoutID: workoutID,
                occurredAt: Self.summary(best: false).endedAt, title: "Amber workout", cost: 22, formulaVersion: 1)
            let energy = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: 0,
                tier: .exhausted, multiplier: .init(numerator: 1, denominator: 4), formulaVersion: 1,
                baseXP: 3948, awardedXP: 987, finalizationPolicy: .energyEvidence, evidenceSource: "cachedSnapshot")
            let summary = WorkoutSummaryPayload(id: workoutID, title: "Amber workout", startedAt: nil,
                endedAt: debit.occurredAt, exerciseCount: 0, attributions: [.init(skill: .chest, xp: 987)],
                detailsAvailable: true, recoveryEnergyDebit: debit, recoveryEnergyXP: energy)
            let original = WorkoutDetailPayload(id: workoutID, title: summary.title, startedAt: nil,
                endedAt: summary.endedAt, attributions: summary.attributions, exercises: [],
                detailsAvailable: true, detailMessage: nil)
            // Same ID, deliberately no Energy fields: it must never borrow A's summary.
            let other = ControlledWorkoutRead(WorkoutDetailPayload(id: workoutID, title: "Blue workout",
                startedAt: nil, endedAt: summary.endedAt, attributions: [.init(skill: .back, xp: 333)],
                exercises: [], detailsAvailable: true, detailMessage: nil))
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
            let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { .current(fixture.settings) })
            await inbox.refresh()
            let state = DetailScopeState()
            let host = try WorkoutViewHost(DetailScopeFixture(summary: summary, settings: fixture.settings,
                state: state, inbox: inbox, request: { _, key, _ in
                    if key == "account-a" { return original }
                    return try await other.read()
                }))
            defer { host.close() }
            let before = try await host.renderedText(test: self, name: "mounted-original-account-detail",
                until: { $0.contains("amber workout") && $0.contains("energy cost") })
            XCTAssertTrue(before.contains("amber workout") && before.contains("987") && before.contains("energy cost"), before)
            XCTAssertNotNil(before.range(of: "[vy]iew result", options: .regularExpression), before)
            // Observed parent reconstruction must not relabel the immutable A summary as B.
            fixture.settings.readKey = replacement
            inbox.connectionDidChange(.current(fixture.settings))
            if !replacement.isEmpty { await inbox.refresh() }
            let retired = try await host.renderedText(test: self, name: "mounted-retired-account-detail",
                until: { !$0.contains("amber workout") && !$0.contains("987") })
            XCTAssertFalse(retired.contains("amber workout") || retired.contains("987") || retired.contains("energy cost"), retired)
            XCTAssertNil(retired.range(of: "[vy]iew result", options: .regularExpression), retired)
            // Exercise the normal finalisation refresh trigger on the still-mounted destination.
            state.revision += 1
            try await Task.sleep(for: .milliseconds(200))
            let after = try host.renderedText(test: self, name: "retired-detail-after-refresh-trigger")
            XCTAssertFalse(after.contains("blue workout") || after.contains("amber workout") || after.contains("energy cost"), after)
            let reads = await other.calls
            XCTAssertEqual(reads, 0, "A retired destination must not start requests for a replacement account")
        }
    }

    @MainActor private final class DetailScopeState: ObservableObject {
        @Published var revision = 0
    }
    private struct DetailScopeFixture: View {
        let summary: WorkoutSummaryPayload
        @ObservedObject var settings: ConnectionSettings
        @ObservedObject var state: DetailScopeState
        let inbox: PhoneOutcomeInbox
        let request: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload
        var body: some View {
            NavigationStack {
                PhoneWorkoutDetailScreen(summary: summary, settings: settings,
                    xpFinalizationRevision: state.revision, outcomeInbox: inbox, detailRequest: request)
            }
        }
    }

    private func captureRowFrame(_ host: WorkoutViewHost, name: String) throws -> Data {
        let window = host.window
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        return try XCTUnwrap(image.pngData())
    }

    @MainActor private final class RosetteRowState: ObservableObject {
        @Published var workout = PhonePersonalBestPresentationTests.summary(best: false)
    }
    private struct RosetteRowFixture: View {
        @ObservedObject var state: RosetteRowState
        let store: PhonePersonalBestSheenStore
        var body: some View {
            PhoneWorkoutRow(workout: state.workout, accountScope: "account-a", sheenStore: store)
                .padding().background(IronroadStyle.phoneRail)
        }
    }
}
