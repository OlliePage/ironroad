import Foundation
import IronroadCore
import Observation

/// The finished workouts on their way to the server. One leaves this device
/// only when the server has it, or when the player says which of two to keep.
@MainActor @Observable
final class WorkoutOutbox {
    /// What became of a workout that was saved. Whatever this says, it is kept.
    enum Saved: Equatable, Sendable {
        case scored(workoutID: String, resultID: String?)
        /// The server has it and its XP is still to come.
        case pending(workoutID: String)
        /// The server has it, and pays it once the player has said what they weigh.
        case needsWeight(workoutID: String)
        /// It goes by itself, as the bytes it was kept as.
        case waitingForSignal
        case alreadyInLog(AlreadyInLogPayload)
        /// The server will never take it: one of `UnsentWorkout`'s reasons.
        case setAside(String)

        init(_ receipt: LoggedWorkoutReceipt) {
            self = switch receipt.state {
            case .scored: .scored(workoutID: receipt.workoutID, resultID: receipt.resultID)
            case .pending: receipt.needsWeight == true ? .needsWeight(workoutID: receipt.workoutID) : .pending(workoutID: receipt.workoutID)
            }
        }
    }

    /// A phone's clock that runs fast names an end the server's clock has not
    /// come to, and it takes the same bytes once it has. One still refused for
    /// that after a day is refused for something else.
    private static let longestWait: TimeInterval = 86_400

    /// The oldest first.
    private(set) var workouts: [UnsentWorkout] = []
    private(set) var unreadable: [UnreadableWorkout] = []
    /// The last answer about each, since this app was opened.
    private(set) var answers: [String: Saved] = [:]
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var scope = ""
    @ObservationIgnored private let services: LiveWorkoutStore.Services
    @ObservationIgnored private let toHealth: LiftsToHealth?

    init(_ services: LiveWorkoutStore.Services, toHealth: LiftsToHealth?) {
        self.services = services
        self.toHealth = toHealth
    }

    /// Reads what `scope`'s player has waiting. A folder that will not open yet
    /// leaves what is known as it is.
    func load(scope: String) {
        if scope != self.scope {
            self.scope = scope
            (workouts, unreadable, answers) = ([], [], [:])
        }
        guard let kept = try? services.files.unsent(scope: scope) else { return }
        (workouts, unreadable) = (kept.workouts, kept.unreadable)
    }

    /// On the disk before it is anywhere else.
    func add(_ unsent: UnsentWorkout) throws {
        try services.files.write(unsent, scope: scope)
        workouts.removeAll { $0.id == unsent.id }
        workouts.append(unsent)
        answers[unsent.id] = nil
    }

    // MARK: - Sending

    /// Sends what waits, one at a time. Asked again while it is at it, there is
    /// still only one sending, and it takes what has been added since.
    func send() async {
        if let sending { return await sending.value }
        let sending = Task { await sendAll() }
        self.sending = sending
        await sending.value
    }

    private func sendAll() async {
        defer { sending = nil }
        // By what is sent: one answered with Keep both meanwhile is another thing to send.
        var tried: Set<Data> = []
        // The key can be another player's a moment before this app has heard of it.
        while services.scope() == scope, let client = services.client(),
              let next = workouts.first(where: { $0.isWaiting && !tried.contains($0.body) }) {
            tried.insert(next.body)
            let asked = scope
            guard await send(next, by: client) || asked != scope else { break }
        }
        for unsent in workouts where unsent.isWaiting && answers[unsent.id] == nil { answers[unsent.id] = .waitingForSignal }
        // By itself: the finish waits for the XP and not for Health.
        if let toHealth { Task { [scope] in await toHealth.save(scope: scope) } }
    }

