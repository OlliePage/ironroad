#if DEBUG
import Foundation
import IronroadCore

/// Loot boxes and "Same activity?" against a server in this process: the pages, `WatchActions` and its key
/// check are the shipping ones, and only the wire is replaced.
///
/// On a workout's result (`WatchCelebrationOutcomeProof` draws it):
/// - `box-outcome`: the player has opened it on the iPhone since.
/// - `box-shut`: it waits. `box-long`: it waits, and seven kinds of everyday item come out.
/// - `box-unlisted`: the list of boxes cannot be read, and the box is all that the result has to tell of.
/// - `box-slow`: opening it gets no answer for as long as the test looks. `box-offline`: there is no signal.
///
/// On an entry of History:
/// - `entry-boxes`: its own box waits, and then one from a row kept inside it.
/// - `question`: a walk that Hevy may hold too. `question-offline`: there is no signal.
/// - `entry-result`, with `--watch-outings`: a walk whose result is on no page of the unread ones.
@MainActor
enum WatchBoxProof {
    static let isResult = ["box-outcome", "box-shut", "box-long", "box-slow", "box-offline", "box-unlisted"].contains(WatchMasterProof.screen)
    static let isEntry = ["entry-boxes", "question", "question-offline", "entry-result"].contains(WatchMasterProof.screen)
    static let resultID = "box-proof-workout", entryID = "proof-push", rowID = "activity-hevy-proof-push-0"
    private static var openIDs: Set<String> = WatchMasterProof.screen == "box-outcome" ? [resultID] : []
    private static var isAnswered = false

    // MARK: - What the server holds

    private static func items(in dropID: String) -> [SessionDropItemPayload] {
        if WatchMasterProof.screen == "box-long" {
            return ["lamp_lesser", "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette", "stack_pin_dirk", "whey_shake",
                    "whey_lump"].map { .init(itemID: $0, quantity: 1) }
        }
        return dropID == rowID ? [.init(itemID: "lamp_lesser", quantity: 1)]
            : [.init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "leather_hood", quantity: 1)]
    }

    static func drops() throws -> SessionDropsPayload {
        if WatchMasterProof.screen == "box-unlisted" { throw URLError(.notConnectedToInternet) }
        let boxes: [(id: String, entry: String?)] = isResult ? [(resultID, nil)]
            : WatchMasterProof.screen == "entry-boxes" ? [(entryID, nil), (rowID, entryID)] : []
        return .init(bundles: boxes.map {
            .init(workoutID: $0.id, parentWorkoutID: $0.entry, occurredAt: WatchMasterProof.date,
                  state: openIDs.contains($0.id) ? .opened : .unopened, items: items(in: $0.id))
        }, fragmentSets: [])
    }

    /// The gear that has come out, for the bag. The lamps in the proof bag are its own.
    static var gearFound: [ItemStack] {
        Set(openIDs.flatMap(items(in:)).map(\.itemID)).sorted().map { ItemStack(itemID: ItemID(rawValue: $0), quantity: 1) }
            .filter { ItemCatalog.item($0.itemID)?.slot != nil }
    }

    // MARK: - What it answers

    /// Nil for the screens without a box or a question, which keep the shipping one and have no key.
    static func actions(settings: ConnectionSettings) -> WatchActions? {
        guard isResult || isEntry else { return nil }
        settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: 1,
                                      watchKey: "irw1_watch-master-fixture-only", changes: .on, readsOutings: nil))
        return WatchActions(settings: settings) { try await answer($0) }
    }

    private static func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        switch WatchMasterProof.screen {
        case "box-slow": try await Task.sleep(for: .seconds(600))
        case "box-offline", "question-offline":
            try await Task.sleep(for: .milliseconds(300))
            throw URLError(.notConnectedToInternet)
        default: try await Task.sleep(for: .milliseconds(500))
        }
        guard let url = request.url, let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil),
              let place = url.pathComponents.lastIndex(of: "drops") ?? url.pathComponents.lastIndex(of: "questions"),
              url.pathComponents.indices.contains(place + 1) else { throw URLError(.badURL) }
        let id = url.pathComponents[place + 1]
        guard url.pathComponents[place] == "drops" else {
            isAnswered = true
            return (try APIJSONCoding.encode(ActivityAnswerReceiptPayload(recordID: id, answer: .same, activityIDs: [walkID],
                                                                          duplicate: false)), reply)
        }
        let isRepeat = !openIDs.insert(id).inserted
        return (try APIJSONCoding.encode(OpenDropsResponse(workoutID: id, items: items(in: id), opened: true, duplicate: isRepeat,
                                                           newItemIDs: isRepeat ? [] : gearFound.map(\.itemID.rawValue)
                                                               .filter(items(in: id).map(\.itemID).contains))), reply)
    }

    // MARK: - The entry of History

    private static let walkID = "activity-health-proof-walk"

    static func entry(settings: ConnectionSettings) -> WatchWorkoutDetailViewModel {
        let isWalk = WatchMasterProof.screen != "entry-boxes"
        return WatchWorkoutDetailViewModel(workoutID: isWalk ? walkID : entryID, settings: settings,
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            request: { _, _, _ in await isWalk ? walk : lift })
    }

    private static var lift: WorkoutDetailPayload {
        .init(id: entryID, title: "Push workout", startedAt: WatchMasterProof.date.addingTimeInterval(-2_700), endedAt: WatchMasterProof.date,
              attributions: [.init(skill: .chest, xp: 831), .init(skill: .triceps, xp: 246)], exercises: [], detailsAvailable: false,
              detailMessage: "Saved workout XP. Detailed sets are unavailable for this receipt.")
    }

    private static var walk: WorkoutDetailPayload {
        let credited = [WorkoutXPAttributionPayload(skill: .endurance, xp: 420)]
        let hasResult = WatchMasterProof.screen == "entry-result"
        let question = ActivityQuestionPayload(recordID: "health-proof-walk", source: .health,
            prompt: ActivityReceiptCopy.questionPrompt.message, detail: ActivityReceiptCopy.questionDetail.message,
            sameLabel: ActivityReceiptCopy.answerSame.message, separateLabel: ActivityReceiptCopy.answerSeparate.message)
        var walk = WorkoutDetailPayload(id: walkID, title: "Walking", startedAt: WatchMasterProof.date.addingTimeInterval(-1_800), endedAt: WatchMasterProof.date,
            attributions: credited, exercises: [], detailsAvailable: false, detailMessage: nil,
            activity: .init(activityID: walkID, activity: .walking, title: "Walking", method: .performanceDistance,
                explanation: ActivityScoreCopy.scoredFromDistance.message,
                evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance), speedFactor: 1, credited: credited,
                sources: [.init(source: .health, state: .founding, isPaying: true)],
                sourcesLine: ActivityReceiptCopy.recordedInHealth.message, revisions: [], question: isAnswered || hasResult ? nil : question,
                settled: isAnswered || hasResult, finds: []))
        walk.resultID = hasResult ? WatchOutingProof.resultID : nil
        return walk
    }
}
#endif
