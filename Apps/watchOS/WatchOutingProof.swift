#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Outings against a stand-in Health and server in this process. The store, the
/// key check and the pages are the shipping ones; only Health, the wire and the
/// server's own figures are replaced.
///
/// `--watch-outings` beside `--watch-master-proof history` or `settings`: the
/// iPhone has given its key, and Health holds a ride and a walk that nobody has
/// looked for yet. There is no signal until a test taps `outings.signal`.
@MainActor
enum WatchOutingProof {
    static let isRequested = ProcessInfo.processInfo.arguments.contains("--watch-outings")
    fileprivate(set) static var hasSignal = false
    private static var taken: Set<String> = []

    private static let ride = outing("00000000-0000-4000-8000-000000000001", .cycling, minutesAgo: 190, minutes: 48, metres: 18_400)
    private static let walk = outing("00000000-0000-4000-8000-000000000002", .walking, minutesAgo: 35, minutes: 52, metres: 4_600)

    private static func outing(_ id: String, _ activity: ActivityType, minutesAgo: Double, minutes: Double,
                               metres: Double) -> RecordedCardioWorkout {
        let end = WatchMasterProof.date.addingTimeInterval(-minutesAgo * 60)
        return .init(id: id, activity: .other, start: end.addingTimeInterval(-minutes * 60), end: end, heartRateSamples: [],
                     activeEnergyKilocalories: nil, distanceMetres: metres, activityType: activity, activeSeconds: minutes * 60,
                     averageWatts: nil, isIndoor: false, isFromWatch: true)
    }

    /// Every proof page has one, so that none reads the real Health or the
    /// Watch's own kept outings. Without a grant it finds and sends nothing.
    static func store(_ settings: ConnectionSettings) -> WatchOutingStore {
        if isRequested {
            settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: 1,
                                          watchKey: "irw1_watch-master-fixture-only", changes: .on, readsOutings: true))
        }
        return WatchOutingStore(reader: WatchProofHealth(workouts: [ride, walk]),
            sender: WatchActions(settings: settings) { try await answer($0) }, permission: { .current(settings) },
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent("watch-outings-" + UUID().uuidString),
            now: { WatchMasterProof.date })
    }

    private static func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        guard hasSignal else { throw URLError(.notConnectedToInternet) }
        guard let url = request.url, let body = request.httpBody,
              let reply = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { throw URLError(.badServerResponse) }
        let outing = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        let isRepeat = !taken.insert(outing.workoutUUID).inserted
        return (try APIJSONCoding.encode(HealthActivityReceiptPayload(submissionID: outing.submissionID,
            activityID: "activity-" + outing.workoutUUID, linkState: .founding, method: outing.method,
            explanation: "Paid by distance.", baseXP: [.init(skill: "endurance", displayName: "Endurance", xp: 212)],
            duplicate: isRepeat)), reply)
    }

    // MARK: - What the walk came to

    /// The inbox once the walk is taken, or nil for the proof's own empty one.
    static var inbox: WorkoutOutcomeListPayload? {
        get throws {
            guard taken.contains(walk.id) else { return nil }
            struct Page: Encodable {
                let schemaVersion = 1, items: [ProgressionInboxItem], outcomes: [WorkoutOutcomePayload], unseenCount = 1, hasMore = false
            }
            let result = try result(seenAt: nil)
            return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
                from: APIJSONCoding.encode(Page(items: [.outcome(result)], outcomes: [result])))
        }
    }

    static let resultID = "evt_00000000000000000000000000000416"

    static func coordinator(_ settings: ConnectionSettings) -> WatchNotificationCoordinator {
        WatchCelebrationOutcomeProof.coordinator(unseen: try! result(seenAt: nil),
                                                 seen: try! result(seenAt: WatchMasterProof.date.addingTimeInterval(1)),
                                                 settings: settings)
    }

    private static func result(seenAt: Date?) throws -> WorkoutOutcomePayload {
        let before = Double(LevelCurve.xp(forLevel: 14)), totalLevel = Skill.allCases.count + 13
        return try WorkoutOutcomePayload(
            id: resultID, source: .healthKit, sourceWorkoutID: walk.id,
            workoutID: "activity-" + walk.id, workoutTitle: "Walking",
            occurredAt: walk.end, finalizedAt: WatchMasterProof.date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 212, totalLevelBefore: totalLevel, totalLevelAfter: totalLevel,
            skillAwards: [.init(skill: .endurance, xpAwarded: 212, totalXPBefore: before, totalXPAfter: before + 212,
                levelBefore: 14, levelAfter: 14)],
            reward: nil,
            presentation: .init(contentVersion: 3, category: .workoutSummary, categoryIdentifier: .workoutSummary,
                title: "Walking added", body: "212 XP earned from Walking.", iconToken: .adventureLog,
                actionIdentifier: .viewWorkout, actionTitle: "View workout", route: .workoutOutcome), seenAt: seenAt
        ).validated()
    }
}

/// Health with a few outings in it, handed over once.
@MainActor
private final class WatchProofHealth: WatchOutingReading {
    private let workouts: [RecordedCardioWorkout]
    private var listener: AsyncThrowingStream<WatchOutingBatch, any Error>.Continuation?

    init(workouts: [RecordedCardioWorkout]) { self.workouts = workouts }

    func shouldAsk() async -> Bool { true }
    func ask() async throws {}

    func batches(after anchor: Data?) -> AsyncThrowingStream<WatchOutingBatch, any Error> {
        AsyncThrowingStream { listener in
            if anchor == nil { listener.yield(.init(workouts: workouts, anchor: Data("all".utf8))) }
            self.listener = listener
        }
    }
}

/// In a corner, unseen in a picture: a test's way to bring the signal back.
struct WatchOutingProofSignal: View {
    var body: some View {
        if WatchOutingProof.isRequested {
            Button { WatchOutingProof.hasSignal = true } label: {
                Color.clear.frame(width: 44, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("outings.signal")
        }
    }
}
#endif
