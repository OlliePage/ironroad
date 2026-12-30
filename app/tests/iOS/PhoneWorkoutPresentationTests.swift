import CryptoKit
import IronroadCore
import SwiftUI
import Testing
import Vision
import XCTest
@testable import Ironroad

/// What a release does not wait for. It waits for the tests that protect a player's history, or that would stop a
/// broken app. One that draws a page to read its words, its sizes or a rare moment waits for the day's full run
/// (`make -C tools app-check-full`). Only `tools/scripts/app_check.py` says that it is a release: in the full run, in Xcode and
/// asked for by name, every test runs.
enum ReleaseCheck {
    static let isRunning = ProcessInfo.processInfo.environment["RELEASE_CHECK"] != nil

    /// The first line of an XCTest that a release leaves out, with the reason.
    static func leavesOut(_ why: String) throws {
        if isRunning { throw XCTSkip("A release does not wait for this: \(why)") }
    }
}

extension Trait where Self == ConditionTrait {
    /// The same for a `@Test` or a `@Suite`.
    static func notBeforeARelease(_ why: Comment) -> Self { .disabled(if: ReleaseCheck.isRunning, why) }
}

@MainActor
final class PhoneWorkoutPresentationTests: XCTestCase {
    /// The house pixel face's V reads to OCR as y ("yiew result"), as
    /// `[vy]iew le[vy]els` below already allows.
    static let viewResult = "[vy]iew result"

