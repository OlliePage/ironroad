import Foundation
import IronroadCore
import Logging

/// Puts medals on the Log and on the answer to a run. They are for whoever may
/// record a run (`run` in `IRONROAD_TRAIN_PARTS`), and no reply waits or fails
/// for want of them.
struct MedalReplies: Sendable {
    let train: TrainService?
    let medals: (any MedalReading)?
    let logger: Logger

    private func read<Found: Sendable>(for caller: Caller, _ ask: (any MedalReading) async throws -> Found) async -> Found? {
        guard let medals, WebhookRouter.trainService(train, openFor: [.run], to: caller).service != nil else { return nil }
        do { return try await ask(medals) } catch {
            logger.error("Could not read medals", metadata: ["error": .string(String(describing: error))])
            return nil
        }
    }

    func add(to workouts: inout [WorkoutSummaryPayload], for caller: Caller) async {
        let ids = workouts.map(\.id)
        guard let found = await read(for: caller, { try await $0.medals(among: ids, for: caller.user) }), !found.isEmpty else { return }
        for index in workouts.indices { workouts[index].medal = found[workouts[index].id]?.first }
    }

    func add(to workout: inout WorkoutDetailPayload, for caller: Caller) async {
        let id = workout.id
        workout.medals = await read(for: caller) { try await $0.medals(among: [id], for: caller.user) }?[id]
    }

    /// The same bytes sent again are told of the same win.
    func added(to receipt: HealthActivityReceiptPayload, _ activity: ActivityType, for caller: Caller) async -> HealthActivityReceiptPayload {
        guard receipt.linkState != .pending else { return receipt }
        var receipt = receipt
        let id = receipt.activityID
        receipt.medal = await read(for: caller) { try await $0.win(ofActivity: id, activity, for: caller.user) } ?? nil
        return receipt
    }
}