    /// False when the next one would fare no better.
    private func send(_ unsent: UnsentWorkout, by client: SkillsAPIClient) async -> Bool {
        let asked = scope
        var kept = unsent, saved: Saved, answer: TrialEvent.Answer, goesOn = true
        do {
            let receipt = try await client.saveLoggedWorkout(body: unsent.body)
            note(.ok, of: unsent)
            // Before it leaves the outbox, so that closing the app here loses nothing.
            toHealth?.add(unsent, scope: asked)
            // A successful POST still counts as saved. If neither archive can
            // take the summary, leave the original bytes for an idempotent retry.
            let canRemove: Bool
            if let summary = unsent.matchSummary {
                canRemove = !asked.isEmpty && receipt.workoutID == summary.workoutID
                    && summary.workoutID == LoggedWorkouts.workoutID(for: unsent.id)
                    && (try? services.files.rememberRook(summary, scope: asked)) != nil
            } else {
                canRemove = true
            }
            if canRemove { try? services.files.removeUnsent(id: unsent.id, scope: asked) }
            if asked == scope {
                workouts.removeAll { $0.id == unsent.id }
                answers[unsent.id] = Saved(receipt)
            }
            return true
        } catch LoggedWorkoutRefusal.alreadyInLog(let there) {
            kept.question = there
            (saved, answer) = (.alreadyInLog(there), .asked)
        } catch LoggedWorkoutRefusal.invalid(reason: "endedAt") where !hasWaitedLongEnough(&kept) {
            (saved, answer) = (.waitingForSignal, .refused)
        } catch LoggedWorkoutRefusal.invalid {
            (saved, answer) = (.setAside(UnsentWorkout.invalid), .refused)
        } catch LoggedWorkoutRefusal.tooLarge {
            (saved, answer) = (.setAside(UnsentWorkout.tooLarge), .refused)
        } catch LoggedWorkoutRefusal.conflict {
            (saved, answer) = (.setAside(UnsentWorkout.conflict), .refused)
        } catch SkillsAPIError.server(let status) where status >= 500 {
            // It may be this one that the server falls over on, and then the
            // others would wait behind it for ever.
            (saved, answer) = (.waitingForSignal, .serverError)
        } catch {
            // No signal, a lost answer, or a server that cannot say now.
            (saved, answer) = (.waitingForSignal, .noSignal)
            goesOn = false
        }
        note(answer, of: unsent)
        if case .setAside(let reason) = saved { kept.setAsideReason = reason }
        if kept != unsent { try? services.files.write(kept, scope: asked) }
        if asked == scope {
            if let index = workouts.firstIndex(where: { $0.id == unsent.id }) { workouts[index] = kept }
            answers[unsent.id] = saved
        }
        return goesOn
    }

    /// In the trial record, under its own lift.
    private func note(_ answer: TrialEvent.Answer, of unsent: UnsentWorkout) {
        services.trial?.add(.save(.submission, answer), at: services.now(), of: unsent.startedAt)
    }

    private func hasWaitedLongEnough(_ unsent: inout UnsentWorkout) -> Bool {
        let now = services.now()
        // A clock put back since must not make the day longer than one.
        let first = min(unsent.firstRefusedAt ?? now, now)
        unsent.firstRefusedAt = first
        return now.timeIntervalSince(first) >= Self.longestWait
    }

    // MARK: - The player's answers

    /// Which to keep, where the Log has one like it. Nil when this one is gone,
    /// or when the answer could not be written and is asked for again.
    func answer(_ id: String, saveBoth: Bool) async -> Saved? {
        guard var unsent = workouts.first(where: { $0.id == id }), unsent.question != nil else { return nil }
        guard saveBoth else {
            remove(id)
            return nil
        }
        guard let sent = try? APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: unsent.body),
              let body = try? APIJSONCoding.encode(LoggedWorkoutSubmission(
                schemaVersion: sent.schemaVersion, id: sent.id, routineID: sent.routineID, title: sent.title, startedAt: sent.startedAt,
                endedAt: sent.endedAt, keepBoth: true, exercises: sent.exercises, planID: sent.planID, leftOut: sent.leftOut,
                rookSlots: sent.rookSlots, rookPracticeSlots: sent.rookPracticeSlots, rookPlanReceipt: sent.rookPlanReceipt)) else { return nil }
        unsent.body = body
        unsent.question = nil
        guard (try? add(unsent)) != nil else { return nil }
        await send()
        return answers[id]
    }

    /// The player's own word. One that only waits for signal is never taken away.
    func remove(_ id: String) {
        guard let unsent = workouts.first(where: { $0.id == id }), !unsent.isWaiting,
              (try? services.files.removeUnsent(id: id, scope: scope)) != nil else { return }
        workouts.removeAll { $0.id == id }
        answers[id] = nil
    }

    /// The player has read that it cannot be opened. Its file stays on the disk.
    func remove(_ unreadable: UnreadableWorkout) {
        guard !unreadable.isFromANewerApp, (try? services.files.moveAsideUnsent(unreadable, scope: scope)) != nil else { return }
        self.unreadable.removeAll { $0 == unreadable }
    }
}