    /// Ollie, 10 Oct 2026 (TestFlight): replay "Progression / Award / Decay
    /// adjustment" lines never appear on a Log row; they live only inside a
    /// fold on the workout detail.
    func testLogRowShowsNoHistoryAdjustmentLines() async throws {
        try ReleaseCheck.leavesOut("reads the words of a row in the Log")
        let at = Date(timeIntervalSince1970: 1_791_615_480)
        let adjustments = [("projection", 69.0), ("award", 700), ("decay", -14)].enumerated().map { i, item in
            WorkoutHistoryAdjustmentPayload(id: "\(item.0):\(i)", occurredAt: at, kind: item.0, xpChange: item.1)
        }
        let ended = Date(timeIntervalSince1970: 1_791_612_000)
        let summary = WorkoutSummaryPayload(id: "pull", title: "Pull day", startedAt: ended.addingTimeInterval(-3_600),
            endedAt: ended, exerciseCount: 1, attributions: [.init(skill: .back, xp: 3_210)], detailsAvailable: true,
            historyAdjustments: adjustments)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://adjustment-row.invalid"
        settings.readKey = "adjustment-row"
        let viewModel = PhoneAdventureLogViewModel(settings: settings, request: { _, _ in WorkoutListPayload(workouts: [summary]) })
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: settings, unseenOutcomeCount: 0,
            openOutcomeInbox: {}, viewModel: viewModel))
        defer { host.close() }
        await viewModel.refresh()
        let text = try await host.renderedText(test: self, name: "log-row-without-adjustments", until: { $0.contains("pull day") })
        XCTAssertTrue(text.contains("pull day") && text.contains("back"), text)
        // The house face's "j" makes Vision read "ad justment".
        XCTAssertFalse(text.contains("justment"), "Adjustment lines are folded away from Log rows: \(text)")
    }

    /// An activity recorded in Apple Health says how long it was. An award from
    /// before activities were scored stores one moment as both its ends, which
    /// must not read as "0 min".
    func testAppleHealthRowsShowTheirMinutes() async throws {
        try ReleaseCheck.leavesOut("reads the words of a row in the Log")
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        func row(_ id: String, _ title: String, from started: Date) -> WorkoutSummaryPayload {
            WorkoutSummaryPayload(id: id, title: title, startedAt: started, endedAt: ended, exerciseCount: 0,
                attributions: [.init(skill: .endurance, xp: 3_210)], detailsAvailable: false)
        }
        let rows = [row("activity-health-ride", "Cycling", from: ended.addingTimeInterval(-900)),
                    row("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", "Older award", from: ended)]
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://health-row.invalid"
        settings.readKey = "health-row"
        let viewModel = PhoneAdventureLogViewModel(settings: settings, request: { _, _ in WorkoutListPayload(workouts: rows) })
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: settings, unseenOutcomeCount: 0,
            openOutcomeInbox: {}, viewModel: viewModel))
        defer { host.close() }
        await viewModel.refresh()
        let text = try await host.renderedText(test: self, name: "log-rows-from-apple-health", until: {
            $0.contains("cycling") && $0.contains("older award")
        })
        XCTAssertTrue(text.contains("cycling") && text.contains("older award"), text)
        XCTAssertEqual(text.components(separatedBy: "recorded in apple health").count - 1, 2, text)
        XCTAssertTrue(text.contains("15 min"), text)
        XCTAssertFalse(text.contains("0 min"), text)
    }

    /// "Recorded in Apple Health" fills the column beside the XP figure, so how long it took
    /// goes on a line of its own. On one line the row broke after the dot and left it hanging.
    func testAnAppleHealthRowPutsItsLengthOnALineOfItsOwn() {
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        func metadata(_ id: String, exercises: Int) -> String {
            PhoneWorkoutRow(workout: WorkoutSummaryPayload(id: id, title: "Cycling",
                startedAt: ended.addingTimeInterval(-900), endedAt: ended, exerciseCount: exercises,
                attributions: [.init(skill: .endurance, xp: 38_210)], detailsAvailable: exercises > 0)).metadata
        }
        XCTAssertEqual(metadata("activity-health-ride", exercises: 0), "Recorded in Apple Health\n15 min")
        XCTAssertEqual(metadata("workout", exercises: 5), "5 exercises  ·  15 min")
    }

    /// An activity takes a row of its own once its Hevy workout is deleted, and
    /// that row must not credit Apple Health with Hevy's recording.
    func testARowNamesTheAppThatRecordedItsActivity() async throws {
        try ReleaseCheck.leavesOut("reads the words of a row in the Log")
        let rows = [("activity-hevy-w-4", "Rowing"), ("activity-health-ride", "Cycling")].map { id, title in
            WorkoutSummaryPayload(id: id, title: title, startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_792_068_900),
                exerciseCount: 0, attributions: [.init(skill: .conditioning, xp: 701)], detailsAvailable: true)
        }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://recorded-by.invalid"
        settings.readKey = "recorded-by"
        let viewModel = PhoneAdventureLogViewModel(settings: settings, request: { _, _ in WorkoutListPayload(workouts: rows) })
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: settings, unseenOutcomeCount: 0,
            openOutcomeInbox: {}, viewModel: viewModel))
        defer { host.close() }
        await viewModel.refresh()
        let text = try await host.renderedText(test: self, name: "log-rows-name-their-app", until: {
            $0.contains("rowing") && $0.contains("cycling")
        })
        XCTAssertEqual(text.components(separatedBy: "recorded in hevy").count - 1, 1, text)
        XCTAssertEqual(text.components(separatedBy: "recorded in apple health").count - 1, 1, text)
    }

    /// An older Apple Health award stores one moment as both its ends, so its
    /// page must give no length rather than "0 MIN".
    func testAPageHeaderLeavesOutALengthUnderAMinute() async throws {
        try ReleaseCheck.leavesOut("reads the words of a page's heading")
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        XCTAssertNil(PhoneLogFormat.workoutDuration(startedAt: ended, endedAt: ended))
        XCTAssertNil(PhoneLogFormat.workoutDuration(startedAt: ended.addingTimeInterval(-59), endedAt: ended))
        XCTAssertEqual(PhoneLogFormat.workoutDuration(startedAt: ended.addingTimeInterval(-60), endedAt: ended), "1 min")

        func header(_ id: String, from started: Date) async throws -> String {
            let xp: [WorkoutXPAttributionPayload] = [.init(skill: .endurance, xp: 3_210)]
            let detail = WorkoutDetailPayload(id: id, title: "Cycling", startedAt: started, endedAt: ended,
                attributions: xp, exercises: [], detailsAvailable: false, detailMessage: nil)
            let host = try WorkoutViewHost(NavigationStack {
                PhoneWorkoutDetailScreen(
                    summary: .init(id: id, title: "Cycling", startedAt: started, endedAt: ended, exerciseCount: 0,
                                   attributions: xp, detailsAvailable: false),
                    settings: Self.adjustmentSettings(), xpFinalizationRevision: 0, detailRequest: { _, _, _ in detail })
            })
            defer { host.close() }
            return try await host.renderedText(test: self, name: "page-header-\(id)",
                until: { $0.contains("cycling") && $0.contains("2026") })
        }
        let ride = try await header("activity-health-ride", from: ended.addingTimeInterval(-900))
        XCTAssertTrue(ride.contains("15 min"), ride)
        let older = try await header("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", from: ended)
        XCTAssertTrue(older.contains("2026"), older)
        XCTAssertNil(older.range(of: #"\b[0o] ?min\b"#, options: .regularExpression), older)
    }

    private static func adjustmentFixtures() -> (WorkoutSummaryPayload, WorkoutDetailPayload) {
        let at = Date(timeIntervalSince1970: 1_791_615_480)
        let adjustments = [("projection", 69.0), ("award", 700), ("decay", -14)].enumerated().map { i, item in
            WorkoutHistoryAdjustmentPayload(id: "\(item.0):\(i)", occurredAt: at, kind: item.0, xpChange: item.1)
        }
        let ended = Date(timeIntervalSince1970: 1_791_612_000)
        let attributions: [WorkoutXPAttributionPayload] = [.init(skill: .back, xp: 3_210)]
        let summary = WorkoutSummaryPayload(id: "pull", title: "Pull day", startedAt: ended.addingTimeInterval(-3_600),
            endedAt: ended, exerciseCount: 1, attributions: attributions, detailsAvailable: true,
            historyAdjustments: adjustments)
        let detail = WorkoutDetailPayload(id: "pull", title: "Pull day", startedAt: summary.startedAt, endedAt: ended,
            attributions: attributions, exercises: [
                .init(index: 0, title: "Bent Over Row (Barbell)", templateID: nil, sets: [
                    .init(index: 0, type: "normal", weightKilograms: 70, repetitions: 8, distanceMetres: nil,
                          durationSeconds: nil, rpe: nil, attributions: attributions, isScored: true, message: nil)])],
            detailsAvailable: true, detailMessage: nil, historyAdjustments: adjustments)
        return (summary, detail)
    }

    private static func adjustmentSettings() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://adjustment-\(UUID().uuidString.lowercased()).invalid"
        settings.readKey = "adjustment"
        return settings
    }

    /// Ollie, 10 Oct 2026: on the workout detail the adjustment lines sit two
    /// folds deep (WORKOUT DETAILS, then XP ADJUSTMENTS), both closed.
    func testLogDetailKeepsAdjustmentsInsideClosedFolds() async throws {
        try ReleaseCheck.leavesOut("reads what a closed fold hides")
        let (summary, detail) = Self.adjustmentFixtures()
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: summary, settings: Self.adjustmentSettings(), xpFinalizationRevision: 0,
                                     detailRequest: { _, _, _ in detail })
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "log-detail-folds-closed",
            until: { $0.contains("bent over row") })
        XCTAssertTrue(text.contains("workout details"), text)
        // The house face's "j" makes Vision read "ad justment".
        XCTAssertFalse(text.contains("justment"), "Adjustments stay folded: \(text)")
    }

    func testOpeningBothFoldsShowsEveryAdjustment() async throws {
        try ReleaseCheck.leavesOut("reads the words inside two folds")
        let (summary, detail) = Self.adjustmentFixtures()
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: summary, settings: Self.adjustmentSettings(), xpFinalizationRevision: 0,
                                     detailRequest: { _, _, _ in detail }, foldsExpandedInitially: true)
        })
        defer { host.close() }
        func scrollView(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        _ = try await host.renderedText(test: self, name: "log-detail-folds-open-top", until: { $0.contains("bent over row") })
        if let scroll = scrollView(host.window) {
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
        }
        let text = try await host.renderedText(test: self, name: "log-detail-folds-open", until: { $0.contains("700") })
        XCTAssertTrue(text.contains("workout details") && text.contains("xp ad"), text)
        XCTAssertTrue(text.contains("+69") && text.contains("+700") && text.contains("14"), text)
    }

    @Observable
    final class Latest {
        var workout: WorkoutSummaryPayload
        init(_ workout: WorkoutSummaryPayload) { self.workout = workout }
    }

    private struct FromHome: View {
        let latest: Latest
        let settings: ConnectionSettings
        let detail: @Sendable () async throws -> WorkoutDetailPayload
        var body: some View {
            VStack(spacing: 0) {
                // On top, as in the app. Below a line of text its bar hides the page's title.
                NavigationStack {
                    PhoneWorkoutDetailScreen(summary: latest.workout, settings: settings, xpFinalizationRevision: 0,
                                             detailRequest: { [detail] _, _, _ in try await detail() })
                }
                Text("Latest: \(latest.workout.title)")
            }
        }
    }

    /// Home passes whichever workout is latest. A page open when another lands
    /// stays with its own, as last read.
    func testAnOpenPageStaysWithItsWorkoutWhenANewerOneLands() async throws {
        try ReleaseCheck.leavesOut("a rare moment: a workout lands while another one's page is open")
        let (opened, detail) = Self.adjustmentFixtures()
        let renamed = WorkoutSummaryPayload(id: opened.id, title: "Back day", startedAt: opened.startedAt,
            endedAt: opened.endedAt, exerciseCount: 1, attributions: opened.attributions, detailsAvailable: true)
        let newer = WorkoutSummaryPayload(id: "legs", title: "Leg day", startedAt: opened.endedAt,
            endedAt: opened.endedAt.addingTimeInterval(3_600), exerciseCount: 1, attributions: opened.attributions,
            detailsAvailable: true)
        // Its header has only the summary to go by until the details are in.
        let read = ControlledWorkoutRead(detail)
        await read.holdNext()
        let latest = Latest(opened)
        let host = try WorkoutViewHost(FromHome(latest: latest, settings: Self.adjustmentSettings(),
                                                detail: { try await read.read() }))
        _ = try await host.renderedText(test: self, name: "log-detail-opened", until: { $0.contains("latest: pull day") })
        latest.workout = renamed
        let reread = try await host.renderedText(test: self, name: "log-detail-renamed", until: { $0.components(separatedBy: "back day").count > 2 })
        latest.workout = newer
        let after = try await host.renderedText(test: self, name: "log-detail-newer-landed", until: { $0.contains("latest: leg day") && $0.contains("back day") })
        await read.releaseAll()
        host.close()
        XCTAssertEqual(reread.components(separatedBy: "back day").count - 1, 2, reread)
        XCTAssertEqual(after.components(separatedBy: "leg day").count - 1, 1, after)
        XCTAssertTrue(after.contains("back day"), after)
    }

    /// An entry from Apple Health has no sets to show and is missing nothing, so while
    /// its page waits for the details it must not call itself an old record.
    func testAnAppleHealthPageStillWaitingIsNotCalledASummaryOnlyRecord() async throws {
        try ReleaseCheck.leavesOut("reads the words of a page that is still waiting")
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        let ride = WorkoutSummaryPayload(id: "activity-health-ride", title: "Cycling",
            startedAt: ended.addingTimeInterval(-900), endedAt: ended, exerciseCount: 0,
            attributions: [.init(skill: .endurance, xp: 3_210)], detailsAvailable: false)
        let read = ControlledWorkoutRead(WorkoutDetailPayload(id: ride.id, title: ride.title, startedAt: ride.startedAt,
            endedAt: ended, attributions: ride.attributions, exercises: [], detailsAvailable: false, detailMessage: nil))
        await read.holdNext()
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: ride, settings: Self.adjustmentSettings(), xpFinalizationRevision: 0,
                                     detailRequest: { _, _, _ in try await read.read() })
        })
        let text = try await host.renderedText(test: self, name: "log-detail-apple-health-waiting",
            until: { $0.contains("cycling") && $0.contains("opening") })
        await read.releaseAll()
        host.close()
        XCTAssertTrue(text.contains("cycling") && text.contains("opening"), text)
        XCTAssertFalse(text.contains("only record") || text.contains("predates"), text)
    }

    /// These pages tell the player what their server was sent. An award that
    /// starts to carry more has to say so on them.
    func testHealthAwardPagesSayWhatTheServerIsSent() async throws {
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        let id = "derived-0b2f6c1e-5a7d-4f3b-9c8e-1d2a3b4c5d6e"
        let award = DerivedAwardRequest(awardID: id, source: "healthkit.mindful-minutes", skill: .prayer, xp: 640,
                                        occurredAt: ended, formulaVersion: 7)
        XCTAssertEqual(Set(Mirror(reflecting: award).children.compactMap(\.label)),
                       ["awardID", "source", "skill", "xp", "occurredAt", "formulaVersion", "startedAt", "localDay", "creditedMinutes"])
        for text in [HealthAwardCopy.credited(.mindfulSession), HealthAwardCopy.credited(.mobilitySession), HealthAwardCopy.mindfulRecord] {
            XCTAssertTrue(["Ironroad's server gets", "ID", "start and finish times", "minutes", "XP"].allSatisfy(text.contains), text)
        }

        let session = WorkoutSummaryPayload(id: id, title: "Mindful minutes", startedAt: nil, endedAt: ended, exerciseCount: 0,
                                            attributions: [.init(skill: .prayer, xp: 640)], detailsAvailable: false)
        let read = ControlledWorkoutRead(WorkoutDetailPayload(id: id, title: session.title, startedAt: nil, endedAt: ended,
            attributions: session.attributions, exercises: [], detailsAvailable: false, detailMessage: nil))
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(summary: session, settings: Self.adjustmentSettings(), xpFinalizationRevision: 0,
                                     detailRequest: { _, _, _ in try await read.read() })
        })
        defer { host.close() }
        let shown = try await host.renderedText(test: self, name: "log-detail-mindful-award", until: { $0.contains("finish times") })
        XCTAssertTrue(shown.contains("finish times"), shown)
    }

    /// Ollie, 10 Oct 2026: a skill page's XP history keeps adjustment entries
    /// out of the list, inside a closed XP ADJUSTMENTS fold.
    func testSkillHistoryFoldsAdjustmentEntriesAway() async throws {
        try ReleaseCheck.leavesOut("reads the words of a skill's history")
        let at = Date(timeIntervalSince1970: 1_791_615_480)
        let entries: [SkillLedgerEntryPayload] = [
            .init(id: "w:conditioning", workoutID: "w", workoutTitle: "Morning run", occurredAt: at.addingTimeInterval(-7_200),
                  exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 410, kind: "earned", detailsAvailable: false),
            .init(id: "projection:1:conditioning", workoutID: "projection:1", workoutTitle: "Progression adjustment",
                  occurredAt: at, exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 69,
                  kind: SkillLedgerEntryKind.projectionAdjustment, detailsAvailable: false),
            .init(id: "decay:1:conditioning", workoutID: "decay:1", workoutTitle: "Decay adjustment",
                  occurredAt: at, exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: -14,
                  kind: SkillLedgerEntryKind.decayAdjustment, detailsAvailable: false)
        ]
        let ledger = SkillLedgerPayload(skill: Skill.conditioning.rawValue, displayName: "Conditioning",
                                        activeEffects: [], entries: entries, hasMore: false)
        let settings = Self.adjustmentSettings()
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cacheRoot) }
        let grid = SkillGridViewModel(settings: settings, cache: .skills(rootURL: cacheRoot),
            request: { _, _ in SkillsPayload(skills: [
                .init(skill: Skill.conditioning.rawValue, displayName: "Conditioning", level: 20, earnedXP: 4_470,
                      grantedXP: 0, totalXP: 4_470, xpToNextLevel: 400, progress: 0.5)
            ], totalLevel: 34) })
        await grid.refresh()
        let snapshot = SkillSnapshot(skill: .conditioning, level: 20, currentLevel: nil, progress: 0.5, earnedXP: 4_470,
            grantedXP: 0, totalXP: 4_470, xpToNextLevel: 400, decayDaysRemaining: nil, hasPet: false, isLagging: false)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneSkillDetailScreen(snapshot: snapshot, skillGridViewModel: grid, settings: settings,
                                   refreshSkills: {}, ledgerRequest: { _ in ledger })
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "skill-history-adjustments-folded",
            until: { $0.contains("morning run") })
        XCTAssertTrue(text.contains("morning run") && text.contains("xp adjustments"), text)
        XCTAssertFalse(text.contains("justment ·") || text.contains("progression ad") || text.contains("decay ad"), text)
        // F21 of the 3 October audit: the skill's own page says how far the next level is.
        // Vision can run words this small together, so the spaces are left out.
        XCTAssertTrue(text.filter { !$0.isWhitespace }.contains("400xptolevel21"), text)
    }

    /// Two walks on one day differ only in when they were, and a row that opens nothing
    /// is the one place to say so. A row with its sets behind it leaves the time to them.
    func testSkillHistoryRowsThatOpenNothingSayTheTime() async throws {
        try ReleaseCheck.leavesOut("reads the words of a skill's history")
        let morning = Date(timeIntervalSince1970: 1_791_614_280) // 07:38 in London
        func walk(_ id: String, at: Date) -> SkillLedgerEntryPayload {
            .init(id: id, workoutID: "activity-health-\(id)", workoutTitle: "Walking", occurredAt: at,
                  exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 410, kind: "earned", detailsAvailable: false)
        }
        let entries = [walk("late", at: morning.addingTimeInterval(9 * 60)), walk("early", at: morning),
            SkillLedgerEntryPayload(id: "sets", workoutID: "w", workoutTitle: "Leg day", occurredAt: morning.addingTimeInterval(15 * 60),
                exerciseIndex: 0, exerciseTitle: "Sled Push", setCount: 3, xp: 120, kind: "earned", detailsAvailable: true)]
        let ledger = SkillLedgerPayload(skill: Skill.conditioning.rawValue, displayName: "Conditioning",
                                        activeEffects: [], entries: entries, hasMore: false)
        let settings = Self.adjustmentSettings()
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cacheRoot) }
        let grid = SkillGridViewModel(settings: settings, cache: .skills(rootURL: cacheRoot),
                                      request: { _, _ in SkillsPayload(skills: [], totalLevel: 15) })
        let snapshot = SkillSnapshot(skill: .conditioning, level: 20, currentLevel: nil, progress: 0.5, earnedXP: 4_470,
            grantedXP: 0, totalXP: 4_470, xpToNextLevel: 400, decayDaysRemaining: nil, hasPet: false, isLagging: false)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneSkillDetailScreen(snapshot: snapshot, skillGridViewModel: grid, settings: settings,
                                   refreshSkills: {}, ledgerRequest: { _ in ledger })
        })
        defer { host.close() }
        func says(_ minutes: String, _ text: String) -> Bool {
            text.range(of: "[:.;]\\s?\(minutes)", options: .regularExpression) != nil
        }
        let text = try await host.renderedText(test: self, name: "skill-history-times",
            until: { $0.contains("sled push") && says("38", $0) && says("47", $0) })
        XCTAssertTrue(says("38", text) && says("47", text), "The two walks read the same: \(text)")
        XCTAssertTrue(text.contains("sled push"), text)
        XCTAssertFalse(says("53", text), text)
    }

    func testSharedWorkoutDetailOnlyOffersAnActualScopedResult() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://workout-result-\(UUID().uuidString.lowercased()).invalid"
        settings.readKey = "isolated-result-read"
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api },
            identityProvider: { .current(settings) })
        let host = try WorkoutViewHost(WorkoutDetailResultHost(
            summary: try resultSummary(outcome), settings: settings, inbox: inbox))
        defer { host.close() }
        try await settle()
        let absent = try host.renderedText(test: self, name: "workout-detail-without-canonical-result")
        XCTAssertNil(absent.range(of: Self.viewResult, options: .regularExpression), absent)

        // Arrival updates the same mounted detail through its observed inbox.
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        try await settle()
        let matched = try host.renderedText(test: self, name: "workout-detail-known-canonical-result")
        XCTAssertNotNil(matched.range(of: Self.viewResult, options: .regularExpression), matched)
        let marks = await api.markedEventIDs()
        XCTAssertTrue(marks.isEmpty, "Showing the result link is not a canonical render.")
        host.close()

        let otherWorkout = try WorkoutViewHost(WorkoutDetailResultHost(
            summary: try resultSummary(outcome, workoutID: "different-source-workout"),
            settings: settings, inbox: inbox))
        try await settle()
        let unmatched = try otherWorkout.renderedText(test: self, name: "workout-detail-unmatched-workout-id")
        XCTAssertNil(unmatched.range(of: Self.viewResult, options: .regularExpression), unmatched)
        otherWorkout.close()

        let otherSettings = ConnectionSettings.preview()
        otherSettings.serverURLString = "https://different-result-account.invalid"
        otherSettings.readKey = "isolated-other-result-read"
        let otherScope = try WorkoutViewHost(WorkoutDetailResultHost(
            summary: try resultSummary(outcome), settings: otherSettings, inbox: inbox))
        defer { otherScope.close() }
        try await settle()
        let wrongScope = try otherScope.renderedText(test: self, name: "workout-detail-wrong-account-result")
        XCTAssertNil(wrongScope.range(of: Self.viewResult, options: .regularExpression), wrongScope)
        let exactReads = await api.outcomeRequestCount()
        let lists = await api.listRequestCount()
        XCTAssertEqual(exactReads, 0, "The link must not introduce a separate canonical lookup request.")
        XCTAssertEqual(lists, 1)
    }

    func testKnownWorkoutResultUsesCanonicalScreenAndAcknowledgesItsOriginalIdentityOnce() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://workout-result-route-\(UUID().uuidString.lowercased()).invalid"
        settings.readKey = "isolated-result-route-read"
        let outcome = try phoneOutcomeFixture()
        let workoutID = try XCTUnwrap(outcome.workoutID)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { .current(settings) })
        await inbox.refresh()
        let host = try WorkoutViewHost(WorkoutDetailResultHost(
            summary: try resultSummary(outcome), settings: settings, inbox: inbox))
        defer { inbox.presentedDetail = nil; host.close() }
        try await settle()
        let selected = try XCTUnwrap(inbox.canonicalWorkout(for: workoutID, connection: .current(settings)))
        let captured = inbox.presentationIdentity
        // Exercise the exact captured action's route and real full-screen
        // render boundary. The configured UI acceptance separately taps it.
        inbox.open(selected, identity: captured)
        try await settle()
        XCTAssertEqual(inbox.presentedDetail?.id, outcome.id)
        XCTAssertEqual(inbox.presentedDetail?.item?.workoutOutcome?.totalXP, outcome.totalXP)
        let text = try host.renderedText(test: self, name: "workout-detail-opens-canonical-result")
        // The paged parchment dialog is gone (14 September): the known
        // canonical result opens straight onto its complete receipt.
        XCTAssertFalse(text.contains("congratulations") || text.contains("tap here to continue"), text)
        // Since 10 Oct 2026 it opens on the level-up cards, with no totals tiles.
        XCTAssertTrue(text.contains("skills grown") && text.contains("skill xp"), text)
        XCTAssertFalse(text.contains("total level"), text)
        XCTAssertNotNil(text.range(of: "[vy]iew le[vy]els", options: .regularExpression), text)
        // The mark is sent by a task of its own, which a busy Mac can hold back past the drawing.
        let marking = ContinuousClock.now + workoutTestWaitLimit
        while await api.markedEventIDs().isEmpty, ContinuousClock.now < marking {
            try await Task.sleep(for: .milliseconds(20))
        }
        let firstMarks = await api.markedEventIDs()
        XCTAssertEqual(firstMarks, [outcome.id])
        XCTAssertEqual(inbox.unseenCount, 0)

        inbox.presentedDetail = nil
        try await settle()
        let returned = try host.renderedText(test: self, name: "workout-detail-seen-result-remains-available")
        XCTAssertNotNil(returned.range(of: Self.viewResult, options: .regularExpression), returned)
        let seen = try XCTUnwrap(inbox.canonicalWorkout(for: workoutID, connection: .current(settings)))
        inbox.open(seen, identity: inbox.presentationIdentity)
        try await settle()
        XCTAssertEqual(inbox.presentedDetail?.id, outcome.id)
        let repeatedMarks = await api.markedEventIDs()
        XCTAssertEqual(repeatedMarks, [outcome.id])
        let exactReads = await api.outcomeRequestCount()
        XCTAssertEqual(exactReads, 0)
    }

    func testDepartingHistoryCannotReplaceNewerWorkoutCache() async throws {
        let reads = WorkoutReadFixture()
        defer { reads.removeCache() }
        let oldAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "initial-history"))
        let old = reads.history(api: oldAPI)
        let revision = HistoryRevision()
        let host = try WorkoutViewHost(HistoryHost(settings: reads.settings,
            model: old, revision: revision).environment(\.scenePhase, .active))
        defer { host.close() }
        try await settle()
        try await oldAPI.waitForCalls(1)
        await oldAPI.succeed(workoutHistoryFixture(id: "late-history"))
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

    func testRetainedRootRendersChangesFromItsSharedProgressModel() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let host = try WorkoutViewHost(root(fixture, runsLiveRefreshes: false))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "unified-root-seed-stats")
        XCTAssertTrue(text.contains("chest") && text.contains("prayer"), text)
        XCTAssertFalse(fixture.coordinator.isActive)
        // The resource bar rests over the list's last line until it is scrolled.
        try host.scrollMainContentToBottom()
        assertRenderedTotal(15, in: try host.renderedText(test: self, name: "unified-root-seed-total"))

        // Keep the same mounted root. A separate root-owned Stats model
        // would leave its rendered level at 15 after this real fixture read.
        await fixture.coordinator.skills.refresh()
        try await settle()
        XCTAssertEqual(fixture.coordinator.skills.totalLevel, 16)
        assertRenderedTotal(16, in: try host.renderedText(test: self, name: "unified-root-shared-stats-update"))
        let reads = await fixture.skillsAPI.calls
        XCTAssertEqual(reads, 1)
        XCTAssertFalse(fixture.coordinator.isActive)
    }

    func testParentReconstructionKeepsDefaultCoordinatorHistoryOwner() async throws {
        let settings = ConnectionSettings.preview()
        let identifier = UUID().uuidString.lowercased()
        settings.serverURLString = "https://root-reconstruction-\(identifier).invalid"
        settings.readKey = "isolated-parent-reconstruction-read"
        let scope = ReadRequestIdentity.current(settings).scope
        let cache = ReadSnapshotCache<WorkoutListPayload>.history()
        let cacheFile = cache.fileURL(scope: scope)
        guard !FileManager.default.fileExists(atPath: cacheFile.path) else {
            XCTFail("The unique fake history scope must not replace an existing cache file.")
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(identifier)
        defer {
            try? FileManager.default.removeItem(at: cacheFile)
            try? FileManager.default.removeItem(at: directory)
        }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let original = WorkoutListPayload(workouts: [.init(
            id: "original-\(identifier)", title: "Morning workout", startedAt: nil,
            endedAt: date, exerciseCount: 1, attributions: [.init(skill: .chest, xp: 83)],
            detailsAvailable: true)])
        let replacement = WorkoutListPayload(workouts: [.init(
            id: "replacement-\(identifier)", title: "Evening workout", startedAt: nil,
            endedAt: date, exerciseCount: 1, attributions: [.init(skill: .chest, xp: 174)],
            detailsAvailable: true)])
        try cache.save(original, at: date, scope: scope)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let reconstruction = PhoneRootReconstruction()
        let host = try WorkoutViewHost(ReconstructingPhoneRoot(
            reconstruction: reconstruction,
            viewModel: SkillGridViewModel(settings: settings,
                cache: .skills(rootURL: directory),
                request: { _, _ in throw SkillsAPIError.transport }),
            settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: directory.appendingPathComponent("energy")),
                permitsRefresh: { false }),
            notifications: notifications(inbox)))
        defer { host.close() }
        try await settle()
        try host.scrollMainContentToBottom()
        try await settle()
        let before = try host.renderedText(test: self, name: "default-root-original-history-owner")
        XCTAssertTrue(before.contains("morning workout"), before)
        XCTAssertFalse(before.contains("evening workout"), before)
        XCTAssertTrue(reconstruction.evaluatedGenerations.contains(0))

        // Only a newly constructed candidate would load this changed disk
        // snapshot. The existing owner has no live refresh and still owns A.
        try cache.save(replacement, at: date.addingTimeInterval(60), scope: scope)
        reconstruction.generation += 1
        try await settle()
        XCTAssertTrue(reconstruction.evaluatedGenerations.contains(1), "The parent must actually reconstruct the root value.")
        try host.scrollMainContentToBottom()
        try await settle()
        let after = try host.renderedText(test: self, name: "default-root-retained-history-after-parent-rebuild")
        XCTAssertTrue(after.contains("morning workout"), after)
        XCTAssertFalse(after.contains("evening workout"), after)
        XCTAssertEqual(try cache.load(scope: scope)?.value, replacement)
        let outcomeReads = await api.listRequestCount()
        XCTAssertEqual(outcomeReads, 0, "The inactive root must not mask reconstruction with a live refresh.")
    }

    func testBackgroundRefreshKeepsSkillsScrollGeometryStable() async throws {
        try ReleaseCheck.leavesOut("measures whether a page moves as it is read again")
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.skills.refresh()
        let host = try WorkoutViewHost(root(fixture, runsLiveRefreshes: false))
        defer { host.close() }
        try await settle()
        let before = try scrollGeometry(host)
        await fixture.skillsAPI.holdNext()
        let refresh = Task { await fixture.coordinator.skills.refresh() }
        try await fixture.skillsAPI.waitForCalls(2)
        try await settle()
        XCTAssertEqual(try scrollGeometry(host), before, "Starting a background refresh must not move the Skills content.")
        await fixture.skillsAPI.release(2)
        await refresh.value
        try await settle()
        XCTAssertEqual(try scrollGeometry(host), before, "Completing the refresh must retain the same content height and offset.")
    }

    func testBackgroundDiagnosticsKeepSettingsScrollGeometryStable() async throws {
        try ReleaseCheck.leavesOut("measures whether a page moves as it is read again")
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.skills.refresh()
        await fixture.coordinator.syncStatus.refresh()
        let host = try WorkoutViewHost(SettingsScreen(settings: fixture.reads.settings,
            notifications: notifications(fixture.inbox), skillModel: fixture.coordinator.skills,
            syncStatus: fixture.coordinator.syncStatus))
        defer { host.close() }
        try await settle()
        try host.scrollMainContentToBottom()
        let before = try scrollGeometry(host)
        await fixture.syncAPI.holdNext()
        let refresh = Task { await fixture.coordinator.syncStatus.refresh() }
        try await fixture.syncAPI.waitForCalls(2)
        try await settle()
        XCTAssertEqual(try scrollGeometry(host), before)
        await fixture.syncAPI.release(2)
        await refresh.value
        try await settle()
        XCTAssertEqual(try scrollGeometry(host), before)
    }

    private func scrollGeometry(_ host: WorkoutViewHost) throws -> [CGFloat] {
        func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
        host.window.layoutIfNeeded()
        let scroll = try XCTUnwrap(descendants(host.window).compactMap { $0 as? UIScrollView }
            .filter { !$0.isHidden && $0.isScrollEnabled && $0.bounds.width > 0 && $0.bounds.height > 0 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height })
        return [scroll.contentSize.width, scroll.contentSize.height, scroll.contentOffset.x, scroll.contentOffset.y,
                scroll.bounds.width, scroll.bounds.height]
    }

    func testCachedStatsRetainNumbersWithoutDiagnostics() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.skills.refresh()
        await fixture.skillsAPI.fail(.transport)
        let restored = fixture.reads.skills(api: fixture.skillsAPI)
        await restored.refresh()
        let host = try WorkoutViewHost(NavigationStack {
            PhoneSkillGridScreen(viewModel: restored, settings: fixture.reads.settings)
        })
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-offline-stats")
        assertRenderedTotal(16, in: text)
        XCTAssertFalse(text.contains("last updated"), text)
        XCTAssertFalse(text.contains("reach the server"), text)
        XCTAssertFalse(text.contains("hevy synced"), text)
    }

    func testAdventureLogRootKeepsNativeBarHiddenAndTabsReadableAfterScrolling() async throws {
        try ReleaseCheck.leavesOut("looks at where the Log's tabs stand")
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.historyAPI.succeed(.init(workouts: (0..<12).flatMap {
            workoutHistoryFixture(id: "log-scroll-\($0)").workouts
        }))
        await fixture.coordinator.history.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: fixture.coordinator.history)
            .environment(\.isPhoneShellOverlay, true))
        defer { host.close() }
        try await settle()

        func controllers(_ root: UIViewController) -> [UIViewController] {
            [root] + root.children.flatMap(controllers)
        }
        let root = try XCTUnwrap(host.window.rootViewController)
        let navigation = try XCTUnwrap(controllers(root).compactMap { $0 as? UINavigationController }.first)
        XCTAssertTrue(navigation.isNavigationBarHidden,
                      "The shell already owns the header; a native bar can blur the Log's first row.")

        func views(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(views) }
        let scroll = try XCTUnwrap(views(host.window).compactMap { $0 as? UIScrollView }
            .filter { !$0.isHidden && $0.isScrollEnabled && $0.bounds.width > 0 && $0.bounds.height > 0 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height })
        XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height,
                             "The fixture must exercise a genuinely scrolling log.")
        scroll.setContentOffset(CGPoint(x: 0, y: 80), animated: false)
        try await settle()
        scroll.setContentOffset(CGPoint(x: -scroll.adjustedContentInset.left,
                                       y: -scroll.adjustedContentInset.top), animated: false)
        let text = try await host.renderedText(test: self, name: "log-tabs-after-scroll",
            until: { $0.contains("workouts") && $0.contains("lifts") })
        XCTAssertTrue(text.contains("workouts") && text.contains("lifts"), text)
        XCTAssertTrue(navigation.isNavigationBarHidden)
    }

    func testAdventureLogTabsSitAboveTheListAndItsTopEdgeEffectIsHidden() async throws {
        try ReleaseCheck.leavesOut("looks at where the Log's tabs stand")
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.historyAPI.succeed(.init(workouts: (0..<12).flatMap {
            workoutHistoryFixture(id: "log-pinned-\($0)").workouts
        }))
        await fixture.coordinator.history.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: fixture.coordinator.history,
            pets: PhonePetStore(settings: fixture.reads.settings, skills: nil),
            itemLog: PhoneItemLogStore(settings: fixture.reads.settings))
            .environment(\.isPhoneShellOverlay, true))
        defer { host.close() }
        try await settle()

        func views(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(views) }
        let lines = try PageReading(host.window).lines
        let tabs = lines.filter { $0.text.contains("workouts") || $0.text.contains("collections") }
        XCTAssertFalse(tabs.isEmpty, "Three tabs (with Collections) must be readable: \(lines.map(\.text))")
        // Vision's boxes are normalised with the origin at the bottom left.
        let tabsBottom = tabs.map { (1 - $0.box.minY) * host.window.bounds.height }.max() ?? 0
        let scroll = try XCTUnwrap(views(host.window).compactMap { $0 as? UIScrollView }
            .filter { !$0.isHidden && $0.isScrollEnabled && $0.bounds.width > 0 && $0.bounds.height > 0 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height })
        let listTop = scroll.convert(scroll.bounds, to: nil).minY
        XCTAssertGreaterThanOrEqual(listTop, tabsBottom - 1,
            "The tabs are pinned above the List, so its top edge has nothing of theirs under it.")
        if #available(iOS 26, *) {
            XCTAssertTrue(scroll.topEdgeEffect.isHidden,
                          "The List's top scroll-edge blur must be off on the Log root.")
        }
    }

    func testCachedHistoryAndEmptyHistoryRenderTheirReadState() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.coordinator.history.refresh()
        await fixture.historyAPI.fail(.transport)
        let restored = fixture.reads.history(api: fixture.historyAPI)
        await restored.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restored))
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-offline-history")
        XCTAssertTrue(text.contains("bench day"), text)
        XCTAssertTrue(text.contains("83") && !text.contains("last updated"), text)
        XCTAssertTrue(text.contains("reach the server"), text)
        host.close()

        await fixture.historyAPI.succeed(.init(workouts: []))
        await restored.refresh()
        let empty = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.reads.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: restored))
        defer { empty.close() }
        try await settle()
        let emptyText = try empty.renderedText(test: self, name: "workout-empty-history")
        XCTAssertTrue(emptyText.contains("no workouts yet"), emptyText)
        XCTAssertFalse(emptyText.contains("last updated"), emptyText)
        XCTAssertFalse(emptyText.contains("reach the server"), emptyText)
    }

    func testStoredSupportedUnsupportedAndTimedSetFactsRenderUnchanged() async throws {
        try ReleaseCheck.leavesOut("reads the words on the page of one set")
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
                "duration-only sets do not award lif ?ting xp")
        ]
        for (title, set, expected) in fixtures {
            let host = try WorkoutViewHost(NavigationStack {
                PhoneSetDetailScreen(set: set, exerciseTitle: title)
            })
            try await settle()
            let text = try host.renderedText(test: self, name: "workout-source-" + title)
            XCTAssertNotNil(text.range(of: expected, options: .regularExpression), text)
            if !set.isScored { XCTAssertTrue(text.contains("set not scored"), text) }
            host.close()
        }
    }

    func testLiveRootUsesCoordinatorWithNotificationsDenied() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let notifications = notifications(fixture.inbox)
        await notifications.refreshAuthorizationAndRegistration()
        let host = try WorkoutViewHost(root(fixture, notifications: notifications)
            .environment(\.scenePhase, .active))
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
        XCTAssertTrue(text.contains("congratulations"), text)
        XCTAssertNotNil(text.range(of: "your chest le[vy]el is now 4", options: .regularExpression), text)
        XCTAssertEqual(fixture.inbox.canonicalRevision, 1)
        XCTAssertEqual(fixture.inbox.banner?.id, outcome.id)
        let marked = await fixture.outcomesAPI.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
        host.close()
        try await settle()
        XCTAssertFalse(fixture.coordinator.isActive)
    }

    func testFullScreenOutcomeKeepsForegroundReadsActive() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let host = try WorkoutViewHost(root(fixture, initialDestination: .adventureLog)
            .environment(\.scenePhase, .active))
        defer { fixture.inbox.presentedDetail = nil; host.close() }
        try await settle()
        try await fixture.clock.waitForSleeps(1)
        let outcome = try phoneOutcomeFixture()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        // Both come when they come: on a busy Mac a fixed pause ended before the levels had.
        try await wait { fixture.coordinator.skills.totalLevel == 17 && fixture.inbox.presentedDetail?.item?.workoutOutcome != nil }
        try await settle()
        XCTAssertTrue(fixture.coordinator.isActive)
        XCTAssertEqual(fixture.coordinator.skills.totalLevel, 17)
        XCTAssertEqual(fixture.inbox.presentedDetail?.id, outcome.id)
        XCTAssertEqual(fixture.inbox.presentedDetail?.item?.workoutOutcome?.totalXP, outcome.totalXP)
        let marked = await fixture.outcomesAPI.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
        let before = await fixture.skillsAPI.calls
        await fixture.clock.advance()
        try await fixture.skillsAPI.waitForCalls(before + 1)
        try await waitForWorkoutRefresh(fixture.coordinator)
        XCTAssertTrue(fixture.coordinator.isActive)
        XCTAssertEqual(fixture.inbox.presentedDetail?.id, outcome.id)
        XCTAssertEqual(fixture.inbox.presentedDetail?.item?.workoutOutcome?.totalXP, outcome.totalXP)
        let markedAfterRefresh = await fixture.outcomesAPI.markedEventIDs()
        XCTAssertEqual(markedAfterRefresh, [outcome.id])
        fixture.inbox.presentedDetail = nil
        try await settle()
    }

    /// The player opened the box from the Log, and comes back to the result from the bell.
    func testAResultKnowsThatItsBoxWasOpenedElsewhere() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let box = WorkoutOutcomeReward.sealed(dropID: "workout-1")
        let found = try phoneOutcomeFixture(presentation: .init(
            contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady, title: "Loot found",
            body: "497 XP earned from Bench Day. A loot box is waiting. Forged 4 Kinetics.", iconToken: .adventureLog, actionIdentifier: .openLoot,
            actionTitle: "Open loot", route: .workoutOutcome), reward: box)
        func result(_ outcome: WorkoutOutcomePayload, _ state: SessionDropBundleState, says words: [String]) async throws -> String {
            let drop = SessionDropBundlePayload(workoutID: "workout-1", occurredAt: outcome.occurredAt, state: state,
                                                items: [.init(itemID: "lamp_lesser", quantity: 1)])
            let fixture = try WorkoutRefreshFixture(outcome: outcome, drops: .init(bundles: [drop], fragmentSets: []))
            defer { fixture.close() }
            let host = try WorkoutViewHost(root(fixture, initialDestination: .adventureLog).environment(\.scenePhase, .active))
            defer { fixture.inbox.presentedDetail = nil; host.close() }
            try await fixture.clock.waitForSleeps(1)
            await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
            // Vision reads this font's V as Y.
            func read(_ text: String) -> String { text.replacingOccurrences(of: "v", with: "y") }
            let text = read(try await host.renderedText(test: self, name: "result-\(outcome.presentation.category)-box-\(state)") { text in
                words.allSatisfy { read(text).contains($0) }
            })
            for word in words { XCTAssertTrue(text.contains(word), "No \(word) in \(text)") }
            return text
        }
        _ = try await result(found, .unopened, says: ["a loot box is waiting", "forged 4 kinetics", "continue"])
        let open = try await result(found, .opened, says: ["its loot box is open", "forged 4 kinetics", "yiew inyentory"])
        XCTAssertFalse(open.contains("is waiting") || open.contains("continue"), open)
        let raised = try await result(try phoneOutcomeFixture(reward: box), .opened, says: ["yiew leyels"])
        XCTAssertFalse(raised.contains("continue"), raised)
    }

    func testSavedReadIdentityClearsRenderedStatsBeforeReplacementReturns() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        // With Apple Health on the device, its question for the new account would cover the page read here.
        let cardio = CardioAwardStore(settings: fixture.reads.settings,
            persistence: CardioAwardPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("cardio")),
            healthKit: NoEventHealth())
        let host = try WorkoutViewHost(root(fixture, cardioStore: cardio).environment(\.scenePhase, .active))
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
            readKey: "different-read-account", appWriteKey: "test-app-key", notificationWriteKey: "test-notification-key",
            accountTag: nil, appleUserID: nil))
        // The mounted NavigationStack resets in a SwiftUI transaction before
        // its replacement content's read tasks are scheduled.
        try await settle()
        XCTAssertTrue(fixture.coordinator.isActive, "A connection change must keep the visible app root active.")
        try await fixture.skillsAPI.waitForCalls(2)
        try await fixture.historyAPI.waitForCalls(2)
        try await settle()
        XCTAssertTrue(fixture.coordinator.history.workouts.isEmpty)
        let text = try host.renderedText(test: self, name: "workout-new-account-awaiting-first-read")
        XCTAssertFalse(text.contains("waiting for your workout progress"), text)
        XCTAssertFalse(text.contains("last updated"), text)
        try host.scrollMainContentToBottom()
        assertRenderedTotal(15, in: try host.renderedText(test: self, name: "workout-new-account-total"))
        await fixture.skillsAPI.release(2)
        await fixture.historyAPI.release(2)
        try await waitForWorkoutRefresh(fixture.coordinator)
    }

    private func root(
        _ fixture: WorkoutRefreshFixture,
        notifications: PhoneNotificationCoordinator? = nil,
        runsLiveRefreshes: Bool = true,
        initialDestination: ShellDestination = .skills,
        cardioStore: CardioAwardStore? = nil
    ) -> PhoneRootScreen {
        PhoneRootScreen(
            viewModel: fixture.coordinator.skills,
            settings: fixture.reads.settings,
            energyStore: RecoveryEnergyStore(settings: fixture.reads.settings,
                persistence: RecoveryEnergyPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }),
            notifications: notifications ?? self.notifications(fixture.inbox),
            lampSpends: PhoneLampSpendBook(settings: fixture.reads.settings),
            runsLiveRefreshes: runsLiveRefreshes,
            workoutCoordinator: fixture.coordinator,
            initialDestination: initialDestination,
            cardioStore: cardioStore
        )
    }

    private func resultSummary(_ outcome: WorkoutOutcomePayload, workoutID: String? = nil) throws -> WorkoutSummaryPayload {
        .init(id: try XCTUnwrap(workoutID ?? outcome.workoutID), title: outcome.workoutTitle,
            startedAt: nil, endedAt: outcome.occurredAt, exerciseCount: 0,
            attributions: [], detailsAvailable: false)
    }

    private func notifications(_ inbox: PhoneOutcomeInbox) -> PhoneNotificationCoordinator {
        PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios,
                storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "W3-test", inbox: inbox)
    }

    /// Until it is so, or long after it should have been: then the caller's own checks say what is wrong.
    private func wait(until isSo: () -> Bool) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while !isSo(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func settle() async throws {
        // Capture the page's footer once it has slid into place and settled,
        // not on its way there.
        try await Task.sleep(for: .seconds(0.85))
    }

    private func assertRenderedTotal(_ expected: Int, in text: String) {
        // Vision reads this font's V as Y. Keep the numeric assertion exact;
        // the real UI acceptance also checks the exact accessibility label.
        XCTAssertNotNil(text.range(of: "\\btotal\\s*le[vy]el:\\s*\(expected)\\b", options: .regularExpression), text)
    }

    func testHeroTotalDoesNotJumpWhenTheDetailArrivesOnABoostedWorkout() {
        let credit = WorkoutXPAttributionPayload(skill: .conditioning, xp: 701)
        let receipt = ActivityReceiptPayload(
            activityID: "a", activity: .rowing, title: "Rowing", method: .performanceDistance, explanation: "",
            evidenceLabel: "", speedFactor: nil, credited: [credit], sources: [], sourcesLine: "", revisions: [],
            question: nil, settled: true, finds: [])
        let earned: [WorkoutXPAttributionPayload] = [.init(skill: .back, xp: 156), .init(skill: .chest, xp: 83), .init(skill: .quads, xp: 96)]
        let bonus: [WorkoutXPAttributionPayload] = [.init(skill: .back, xp: 29)]
        let end = Date(timeIntervalSince1970: 0)
        // The server's list row already folds the activity credit in.
        let summary = WorkoutSummaryPayload(id: "w", title: "Full body", startedAt: nil, endedAt: end, exerciseCount: 4,
            attributions: earned + [credit], detailsAvailable: true, bonusAttributions: bonus)
        let detail = WorkoutDetailPayload(id: "w", title: "Full body", startedAt: nil, endedAt: end, attributions: earned,
            exercises: [], detailsAvailable: true, detailMessage: nil, activities: [receipt], bonusAttributions: bonus)
        XCTAssertEqual(PhoneWorkoutHeroTotal.xp(summary: summary, detail: nil), 1_065)
        XCTAssertEqual(PhoneWorkoutHeroTotal.xp(summary: summary, detail: detail), 1_065)
    }
}

