import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

/// Task 3: the phone's activity receipt view, and the workout detail screen
/// that embeds it (owner decision 6, `PhoneWorkoutDetailScreen`'s
/// `activities` rendering). Hosted the way `PhoneWorkoutPresentationTests`
/// hosts screens — via `WorkoutViewHost` and Vision OCR of the real render.
@MainActor
final class PhoneActivityReceiptPresentationTests: XCTestCase {
    func testRendersMethodEvidenceCreditedAndSources() async throws {
        let receipt = Self.rowingReceipt(question: nil, settled: true)
        let host = try WorkoutViewHost(receiptHost(receipt))
        defer { host.close() }
        let text = try host.renderedText(test: self, name: "activity-receipt-basics")
        XCTAssertTrue(text.contains("scored from distance and time against this activity's reference pace"), text)
        XCTAssertTrue(text.contains("measured"), text)
        XCTAssertTrue(text.contains("conditioning"), text)
        XCTAssertTrue(text.contains("701"), text)
        XCTAssertTrue(text.contains("recorded in hevy"), text)
    }

    func testQuestionCardOnlyWhenPending() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let settled = Self.rowingReceipt(question: nil, settled: true)
        let host = try WorkoutViewHost(receiptHost(settled))
        defer { host.close() }
        let text = try host.renderedText(test: self, name: "activity-receipt-no-question")
        XCTAssertFalse(text.contains("same activity?"), text)

