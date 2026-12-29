import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// Stage 5, Task 4: the Watch's own activity receipt shows the same figures
/// the phone does, and a pending question carries the same two answers.
@Suite("Watch activity receipt")
@MainActor
struct WatchActivityReceiptTests {

    /// Phone and Watch both format XP with the shared `XPFormat.whole`: whole
    /// XP, thousands-grouped, a negative shown as its magnitude.
    /// `app/tests/iOS/PhoneActivityReceiptPresentationTests.swift`'s
    /// `testRendersMethodEvidenceCreditedAndSources` pins the phone side of
    /// the same contract with the literal "701".
    @Test("The Watch's formatted credited XP is whole and grouped — the phone's own contract")
    func watchCreditsMatchThePhone() {
        let cases: [(Double, String)] = [(0, "0"), (1.4, "1"), (700.6427, "701"), (12_345.0, "12,345"), (-5, "5")]
        for (xp, expected) in cases {
            #expect(XPFormat.whole(xp) == expected)
        }
        let receipt = Self.rowingReceipt(question: nil)
        #expect(receipt.credited.map { XPFormat.whole($0.xp) } == ["701"])
    }

    /// Vision is not on the Watch either, so what is drawn is compared with what the question says.
    @Test("A pending question is drawn in the server's own words, with both answers")
    func watchShowsThePendingQuestion() throws {
        func draw(_ question: ActivityQuestionPayload?, _ name: String, answers: Bool = true) throws -> CGImage {
            try export(WatchActivityReceiptView(receipt: Self.rowingReceipt(question: question),
                                                answers: answers ? Self.answers() : nil),
                       width: 162, name: "watch-activity-receipt-\(name).png")
        }
        let settled = try draw(nil, "settled"), pending = try draw(Self.question(recordID: "health-a"), "pending")
        // Two buttons of 44 points and two lines of words, at two pixels to the point.
        #expect(pending.height > settled.height + 240)
        for (part, other) in [("prompt", Self.question(recordID: "health-a", prompt: "Another prompt?")),
                              ("detail", Self.question(recordID: "health-a", detail: "Another detail.")),
                              ("same", Self.question(recordID: "health-a", same: "Yes")),
                              ("separate", Self.question(recordID: "health-a", separate: "No"))] {
            let isDrawn = try pixels(draw(other, "pending-\(part)")) != pixels(pending)
            #expect(isDrawn, "\(part)")
        }
        let unanswerable = try draw(Self.question(recordID: "health-a"), "pending-no-answers", answers: false)
        #expect(unanswerable.height < pending.height && unanswerable.height > settled.height)
    }

    @Test("What became of an answer is said under the buttons")
    func watchSaysWhatBecameOfAnAnswer() async throws {
        let store = WatchQuestionStore(requests: .init(account: { "a" }, answer: { _, _ in .notSent(.noSignal) }, reread: {}))
        let answers = WatchQuestionAnswers(store: store, reloadEntry: {})
        let receipt = Self.rowingReceipt(question: Self.question(recordID: "health-a"))
        let before = try export(WatchActivityReceiptView(receipt: receipt, answers: answers), width: 162,
                                name: "watch-activity-receipt-unanswered.png")
        await store.answer("health-a", .same, reloadEntry: {})?.value
        let after = try export(WatchActivityReceiptView(receipt: receipt, answers: answers), width: 162,
                               name: "watch-activity-receipt-no-signal.png")
        #expect(after.height > before.height)
    }

    /// Vision is not on the Watch, so the drawn receipt is compared with the
    /// same one missing each part.
    @Test("A recording's time and distance take a line of their own")
    func watchReceiptShowsWhatWasMeasured() throws {
        let ride = Self.ride(measurements: Self.rideMeasurements)
        #expect(ride.factsLine == "15:00 · 15.32 km · 61.3 km/h")
        let measured = try export(WatchActivityReceiptView(receipt: ride), width: 162, name: "watch-activity-receipt-measured.png")
        let bare = try export(WatchActivityReceiptView(receipt: Self.ride(measurements: nil)), width: 162,
                              name: "watch-activity-receipt-not-measured.png")
        #expect(measured.height > bare.height)
    }