@MainActor
private struct WorkoutDetailResultHost: View {
    let summary: WorkoutSummaryPayload
    let settings: ConnectionSettings
    @ObservedObject var inbox: PhoneOutcomeInbox

    var body: some View {
        NavigationStack {
            PhoneWorkoutDetailScreen(summary: summary, settings: settings,
                xpFinalizationRevision: 0, outcomeInbox: inbox)
        }
        .fullScreenCover(item: $inbox.presentedDetail) { detail in
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true)
        }
    }
}

@MainActor
private final class PhoneRootReconstruction: ObservableObject {
    @Published var generation = 0
    var evaluatedGenerations: Set<Int> = []
}

@MainActor
private struct ReconstructingPhoneRoot: View {
    @ObservedObject var reconstruction: PhoneRootReconstruction
    let viewModel: SkillGridViewModel
    let settings: ConnectionSettings
    let energyStore: RecoveryEnergyStore
    let notifications: PhoneNotificationCoordinator

    var body: some View { root(for: reconstruction.generation) }

    private func root(for generation: Int) -> PhoneRootScreen {
        reconstruction.evaluatedGenerations.insert(generation)
        return PhoneRootScreen(viewModel: viewModel, settings: settings,
            energyStore: energyStore, notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false, initialDestination: .home)
    }
}

