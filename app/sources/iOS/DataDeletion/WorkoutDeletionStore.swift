import Combine
import Foundation
import IronroadCore

/// Asks what deleting one workout would take, and deletes exactly that once the
/// player has said yes. It asks in the same way about those that the Log only hid.
@MainActor
final class WorkoutDeletionStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any WorkoutDeletionAPI)?

    enum Subject: Hashable {
        case one(id: String)
        case hidden
    }

    enum Answer: Equatable {
        case one(WorkoutDeletionPayload)
        case hidden(HiddenWorkoutsPayload)

        var stamp: String {
            switch self {
            case .one(let answer): answer.stamp
            case .hidden(let answer): answer.stamp
            }
        }
    }

    enum Stage: Equatable {
        case closed, asking
        case question(Answer)
        case deleting, done
    }

    /// What `stage` and `problem` are about.
    @Published private(set) var subject: Subject?
    @Published private(set) var stage = Stage.closed
    @Published private(set) var problem: String?
    /// How many the server still keeps that the player deleted. Nil for none.
    @Published private(set) var hidden: HiddenWorkoutsPayload?

    private let clientProvider: ClientProvider
    /// Its heart rate is on this iPhone alone, and goes with it.
    private let forgetHeart: @MainActor (_ id: String) -> Void
    /// Counts every question and change of account, so an answer that has been
    /// overtaken is dropped.
    private var generation = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, clientProvider: ClientProvider? = nil, hearts: HeartTraceFiles = HeartTraceFiles()) {
        forgetHeart = { [weak settings] in if let settings { hearts.remove(activityID: $0, scope: settings.accountScope) } }
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return SkillsAPIClient(baseURL: connection.url, readKey: connection.key, appWriteKey: settings.writeConfiguration?.key)
        }
        // One player's question must never be answered for another.
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in self?.forget() }
    }

    var isBusy: Bool { stage == .asking || stage == .deleting }
    /// Anything is on screen about one workout.
    var isAskingAboutOne: Bool { if case .one? = subject { true } else { false } }

    func countHidden() async {
        guard stage == .closed, let client = clientProvider() else { return }
        let owner = generation, answer = try? await client.hiddenWorkouts()
        guard owner == generation else { return }
        hidden = answer
    }

    func ask(_ subject: Subject) async {
        guard !isBusy else { return }
        await ask(subject, because: nil)
    }

    /// Puts the question away. Nothing is deleted.
    func keep() {
        guard stage != .deleting else { return }
        generation &+= 1
        (subject, stage, problem) = (nil, .closed, nil)
    }

    /// Ends at `done` once the server has deleted what the question named, or
    /// says that it already has: the answer to an earlier try can have been lost.
    func delete() async {
        guard case .question(let asked) = stage, let subject else { return }
        let owner = begin(subject, .deleting)
        do {
            guard let client = clientProvider() else { throw SkillsAPIError.notConfigured }
            switch subject {
            case .one(let id): _ = try await client.delete(workout: id, stamp: asked.stamp)
            case .hidden: _ = try await client.deleteHiddenWorkouts(stamp: asked.stamp)
            }
            guard owner == generation else { return }
            isGone(subject)
        } catch PlayerDataRefusal.nothingThere {
            if owner == generation { isGone(subject) }
        } catch PlayerDataRefusal.changedSinceAsked {
            guard owner == generation else { return }
            stage = .closed
            await ask(subject, because: DataDeletionCopy.refused(.changedSinceAsked))
        } catch {
            guard owner == generation else { return }
            stage = .closed
            problem = DataDeletionStore.mayHaveGone(error) ? DataDeletionCopy.noAnswer : DataDeletionStore.words(for: error)
        }
    }

    private func isGone(_ subject: Subject) {
        if case .one(let id) = subject { forgetHeart(id) }
        stage = .done
    }

    private func ask(_ subject: Subject, because reason: String?) async {
        let owner = begin(subject, .asking)
        problem = reason
        do {
            guard let client = clientProvider() else { throw SkillsAPIError.notConfigured }
            let answer: Answer = switch subject {
            case .one(let id): .one(try await client.deletionPreview(ofWorkout: id))
            case .hidden: .hidden(try await client.hiddenWorkouts())
            }
            guard owner == generation else { return }
            if case .hidden(let counted) = answer { hidden = counted }
            stage = .question(answer)
        } catch PlayerDataRefusal.nothingThere {
            if owner == generation { isGone(subject) }
        } catch {
            guard owner == generation else { return }
            stage = .closed
            problem = DataDeletionStore.words(for: error)
        }
    }

    private func begin(_ subject: Subject, _ stage: Stage) -> Int {
        generation &+= 1
        (self.subject, self.stage, problem) = (subject, stage, nil)
        return generation
    }

    private func forget() {
        generation &+= 1
        (subject, stage, problem, hidden) = (nil, .closed, nil, nil)
    }
}