        let pending = Self.rowingReceipt(question: Self.question(recordID: "health-a"), settled: false)
        let pendingHost = try WorkoutViewHost(receiptHost(pending))
        defer { pendingHost.close() }
        let pendingText = try pendingHost.renderedText(test: self, name: "activity-receipt-pending-question")
        XCTAssertTrue(pendingText.contains("same activity?"), pendingText)
        XCTAssertTrue(pendingText.contains("same") && pendingText.contains("separate"), pendingText)
    }

    func testTappingSameCallsTheClientOnceAndRefreshes() async throws {
        let settings = Self.settings()
        let pending = Self.rowingReceipt(question: Self.question(recordID: "health-a"), settled: false)
        let resolved = Self.rowingReceipt(question: nil, settled: false)
        let detailReads = ActivityFakeCounter()
        let answerCalls = ActivityFakeCounter()
        let viewModel = PhoneWorkoutDetailViewModel(
            workoutID: "w", settings: settings,
            request: { _, _, _ in
                let call = await detailReads.increment()
                return Self.detail(activities: [call == 1 ? pending : resolved])
            },
            answerRequest: { _, _, _, recordID, answer in
                await answerCalls.increment()
                return ActivityAnswerReceiptPayload(recordID: recordID, answer: answer, activityIDs: ["a"], duplicate: false)
            }
        )
        await viewModel.refresh()
        XCTAssertEqual(viewModel.detail?.activities?.first?.question?.recordID, "health-a")

        await viewModel.answerActivityQuestion(recordID: "health-a", answer: .same)

        let finalAnswerCalls = await answerCalls.value
        let finalDetailReads = await detailReads.value
        XCTAssertEqual(finalAnswerCalls, 1, "Answering must call the client exactly once.")
        XCTAssertEqual(finalDetailReads, 2, "Answering must refresh the detail once the answer is recorded.")
        XCTAssertNil(viewModel.detail?.activities?.first?.question, "The refreshed detail must show the question resolved.")
    }

    func testAQuestionAnsweredOnAnotherDeviceShowsHowItStands() async throws {
        let pending = Self.rowingReceipt(question: Self.question(recordID: "health-a"), settled: false)
        let resolved = Self.rowingReceipt(question: nil, settled: false)
        let detailReads = ActivityFakeCounter()
        let told = ActivityFakeCounter()
        let viewModel = PhoneWorkoutDetailViewModel(
            workoutID: "w", settings: Self.settings(),
            request: { _, _, _ in
                let call = await detailReads.increment()
                return Self.detail(activities: [call == 1 ? pending : resolved])
            },
            answerRequest: { _, _, _, _, _ in throw SkillsAPIError.conflict },
            onAnswered: { await told.increment() }
        )
        await viewModel.refresh()

        await viewModel.answerActivityQuestion(recordID: "health-a", answer: .separate)

        let reads = await detailReads.value
        let calls = await told.value
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(calls, 1, "The Log behind it must be read again too.")
        XCTAssertNil(viewModel.detail?.activities?.first?.question)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testAddingTheSameRecordingTwiceShowsOneEntry() async throws {
        let settings = Self.settings()
        let workouts = WorkoutListPayload(workouts: [
            .init(id: "activity-health-dup", title: "Rowing", startedAt: nil,
                  endedAt: Date(timeIntervalSince1970: 1_789_700_000), exerciseCount: 0,
                  attributions: [.init(skill: .conditioning, xp: 140)], detailsAvailable: false)
        ])
        let viewModel = PhoneAdventureLogViewModel(settings: settings, request: { _, _ in workouts })
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(
            settings: settings, unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: viewModel))
        defer { host.close() }
        await viewModel.refresh()
        // A second submission of the same recording is idempotent server
        // side (a stable activity id), so a second refresh reads the same
        // single-row list — never a duplicate.
        await viewModel.refresh()
        let text = try host.renderedText(test: self, name: "activity-adventure-log-single-entry")
        XCTAssertEqual(text.components(separatedBy: "rowing").count - 1, 1,
            "\"Rowing\" must appear as exactly one Adventure Log row: \(text)")
    }

    func testHevyRowReceiptSitsUnderItsExercise() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let settings = Self.settings()
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_700_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Bench Press", templateID: nil, sets: [
                    .init(index: 0, type: "normal", weightKilograms: 60, repetitions: 8,
                          distanceMetres: nil, durationSeconds: nil, rpe: nil,
                          attributions: [.init(skill: .chest, xp: 83)], isScored: true, message: nil)
                ]),
                .init(index: 1, title: "Rowing", templateID: nil, sets: [
                    .init(index: 0, type: "cardio", weightKilograms: nil, repetitions: nil,
                          distanceMetres: 1_000, durationSeconds: 300, rpe: nil,
                          attributions: [], isScored: false, message: nil)
                ])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(question: nil, settled: true, activityID: "activity-hevy-w-1", hevyExerciseIndex: 1)]
        )
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(
                summary: .init(id: "w", title: "Full body", startedAt: nil, endedAt: detail.endedAt,
                    exerciseCount: 2, attributions: [], detailsAvailable: true),
                settings: settings, xpFinalizationRevision: 0,
                detailRequest: { _, _, _ in detail }
            )
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "activity-receipt-under-exercise", until: {
            $0.contains("bench press") && $0.contains("rowing")
        })
        XCTAssertTrue(text.contains("bench press"), text)
        XCTAssertTrue(text.contains("rowing"), text)
        // Exactly one receipt renders (under the Rowing exercise, index 1),
        // never a second copy attached to Bench Press (index 0).
        XCTAssertEqual(text.components(separatedBy: "reference pace").count - 1, 1, text)
        // Review fix (finding 1, PR #187, 28 Sep 2026): the Rowing row's own
        // badge must show what its receipt credited (701 XP), never "No XP
        // awarded" beside a receipt that says otherwise.
        XCTAssertFalse(text.contains("no xp"), text)
        XCTAssertTrue(text.contains("701"), text)
    }

    /// Review fix (finding 1, PR #228 re-review, 28 Sep 2026): a Health-
    /// *founded* activity id (`"activity-health-a"`, no `"hevy-<workoutID>-"`
    /// shape at all) that a Hevy record has since linked to must still sit
    /// under that Hevy exercise, exactly like a Hevy-founded one — the whole
    /// point of `hevyExerciseIndex` living on the receipt instead of being
    /// parsed from `activityID`.
    func testHealthFoundedActivityLinkedToAHevyExerciseStillSitsUnderIt() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let settings = Self.settings()
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_700_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Bench Press", templateID: nil, sets: [
                    .init(index: 0, type: "normal", weightKilograms: 60, repetitions: 8,
                          distanceMetres: nil, durationSeconds: nil, rpe: nil,
                          attributions: [.init(skill: .chest, xp: 83)], isScored: true, message: nil)
                ]),
                .init(index: 1, title: "Rowing", templateID: nil, sets: [
                    .init(index: 0, type: "cardio", weightKilograms: nil, repetitions: nil,
                          distanceMetres: 1_000, durationSeconds: 300, rpe: nil,
                          attributions: [], isScored: false, message: nil)
                ])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(
                question: nil, settled: true, activityID: "activity-health-a",
                source: .health, hevyExerciseIndex: 1
            )]
        )
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(
                summary: .init(id: "w", title: "Full body", startedAt: nil, endedAt: detail.endedAt,
                    exerciseCount: 2, attributions: [], detailsAvailable: true),
                settings: settings, xpFinalizationRevision: 0,
                detailRequest: { _, _, _ in detail }
            )
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "activity-receipt-health-founded-under-exercise", until: {
            $0.contains("bench press") && $0.contains("rowing")
        })
        XCTAssertTrue(text.contains("bench press"), text)
        XCTAssertTrue(text.contains("rowing"), text)
        // Before the fix, `byExerciseIndex` found no match for a
        // "activity-health-…" id and dropped the receipt entirely — this
        // would be 0.
        XCTAssertEqual(text.components(separatedBy: "reference pace").count - 1, 1, text)
        XCTAssertFalse(text.contains("no xp"), text)
        XCTAssertTrue(text.contains("701"), text)
    }

    /// Same shape, but the Hevy record is still `pending` ("Same activity?"
    /// unanswered) — the question must be answerable from under the Hevy
    /// exercise it actually belongs to, not stranded because the server's
    /// own standalone Health entry is intentionally hidden once a Hevy
    /// record touches it (finding 6, PR #228 first review).
    func testHealthFoundedActivityPendingOnAHevyExerciseShowsItsQuestion() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let settings = Self.settings()
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_700_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Rowing", templateID: nil, sets: [
                    .init(index: 0, type: "cardio", weightKilograms: nil, repetitions: nil,
                          distanceMetres: 1_000, durationSeconds: 300, rpe: nil,
                          attributions: [], isScored: false, message: nil)
                ])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(
                question: Self.question(recordID: "hevy-w-0"), settled: false,
                activityID: "activity-health-a", source: .health, hevyExerciseIndex: 0
            )]
        )
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(
                summary: .init(id: "w", title: "Full body", startedAt: nil, endedAt: detail.endedAt,
                    exerciseCount: 1, attributions: [], detailsAvailable: true),
                settings: settings, xpFinalizationRevision: 0,
                detailRequest: { _, _, _ in detail }
            )
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "activity-receipt-health-founded-pending", until: {
            $0.contains("same activity?")
        })
        XCTAssertTrue(text.contains("rowing"), text)
        XCTAssertTrue(text.contains("same activity?"), text)
        XCTAssertTrue(text.contains("same") && text.contains("separate"), text)
    }

    /// The `--ironroad-demo-activity-receipts` fixture that
    /// `IronroadJourneyTests` drives must place by
    /// `hevyExerciseIndex` the way the server does; without it both of its
    /// Hevy-held receipts silently vanished from their exercise rows.
    func testDemoFixtureReceiptsSitUnderTheirExercises() async throws {
        let fixture = PhoneActivityReceiptDemoFixture()
        let fullBody = try await fixture.detail(for: PhoneActivityReceiptDemoFixture.fullBodyWorkoutID)
        XCTAssertEqual(
            ActivityReceiptLookup.byExerciseIndex(in: fullBody)[PhoneActivityReceiptDemoFixture.rowingExerciseIndex]?.activityID,
            PhoneActivityReceiptDemoFixture.rowingActivityID
        )
        let legDay = try await fixture.detail(for: PhoneActivityReceiptDemoFixture.legDayWorkoutID)
        XCTAssertEqual(
            ActivityReceiptLookup.byExerciseIndex(in: legDay)[0]?.activityID,
            PhoneActivityReceiptDemoFixture.legDayActivityID
        )
    }

    /// The ride an October report asked about: its receipt showed no time,
    /// distance or speed, and an Endurance row 277 XP short of its tile.
    func testARideShowsWhatItMeasuredAndTheSameXPAsItsTiles() throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let host = try WorkoutViewHost(receiptHost(Self.ride, bonus: Self.rideMuscleMemory))
        defer { host.close() }
        let text = Self.compact(try host.renderedText(test: self, name: "activity-receipt-measured"))
        for figure in ["15:00", "1532km", "613km/h", "16544", "includes277musclememory"] {
            XCTAssertTrue(text.contains(figure), "\(figure) is missing: \(text)")
        }
        XCTAssertFalse(text.contains("16267"), "Endurance must read as its tile does: \(text)")
    }

    func testHowTheXPWasWorkedOutOpensOnRequest() throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let folded = try WorkoutViewHost(receiptHost(Self.ride, bonus: Self.rideMuscleMemory))
        defer { folded.close() }
        let closed = Self.compact(try folded.renderedText(test: self, name: "activity-receipt-working-closed"))
        XCTAssertTrue(closed.contains("howthisxpwasworkedout"), closed)
        XCTAssertFalse(closed.contains("210xpaminute"), closed)

        let host = try WorkoutViewHost(ScrollView {
            PhoneActivityReceiptView(receipt: Self.ride, bonus: Self.rideMuscleMemory, workingOpen: true, answer: { _ in })
                .padding()
        })
        defer { host.close() }
        try host.scrollMainContentToBottom()
        let open = Self.compact(try host.renderedText(test: self, name: "activity-receipt-working-open"))
        for line in ["210xpaminute", "7719", "11578", "16267", "10010", "11905", "38459"] {
            XCTAssertTrue(open.contains(line), "\(line) is missing: \(open)")
        }
    }

    /// A receipt from a server that does not send the sum yet has nothing to open.
    func testAReceiptWithoutTheSumOffersNoFold() throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let withSum = try WorkoutViewHost(receiptHost(Self.ride))
        defer { withSum.close() }
        XCTAssertTrue(Self.compact(try withSum.renderedText(test: self, name: "activity-receipt-with-sum"))
            .contains("howthisxpwasworkedout"))
        let host = try WorkoutViewHost(receiptHost(Self.rowingReceipt(question: nil, settled: true)))
        defer { host.close() }
        let text = Self.compact(try host.renderedText(test: self, name: "activity-receipt-without-sum"))
        XCTAssertTrue(text.contains("701"), text)
        XCTAssertFalse(text.contains("howthisxpwasworkedout"), text)
    }

    /// The activity's own entry hands its receipt the muscle memory its tiles
    /// show, and opens the sum.
    func testAnActivitysOwnEntryShowsTheSumAlreadyOpen() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let ride = Self.ride
        let detail = WorkoutDetailPayload(
            id: ride.activityID, title: ride.title, startedAt: ride.measurements?.startedAt,
            endedAt: Self.rideEndedAt, attributions: ride.credited, exercises: [], detailsAvailable: false,
            detailMessage: nil, activity: ride, bonusAttributions: Self.rideMuscleMemory)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneWorkoutDetailScreen(
                summary: .init(id: ride.activityID, title: ride.title, startedAt: detail.startedAt,
                    endedAt: detail.endedAt, exerciseCount: 0, attributions: ride.credited, detailsAvailable: false),
                settings: Self.settings(), xpFinalizationRevision: 0, detailRequest: { _, _, _ in detail }
            )
        })
        defer { host.close() }
        let top = try await host.renderedText(test: self, name: "activity-entry-top", until: {
            Self.compact($0).contains("16544") && $0.contains("activity")
        })
        XCTAssertTrue(top.contains("15 min"), top)
        try host.scrollMainContentToBottom()
        let bottom = Self.compact(try await host.renderedText(test: self, name: "activity-entry-bottom", until: {
            Self.compact($0).contains("210xpaminute")
        }))
        XCTAssertTrue(bottom.contains("210xpaminute"), bottom)
        XCTAssertTrue(bottom.contains("includes277musclememory"), bottom)
    }

    func testFindsPendingUntilSettled() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let unsettled = Self.rowingReceipt(question: nil, settled: false)
        let unsettledHost = try WorkoutViewHost(receiptHost(unsettled))
        defer { unsettledHost.close() }
        let unsettledText = try unsettledHost.renderedText(test: self, name: "activity-receipt-finds-pending")
        XCTAssertTrue(unsettledText.contains("still being decided"), unsettledText)

        let settledNoFinds = Self.rowingReceipt(question: nil, settled: true, finds: [])
        let noFindsHost = try WorkoutViewHost(receiptHost(settledNoFinds))
        defer { noFindsHost.close() }
        let noFindsText = try noFindsHost.renderedText(test: self, name: "activity-receipt-no-finds")
        XCTAssertTrue(noFindsText.contains("no finds this time"), noFindsText)

        let settledWithFind = Self.rowingReceipt(question: nil, settled: true,
            finds: [.init(itemID: "fragment_iron_frame", quantity: 1)])
        let findHost = try WorkoutViewHost(receiptHost(settledWithFind))
        defer { findHost.close() }
        let findText = try findHost.renderedText(test: self, name: "activity-receipt-has-finds")
        XCTAssertFalse(findText.contains("still being decided"), findText)
        XCTAssertFalse(findText.contains("no finds this time"), findText)
        XCTAssertTrue(findText.contains("iron frame"), findText)
    }

    /// A shut chest never names what is inside, and nor may the page about the
    /// run that won it.
    func testFindsStayUnnamedWhileTheirLootBoxIsShut() async throws {
        try ReleaseCheck.leavesOut("reads the words of an activity's receipt")
        let host = try WorkoutViewHost(receiptHost(Self.rowingReceipt(question: nil, settled: true, findsSealed: true)))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "activity-receipt-finds-sealed", until: { $0.contains("waiting to be opened") })
        XCTAssertTrue(text.contains("loot box is waiting to be opened"), text)
        XCTAssertFalse(text.contains("iron frame"), text)
        XCTAssertFalse(text.contains("no finds this time"), text)
    }

    // MARK: Fixtures

    private func receiptHost(_ receipt: ActivityReceiptPayload, bonus: [WorkoutXPAttributionPayload]? = nil) -> some View {
        PhoneActivityReceiptView(receipt: receipt, bonus: bonus, answer: { _ in })
            .padding()
    }

    /// Vision reads the house face's pixel comma as a stop, a space or nothing
    /// at all, so figures and their words are compared without any of them.
    nonisolated private static func compact(_ text: String) -> String {
        text.filter { !$0.isWhitespace && $0 != "," && $0 != "." }
    }

    private static let rideEndedAt = Date(timeIntervalSince1970: 1_792_068_900)
    private static let rideMuscleMemory = [WorkoutXPAttributionPayload(skill: .endurance, xp: 277)]

    /// 15.3 km in a quarter of an hour, recorded in Apple Health and paid at
    /// levels 21, 42 and 48, as the server sends it.
    private static let ride: ActivityReceiptPayload = {
        func paid(_ skill: Skill, _ share: Double, level: Int, muscleMemory: Double = 0) -> ActivitySkillXPBasisPayload {
            let base = 11_578.3668 * share
            let multiplier = ScoringVersion.v7.levelMultiplier(forLevel: level)
            return ActivitySkillXPBasisPayload(
                skill: skill.rawValue, share: share, baseXP: base, levelBefore: level, levelMultiplier: multiplier,
                earnedXP: base * multiplier, muscleMemoryXP: muscleMemory)
        }
        let quads = paid(.quads, 0.33, level: 42), glutes = paid(.glutes, 0.33, level: 48)
        let endurance = paid(.endurance, 1, level: 21, muscleMemory: 277)
        return ActivityReceiptPayload(
            activityID: "activity-health-ride", activity: .cycling, title: "Cycling", method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance), speedFactor: 1.5,
            credited: [WorkoutXPAttributionPayload(skill: .quads, xp: quads.earnedXP),
                       WorkoutXPAttributionPayload(skill: .glutes, xp: glutes.earnedXP),
                       WorkoutXPAttributionPayload(skill: .endurance, xp: endurance.earnedXP)],
            sources: [ActivitySourcePayload(source: .health, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHealth.message, revisions: [], question: nil, settled: true, finds: [],
            measurements: ActivityMeasurementsPayload(
                startedAt: rideEndedAt.addingTimeInterval(-900), endedAt: rideEndedAt, activeSeconds: 900,
                elapsedSeconds: 900, distanceMetres: 15_315.3, averageWatts: nil),
            basis: ActivityXPBasisPayload(
                scoringVersion: 7, minuteXP: 210, referenceSpeedMetresPerSecond: 25_000.0 / 3_600, referenceWatts: nil,
                creditedMinutes: 36.75672, measuredPaceFactor: 2.450448, paceFactor: 1.5, estimateShare: nil,
                baseXP: 11_578.3668, weekendMultiplier: 1, energyMultiplier: 1, skills: [endurance, quads, glutes]))
    }()

    private static func settings() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://activity-receipt-\(UUID().uuidString.lowercased()).invalid"
        settings.readKey = "isolated-activity-receipt-read"
        settings.appWriteKey = "isolated-activity-receipt-write"
        return settings
    }

    private static func question(recordID: String) -> ActivityQuestionPayload {
        ActivityQuestionPayload(
            recordID: recordID, source: .health,
            prompt: ActivityReceiptCopy.questionPrompt.message,
            detail: ActivityReceiptCopy.questionDetail.message,
            sameLabel: ActivityReceiptCopy.answerSame.message,
            separateLabel: ActivityReceiptCopy.answerSeparate.message
        )
    }

    private static func rowingReceipt(
        question: ActivityQuestionPayload?, settled: Bool,
        finds: [SessionDropItemPayload] = [.init(itemID: "fragment_iron_frame", quantity: 1)],
        findsSealed: Bool? = nil,
        activityID: String = "activity-hevy-w-4",
        // Review fix (finding 1, PR #228 re-review, 28 Sep 2026): placement
        // now reads this field, never `activityID` — defaults to 4 to match
        // the old activityID-derived default, but a Health-founded fixture
        // (`activityID` not shaped `"activity-hevy-…"`) must always pass it
        // explicitly, since there is nothing to derive it from.
        source: ActivitySource = .hevy,
        hevyExerciseIndex: Int? = 4
    ) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: activityID, activity: .rowing, title: "Rowing",
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: 1.02,
            credited: [WorkoutXPAttributionPayload(skill: .conditioning, xp: 701)],
            sources: [ActivitySourcePayload(source: source, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(revision: 1, cause: .initial, reason: nil,
                recordedAt: Date(timeIntervalSince1970: 1_789_776_000))],
            question: question,
            settled: settled,
            finds: settled ? finds : [],
            findsSealed: findsSealed,
            hevyExerciseIndex: hevyExerciseIndex
        )
    }

    nonisolated private static func detail(activities: [ActivityReceiptPayload]) -> WorkoutDetailPayload {
        WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil,
            endedAt: Date(timeIntervalSince1970: 1_789_776_000),
            attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil,
            activities: activities
        )
    }
}

actor ActivityFakeCounter {
    private(set) var value = 0
    @discardableResult
    func increment() -> Int {
        value += 1
        return value
    }
}

/// F39: the receipt tile's skill name was squeezed by the XP beside it and
/// truncated. The name now has a line to itself, so every skill name must fit
/// the width `TileLabelMetrics` gives it on a 402pt phone, two columns wide.
final class SkillNameFitTests: XCTestCase {
    private func nameWidth(of name: String) -> CGFloat {
        let font = UIFont.systemFont(ofSize: TileLabel<EmptyView>.nameSize, weight: .heavy)
        return (name as NSString).size(withAttributes: [
            .font: font, .kern: TileLabel<EmptyView>.nameTracking,
        ]).width.rounded(.up)
    }

    func testEverySkillNameFitsTheTile() {
        let available = CGFloat(TileLabelMetrics.nameWidth(
            tileWidth: TileLabelMetrics.tileWidth(screenWidth: 402)))
        XCTAssertGreaterThan(available, 60)
        XCTAssertEqual(Skill.allCases.count, 15)
        for skill in Skill.allCases {
            let width = nameWidth(of: skill.displayName.uppercased())
            XCTAssertLessThanOrEqual(width, available, "\(skill.displayName)")
        }
    }
}