    @Test("Each skill's row reads as its tile does, muscle memory included")
    func watchRowsIncludeMuscleMemory() throws {
        let ride = Self.ride(measurements: Self.rideMeasurements)
        let memory = [WorkoutXPAttributionPayload(skill: .endurance, xp: 277)]
        #expect(ride.credits(bonus: memory).map { XPFormat.whole($0.xp) } == ["10,010", "16,544"])
        let included = try export(WatchActivityReceiptView(receipt: ride, bonus: memory), width: 162,
                                  name: "watch-activity-receipt-muscle-memory.png")
        let earnedOnly = try export(WatchActivityReceiptView(receipt: ride), width: 162,
                                    name: "watch-activity-receipt-earned-only.png")
        #expect(try pixels(included) != pixels(earnedOnly))
    }

    @Test("A Hevy row's receipts render after the exercise list, one per activity")
    func watchShowsRowReceiptsInsideTheWorkout() async throws {
        let settings = Self.settings()
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_776_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Bench Press", templateID: nil, sets: [
                    .init(index: 0, type: "normal", weightKilograms: 60, repetitions: 8,
                          distanceMetres: nil, durationSeconds: nil, rpe: nil,
                          attributions: [.init(skill: .chest, xp: 83)], isScored: true, message: nil)
                ])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(question: nil, activityID: "activity-hevy-w-1")]
        )
        let viewModel = WatchWorkoutDetailViewModel(workoutID: "w", settings: settings,
            request: { _, _, _ in detail })
        await viewModel.refresh()
        #expect(viewModel.detail?.activities?.count == 1)
        #expect(viewModel.detail?.activities?.first?.activityID == "activity-hevy-w-1")

        try export(
            WatchWorkoutDetailScreen(workoutID: "w", settings: settings, readModel: viewModel),
            width: 162, name: "watch-activity-receipt-under-workout.png"
        )
    }

    /// Review fix (finding 1, PR #228 re-review, 28 Sep 2026): a Health-
    /// *founded* activity (`"activity-health-a"`, no `"hevy-<workoutID>-"`
    /// shape) that a Hevy record has since linked to must still merge into
    /// that exercise's own row on the Watch, exactly like the phone —
    /// `ActivityReceiptLookup` is the one shared implementation both apps
    /// call, so this proves it resolves by `hevyExerciseIndex` when
    /// compiled and run inside the Watch target too, not only the phone's.
    @Test("A Health-founded, Hevy-linked activity merges into its own exercise row's XP, on the Watch too")
    func watchExerciseRowMergesAHealthFoundedLinkedActivity() async throws {
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_776_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Rowing", templateID: nil, sets: [])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(
                question: nil, activityID: "activity-health-a", source: .health, hevyExerciseIndex: 0
            )]
        )
        let byExercise = ActivityReceiptLookup.byExerciseIndex(in: detail)
        #expect(byExercise[0]?.activityID == "activity-health-a")
        #expect(ActivityReceiptLookup.creditedTotalXP(byExercise[0]) == 701)

        // Render the real screen too, proving the Watch's own composition
        // does not regress for this shape.
        let settings = Self.settings()
        let viewModel = WatchWorkoutDetailViewModel(workoutID: "w", settings: settings, request: { _, _, _ in detail })
        await viewModel.refresh()
        try export(
            WatchWorkoutDetailScreen(workoutID: "w", settings: settings, readModel: viewModel),
            width: 162, name: "watch-activity-receipt-health-founded-linked.png"
        )
    }

    /// Same shape, but the Hevy record is still `pending` — the question
    /// (unanswerable from the Watch, per Task 3's review-focus item 3, but
    /// still correctly placed) must resolve to the same exercise row, not
    /// be dropped for want of a `"activity-hevy-…"`-shaped id.
    @Test("A Health-founded activity pending on a Hevy exercise still resolves its row, on the Watch too")
    func watchExerciseRowMergesAHealthFoundedPendingActivity() {
        let detail = WorkoutDetailPayload(
            id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 1_789_776_000),
            attributions: [], exercises: [
                .init(index: 0, title: "Rowing", templateID: nil, sets: [])
            ],
            detailsAvailable: true, detailMessage: nil,
            activities: [Self.rowingReceipt(
                question: Self.question(recordID: "hevy-w-0"), activityID: "activity-health-a",
                source: .health, hevyExerciseIndex: 0, settled: false
            )]
        )
        let byExercise = ActivityReceiptLookup.byExerciseIndex(in: detail)
        #expect(byExercise[0]?.activityID == "activity-health-a")
        #expect(byExercise[0]?.question?.recordID == "hevy-w-0")
    }

    @Test("An activity id (Hevy-held or Health-only) never reads as old history")
    func activityIDsAreNotOldHistory() {
        let hevyHeld = WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "activity-hevy-w-4", detailMessage: nil)
        #expect(hevyHeld.title == "RECORDED ACTIVITY")

        let healthOnly = WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "activity-health-a", detailMessage: nil)
        #expect(healthOnly.title == "RECORDED ACTIVITY")

        // Unchanged for everything else (the same pin `WatchWorkoutStyleTests.healthDetailCopy` covers).
        let derived = WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "derived-abc", detailMessage: nil)
        #expect(derived.title == "RECORDED IN APPLE HEALTH")
    }

    // MARK: Fixtures

    private static func settings() -> ConnectionSettings {
        let suite = "watch-activity-receipt-\(UUID().uuidString)"
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!,
            activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil })
        settings.serverURLString = "https://watch-activity-receipt-\(UUID().uuidString.lowercased()).invalid"
        settings.readKey = "isolated-watch-activity-read"
        settings.notificationWriteKey = ""
        return settings
    }

    private static func question(
        recordID: String, prompt: String = ActivityReceiptCopy.questionPrompt.message,
        detail: String = ActivityReceiptCopy.questionDetail.message, same: String = ActivityReceiptCopy.answerSame.message,
        separate: String = ActivityReceiptCopy.answerSeparate.message
    ) -> ActivityQuestionPayload {
        ActivityQuestionPayload(recordID: recordID, source: .health, prompt: prompt, detail: detail,
                                sameLabel: same, separateLabel: separate)
    }

    private static func answers() -> WatchQuestionAnswers {
        .init(store: .init(requests: .init(account: { "a" }, answer: { _, _ in .unanswered }, reread: {})), reloadEntry: {})
    }

    private static func rowingReceipt(
        question: ActivityQuestionPayload?, activityID: String = "activity-hevy-w-4",
        // Review fix (finding 1, PR #228 re-review, 28 Sep 2026): placement
        // (both the phone's and the Watch's own exercise-row XP merge) reads
        // this field now, never `activityID` — default 4 matches the old
        // activityID-derived default; a Health-founded fixture must always
        // pass it explicitly.
        source: ActivitySource = .hevy,
        hevyExerciseIndex: Int? = 4,
        settled: Bool = true
    ) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: activityID, activity: .rowing, title: "Rowing",
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: 1.02,
            credited: settled ? [WorkoutXPAttributionPayload(skill: .conditioning, xp: 701)] : [],
            sources: [ActivitySourcePayload(source: source, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(revision: 1, cause: .initial, reason: nil,
                recordedAt: Date(timeIntervalSince1970: 1_789_776_000))],
            question: question,
            settled: settled,
            finds: settled ? [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1)] : [],
            hevyExerciseIndex: hevyExerciseIndex
        )
    }

    private static let rideMeasurements = ActivityMeasurementsPayload(
        startedAt: Date(timeIntervalSince1970: 1_792_068_000), endedAt: Date(timeIntervalSince1970: 1_792_068_900),
        activeSeconds: 900, elapsedSeconds: 900, distanceMetres: 15_315.3, averageWatts: nil)

    private static func ride(measurements: ActivityMeasurementsPayload?) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: "activity-health-ride", activity: .cycling, title: "Cycling", method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance), speedFactor: 1.5,
            credited: [.init(skill: .quads, xp: 10_010.024388), .init(skill: .endurance, xp: 16_267.126909)],
            sources: [.init(source: .health, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHealth.message, revisions: [], question: nil,
            settled: true, finds: [], measurements: measurements)
    }

    private func pixels(_ image: CGImage) throws -> Data {
        try #require(image.dataProvider?.data) as Data
    }

    @discardableResult
    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws -> CGImage {
        // Same convention as `WatchWorkoutStyleTests.export`: real production
        // composition, rendered for visual review, not a decorative-constant
        // assertion.
        let renderer = ImageRenderer(content: content.padding(2).frame(width: width)
            .background(WatchWorkoutStyle.background).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return image
    }
}
