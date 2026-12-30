#if DEBUG
import Foundation
import IronroadCore

/// Loot boxes, gear, a drink and "Same activity?" against a server in this process: the pages, `WatchActions`
/// and its key check are the shipping ones, and only the wire is replaced.
///
/// - `box`: a workout's result whose box waits (`WatchCelebrationOutcomeProof` draws it), and a shake in the bag.
/// - `entry`, with `--watch-outings`: a walk in History that Hevy may hold too. Two boxes wait on it, its own and
///   one from a row kept inside it, and its result is on no page of the unread ones.
@MainActor
enum WatchBoxProof {
    static let isResult = WatchMasterProof.screen == "box"
    private static let isTrain = WatchMasterProof.screen == "train" && WatchTrainProof.state == .saved
    static let isEntry = WatchMasterProof.screen == "entry"
    static let resultID = "box-proof-workout", entryID = "activity-health-proof-walk"
    static let shake: ItemID = "creatine_shake"
    private static let rowID = "activity-hevy-proof-walk-0"
    private static var openIDs: Set<String> = []
    private static var isAnswered = false
    private static var worn: [WornSlot: ItemID] = [:]
    private static var waitingDrinks: [ItemID] = []

    // MARK: - What the server holds

    private static func items(in dropID: String) -> [SessionDropItemPayload] {
        if isTrain {
            return [.init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "lamp_standard", quantity: 1),
                    .init(itemID: "lamp_greater", quantity: 1)]
        }
        return dropID == rowID ? [.init(itemID: "lamp_lesser", quantity: 1)]
            : [.init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "leather_hood", quantity: 1)]
    }

    static func drops() -> SessionDropsPayload {
        let boxes: [(id: String, entry: String?)] = isTrain ? [("practice", nil)]
            : isResult ? [(resultID, nil)] : isEntry ? [(entryID, nil), (rowID, entryID)] : []
        return .init(bundles: boxes.map {
            .init(workoutID: $0.id, parentWorkoutID: $0.entry, occurredAt: WatchMasterProof.date,
                  state: openIDs.contains($0.id) ? .opened : .unopened, items: items(in: $0.id))
        }, fragmentSets: [])
    }

    /// The gear that has come out, for the bag. The lamps in the proof bag are its own.
    private static var gearFound: [ItemStack] {
        Set(openIDs.flatMap(items(in:)).map(\.itemID)).sorted().map { ItemStack(itemID: ItemID(rawValue: $0), quantity: 1) }
            .filter { ItemCatalog.item($0.itemID)?.slot != nil }
    }

    /// The bag beside these pages. What is worn is among the stacks too, as the server has it.
    static func bag(holding lamps: [ItemStack]) -> BagPayload {
        .init(stacks: lamps + gearFound + (waitingDrinks.isEmpty ? [.init(itemID: shake, quantity: 1)] : []),
              worn: worn.map { .init(slot: $0.key.rawValue, itemID: $0.value.rawValue) }, coins: 0,
              mixingAvailable: true, waitingDrinks: waitingDrinks)
    }

    // MARK: - What it answers

    /// Nil for the screens without a box or a question, which keep the shipping one and have no key.
    static func actions(settings: ConnectionSettings) -> WatchActions? {
        guard isResult || isEntry || isTrain else { return nil }
        settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: 1,
                                      watchKey: "irw1_watch-master-fixture-only", changes: .on, readsOutings: nil))
        return WatchActions(settings: settings) { try await answer($0) }
    }

    private static func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await Task.sleep(for: .milliseconds(500))
        guard let url = request.url, let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badURL) }
        let words = url.pathComponents, body = request.httpBody ?? Data()
        func id(after word: String) -> String? {
            words.lastIndex(of: word).flatMap { words.indices.contains($0 + 1) ? words[$0 + 1] : nil }
        }
        if let dropID = id(after: "drops") {
            let isRepeat = !openIDs.insert(dropID).inserted, found = items(in: dropID)
            return (try APIJSONCoding.encode(OpenDropsResponse(workoutID: dropID, items: found, opened: true, duplicate: isRepeat,
                newItemIDs: isRepeat ? [] : gearFound.map(\.itemID.rawValue).filter(found.map(\.itemID).contains))), reply)
        }
        if let recordID = id(after: "questions") {
            isAnswered = true
            return (try APIJSONCoding.encode(ActivityAnswerReceiptPayload(recordID: recordID, answer: .same, activityIDs: [entryID],
                                                                          duplicate: false)), reply)
        }
        if words.last == "drink" {
            let itemID = try JSONDecoder().decode(ItemDrinkRequest.self, from: body).itemID
            waitingDrinks = [itemID]
            return (try APIJSONCoding.encode(ItemDrinkResponse(bag: bag(holding: []), itemID: itemID,
                message: ItemDrinking.message(for: itemID) ?? "", duplicate: false)), reply)
        }
        guard let slot = words.last.flatMap(WornSlot.init(rawValue:)) else { throw URLError(.badURL) }
        worn[slot] = try JSONDecoder().decode(WornSlotUpdateRequest.self, from: body).itemID.map(ItemID.init(rawValue:))
        return (try APIJSONCoding.encode(bag(holding: [])), reply)
    }

    // MARK: - The entry of History

    static func entry(settings: ConnectionSettings) -> WatchWorkoutDetailViewModel {
        WatchWorkoutDetailViewModel(workoutID: entryID, settings: settings,
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            request: { _, _, _ in await walk })
    }

    private static var walk: WorkoutDetailPayload {
        let credited = [WorkoutXPAttributionPayload(skill: .endurance, xp: 420)]
        let question = ActivityQuestionPayload(recordID: "health-proof-walk", source: .health,
            prompt: ActivityReceiptCopy.questionPrompt.message, detail: ActivityReceiptCopy.questionDetail.message,
            sameLabel: ActivityReceiptCopy.answerSame.message, separateLabel: ActivityReceiptCopy.answerSeparate.message)
        var walk = WorkoutDetailPayload(id: entryID, title: "Walking", startedAt: WatchMasterProof.date.addingTimeInterval(-1_800),
            endedAt: WatchMasterProof.date, attributions: credited, exercises: [], detailsAvailable: false, detailMessage: nil,
            activity: .init(activityID: entryID, activity: .walking, title: "Walking", method: .performanceDistance,
                explanation: ActivityScoreCopy.scoredFromDistance.message,
                evidenceLabel: ActivityReceipts.evidenceLabel(for: .performanceDistance), speedFactor: 1, credited: credited,
                sources: [.init(source: .health, state: .founding, isPaying: true)],
                sourcesLine: ActivityReceiptCopy.recordedInHealth.message, revisions: [], question: isAnswered ? nil : question,
                settled: isAnswered, finds: []))
        walk.resultID = WatchOutingProof.resultID
        return walk
    }
}
#endif
