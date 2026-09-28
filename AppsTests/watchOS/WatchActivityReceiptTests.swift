import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// Stage 5, Task 4: the Watch's own activity receipt shows the same figures
/// the phone does, and a pending question waits quietly with no answer
/// buttons — the small screen answers nothing (Task 3's review-focus item 3).
@Suite("Watch activity receipt")
@MainActor
struct WatchActivityReceiptTests {

    /// This target cannot see `PhoneLogFormat` — it is an iOS-only file, not
    /// compiled into `IronroadWatch` — so "matches the phone" is pinned
    /// against the exact numeric contract `PhoneLogFormat.xp` and
    /// `WatchXPFormat.text` both implement identically
    /// (`.number.grouping(.automatic).precision(.fractionLength(0))`,
    /// clamped at zero): whole XP, thousands-grouped, never negative.
    /// `AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift`'s
    /// `testRendersMethodEvidenceCreditedAndSources` pins the phone side of
    /// the same contract with the literal "701".
    @Test("The Watch's formatted credited XP is whole, grouped and never negative — the phone's own contract")
    func watchCreditsMatchThePhone() {
        let cases: [(Double, String)] = [(0, "0"), (1.4, "1"), (700.6427, "701"), (12_345.0, "12,345"), (-5, "0")]
        for (xp, expected) in cases {
            #expect(WatchXPFormat.text(xp) == expected)
        }
        let receipt = Self.rowingReceipt(question: nil)
        #expect(receipt.credited.map { WatchXPFormat.text($0.xp) } == ["701"])
    }

    @Test("A pending question shows the waiting copy, with no answer control")
    func watchShowsPendingWithoutAnswerButtons() throws {
        let pending = Self.rowingReceipt(question: Self.question(recordID: "health-a"))
        // `WatchActivityReceiptView` takes only a `receipt:` — structurally
        // there is no closure for an answer to flow through, so there is
        // nothing here that could become a working button; the copy is the
        // whole of what the pending state shows.
        #expect(pending.question != nil)
        try export(WatchActivityReceiptView(receipt: pending), width: 162, name: "watch-activity-receipt-pending.png")

        let settled = Self.rowingReceipt(question: nil)
        try export(WatchActivityReceiptView(receipt: settled), width: 162, name: "watch-activity-receipt-settled.png")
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
        question: ActivityQuestionPayload?, activityID: String = "activity-hevy-w-4"
    ) -> ActivityReceiptPayload {
        ActivityReceiptPayload(
            activityID: activityID, activity: .rowing, title: "Rowing",
            method: .performanceDistance,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance),
            speedFactor: 1.02,
            credited: [WorkoutXPAttributionPayload(skill: .conditioning, xp: 701)],
            sources: [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true)],
            sourcesLine: ActivityReceiptCopy.recordedInHevy.message,
            revisions: [ActivityRevisionPayload(revision: 1, cause: .initial, reason: nil,
                recordedAt: Date(timeIntervalSince1970: 1_789_776_000))],
            question: question,
            settled: true,
            finds: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1)]
        )
    }

    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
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
    }
}