@MainActor
private final class HistoryRevision: ObservableObject {
    @Published var value = 0
}

@MainActor
private struct HistoryHost: View {
    let settings: ConnectionSettings
    let model: PhoneAdventureLogViewModel
    @ObservedObject var revision: HistoryRevision
    var body: some View {
        PhoneAdventureLogScreen(settings: settings, xpFinalizationRevision: revision.value,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model, managesLifecycle: true)
    }
}

@MainActor
final class WorkoutViewHost {
    let window: UIWindow
    private let previousKeyWindow: UIWindow?

    init<Content: View>(_ content: Content) throws {
        // The whole app hosted here is on keys that were never saved, so it would open on the welcome.
        PhoneFirstRunHost.markCompleted(.standard)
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

    func scrollMainContentToBottom() throws {
        window.layoutIfNeeded()
        @MainActor
        func descendants(of view: UIView) -> [UIView] {
            guard !view.isHidden else { return [] }
            return [view] + view.subviews.flatMap { descendants(of: $0) }
        }
        let scrollViews = descendants(of: window).compactMap { $0 as? UIScrollView }
            .filter { $0.isScrollEnabled && $0.bounds.width > 0 && $0.bounds.height > 0 }
        let scrollView = try XCTUnwrap(scrollViews.max {
            $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height
        }, "Expected the actual Home scroll view in the hosted root.")
        scrollView.setContentOffset(CGPoint(
            x: -scrollView.adjustedContentInset.left,
            y: max(-scrollView.adjustedContentInset.top,
                scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        ), animated: false)
        scrollView.layoutIfNeeded()
    }

    func renderedText(test: XCTestCase, name: String) throws -> String {
        let page = try PageReading(window)
        attach(page.image, to: test, name: name)
        return page.text
    }

    /// Reads the window until `condition` accepts its text and returns that text.
    /// When `timeout` passes first it returns the last text read, so the caller's
    /// assertion fails with what was actually on screen rather than with a timeout.
    /// A fixed sleep before `renderedText(test:name:)` races the first frame on a
    /// cold simulator and any opening animation; this waits for the frame itself.
    ///
    /// Vision can lose a thin "1", or the "!" after a word, from a picture of one
    /// size and read it in another, so each try reads the next size along. Every
    /// size gets a try, and the last one starts after the wait is over: on a busy
    /// Mac a single read can outlast the wait.
    func renderedText(test: XCTestCase, name: String, timeout: Duration = .seconds(10),
                      until condition: (String) -> Bool) async throws -> String {
        try await renderedPage(test: test, name: name, timeout: timeout, until: condition).text
    }

    /// The same wait, for a test that also asks where a line is or what is drawn
    /// beside it. It gets the picture and the places of the reading that was
    /// accepted, so the page need not be read again.
    func renderedPage(test: XCTestCase, name: String, timeout: Duration = .seconds(10),
                      until condition: (String) -> Bool) async throws -> PageReading {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var tries = 0
        while true {
            let isLast = tries >= PageReading.scales.count - 1 && clock.now >= deadline
            let page = try PageReading(window, scale: PageReading.scales[tries % PageReading.scales.count])
            if condition(page.text) || isLast {
                attach(page.image, to: test, name: name)
                return page
            }
            tries += 1
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// A Settings page where the app shows it: pushed onto a stack, in a panel that
    /// stays put when the keyboard comes. Outside a stack a page gets no room for one.
    static func settingsPanel(_ page: some View) throws -> WorkoutViewHost {
        try WorkoutViewHost(VStack(spacing: 0) {
            Color.black.frame(height: 200)
            NavigationStack { page }
            Color.black.frame(height: 140)
        }.ignoresSafeArea(.keyboard).environment(\.locale, Locale(identifier: "en_GB")).preferredColorScheme(.dark))
    }

    var textFields: [UITextField] {
        func all(in view: UIView) -> [UITextField] { (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(all) }
        return all(in: window)
    }

    /// Starts typing in a field and returns where it ends up, and the simulator's own
    /// keyboard: only that one makes the system give the page room to scroll.
    func typing(in placeholder: String, clearance: CGFloat) async throws -> (field: CGRect, keyboard: CGRect) {
        try await typing(inField: { $0.placeholder == placeholder }, called: placeholder, clearance: clearance)
    }

    func typing(inField isWanted: @escaping (UITextField) -> Bool, called name: String, clearance: CGFloat) async throws -> (field: CGRect, keyboard: CGRect) {
        func find(in view: UIView) -> UITextField? {
            if let field = view as? UITextField, isWanted(field) { return field }
            return view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        let input = try XCTUnwrap(find(in: window), "No field says \(name)")
        var keyboard = CGRect.null
        let watcher = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidShowNotification, object: nil, queue: nil) { note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated { keyboard = frame ?? .null }
        }
        defer { NotificationCenter.default.removeObserver(watcher) }
        XCTAssertTrue(input.becomeFirstResponder())
        for _ in 0..<100 where keyboard.isNull { try await Task.sleep(for: .milliseconds(100)) }
        guard !keyboard.isNull else {
            throw XCTSkip("No keyboard came up. The simulator may have a hardware keyboard connected.")
        }
        var field = input.convert(input.bounds, to: nil)
        for _ in 0..<80 where field.maxY >= keyboard.minY - clearance {
            try await Task.sleep(for: .milliseconds(100))
            field = input.convert(input.bounds, to: nil)
        }
        return (field, keyboard)
    }

    /// What the window shows now, without reading it.
    func picture() -> UIImage { windowPicture(window) }

    func attach(_ image: UIImage, to test: XCTestCase, name: String) {
        test.add(pictureAttachment(image, name: name))
    }
}

/// A picture to keep with the test's result. The window is drawn in 16 bits a
/// colour, and XCTest needs 0.2 to 0.4 seconds to pack such a picture. In the 8
/// bits that a screen shows it takes less than 0.1.
@MainActor
func pictureAttachment(_ image: UIImage, name: String) -> XCTAttachment {
    let format = UIGraphicsImageRendererFormat()
    format.scale = image.scale
    format.preferredRange = .standard
    let png = UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in image.draw(at: .zero) }
    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
    attachment.name = name
    attachment.lifetime = .keepAlways
    return attachment
}

/// A page that was read once: its picture at the screen's size, for the test's
/// result, and its lines, lowercased, each with Vision's normalized box, whose
/// origin is at the bottom left.
///
/// Every size of picture makes Vision misread one to three words in a hundred,
/// and each size misreads others. Until 25 December 2026 a page was read at 1x
/// and at 3x, and small print was taken from the second. On 87 pages of these
/// tests that missed 45 of 1,664 words; one reading at 1.5x missed 33, in half
/// the time. Where a word is lost or two run together ("80kg"), wait for it with
/// `renderedText(test:name:until:)`: that reads the page again at another size.
@MainActor
struct PageReading {
    /// The sizes to read a page at, the best one first. It comes twice, so that a
    /// page that changed just after the first reading is judged at that size too.
    static let scales: [CGFloat] = [1.5, 1.5, 1, 2, 1.25, 3]

    let image: UIImage
    let lines: [(text: String, box: CGRect)]
    var text: String { lines.map(\.text).joined(separator: " ") }

    /// Both pictures are taken before either is used, so a running animation is
    /// caught at one moment rather than two.
    init(_ window: UIWindow, scale: CGFloat = scales[0]) throws {
        image = windowPicture(window)
        lines = try Self.lines(in: windowSnapshot(window, scale: scale))
    }

    /// Vision reads the same picture the same way every time, so a page that has
    /// not changed is not read again.
    private static var read: [CryptoKit.SHA256.Digest: [(text: String, box: CGRect)]] = [:]

    static func lines(in image: UIImage) throws -> [(text: String, box: CGRect)] {
        let picture = try XCTUnwrap(image.cgImage)
        var pixels = CryptoKit.SHA256()
        pixels.update(data: Data("\(picture.width) by \(picture.height)".utf8))
        pixels.update(data: try XCTUnwrap(picture.dataProvider?.data as Data?))
        let key = pixels.finalize()
        if let lines = read[key] { return lines }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-GB"]
        try VNImageRequestHandler(cgImage: picture).perform([request])
        let lines = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map { (latinLookalikes($0.string.lowercased()), observation.boundingBox) }
        }
        read[key] = lines
        return lines
    }
}

/// What a window shows now, at the screen's own size.
@MainActor
func windowPicture(_ window: UIWindow) -> UIImage {
    windowSnapshot(window, scale: window.traitCollection.displayScale)
}

@MainActor
private func windowSnapshot(_ window: UIWindow, scale: CGFloat) -> UIImage {
    window.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
}

/// Vision sometimes returns Cyrillic lookalikes for the pixel font's Latin
/// letters ("+83 хр" for "+83 xp"). The app draws only English, so each is a
/// misread of the Latin letter it resembles.
private func latinLookalikes(_ text: String) -> String {
    let latin: [Character: Character] = ["а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y",
                                         "х": "x", "к": "k", "м": "m", "т": "t", "н": "h", "і": "i"]
    return String(text.map { latin[$0] ?? $0 })
}

/// "That is not on the page" is worth only as much as the reading: words that are
/// drawn and not read pass for absent ones. So one reading must find the app's
/// small print, from 8 points up, in type and colours like the app's.
@MainActor
final class PageReadingTests: XCTestCase {
    func testOneReadingFindsTheSmallestPrint() throws {
        let prints: [(words: String, font: Font, tracking: CGFloat, colour: Color)] = [
            ("SHOULDERS XP", .system(size: 8, weight: .heavy), 0.45, IronroadStyle.header),
            ("LAST SETS", .system(size: 8, weight: .heavy), 0.4, IronroadStyle.header),
            ("POWER LEVEL", .system(size: 9, weight: .bold), 1, IronroadStyle.muted),
            ("REVISION HISTORY", .system(size: 9, weight: .heavy), 0.5, IronroadStyle.header),
            ("RECENT CHANGES", .system(size: 9, weight: .bold), 1.1, IronroadStyle.header),
            ("Estimated from working sets", .system(size: 9, weight: .medium), 0, IronroadStyle.muted),
            ("RECORDED SKILL CHANGES", .system(size: 10, weight: .bold), 1.2, IronroadStyle.header),
            ("WARMING UP", .system(size: 10, weight: .heavy), 1.1, IronroadStyle.figure),
            ("Manage this optional connection in Settings.", .system(size: 10), 0, IronroadStyle.subdued),
            ("NONE ACTIVE", IronroadStyle.gameFont(size: 10), 0.8, IronroadStyle.muted),
            ("Until Sunday evening", IronroadStyle.font(.label, size: 10), 0, IronroadStyle.muted),
            ("Triceps", IronroadStyle.gameFont(size: 13), 0, IronroadStyle.cream),
        ]
        let host = try WorkoutViewHost(VStack(alignment: .leading, spacing: 16) {
            ForEach(prints, id: \.words) { print in
                Text(print.words).font(print.font).tracking(print.tracking).foregroundStyle(print.colour)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(IronroadStyle.well))
        defer { host.close() }
        let text = try host.renderedText(test: self, name: "smallest-print")
        for print in prints { XCTAssertTrue(text.contains(print.words.lowercased()), "\(print.words): \(text)") }
    }
}
