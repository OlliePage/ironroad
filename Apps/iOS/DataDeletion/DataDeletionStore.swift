import Combine
import Foundation
import IronroadCore

/// Asks what a deletion would take, and deletes exactly that once the player
/// has said yes. One question at a time.
@MainActor
final class DataDeletionStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any PlayerDataAPI)?

    enum Stage: Equatable {
        case closed, asking
        case question(PlayerDataDeletionPayload)
        case deleting
        case done(PlayerDataDeletionPayload)
    }

    /// What `stage` and `problem` are about.
    @Published private(set) var target: PlayerDataTarget?
    @Published private(set) var stage = Stage.closed
    @Published private(set) var problem: String?
    @Published private(set) var weighIns: [WeighInsPayload.WeighIn] = []

    private let clientProvider: ClientProvider
    /// Counts every question and change of account, so an answer that has been
    /// overtaken is dropped.
    private var generation = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, clientProvider: ClientProvider? = nil) {
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return SkillsAPIClient(baseURL: connection.url, readKey: connection.key,
                                   appWriteKey: settings.writeConfiguration?.key)
        }
        // One player's question must never be answered for another.
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in self?.forget() }
    }

    var isBusy: Bool { stage == .asking || stage == .deleting }

    func loadWeighIns() async {
        guard let client = clientProvider() else { return }
        let owner = generation
        guard let answer = try? await client.weighIns(), owner == generation else { return }
        weighIns = answer.weighIns
    }

    func ask(_ target: PlayerDataTarget) async {
        guard !isBusy else { return }
        await ask(target, because: nil)
    }

    func keep() {
        guard !isBusy else { return }
        generation &+= 1
        (target, stage, problem) = (nil, .closed, nil)
    }

    /// True once the server has deleted what the question named.
    @discardableResult
    func delete() async -> Bool {
        guard case .question(let asked) = stage, let target else { return false }
        let owner = begin(target, .deleting)
        do {
            guard let client = clientProvider() else { throw SkillsAPIError.notConfigured }
            let deleted = try await client.delete(target, stamp: asked.stamp)
            guard owner == generation else { return true }
            stage = .done(deleted)
            if case .weighIn(let id) = target { weighIns.removeAll { $0.readingID == id } }
            if target == .all(.weight) { weighIns = [] }
            return true
        } catch PlayerDataRefusal.changedSinceAsked {
            guard owner == generation else { return false }
            stage = .closed
            await ask(target, because: DataDeletionCopy.refused(.changedSinceAsked))
        } catch {
            guard owner == generation else { return false }
            stage = .closed
            problem = Self.mayHaveGone(error) ? DataDeletionCopy.noAnswer : Self.words(for: error)
        }
        return false
    }

    private func ask(_ target: PlayerDataTarget, because reason: String?) async {
        let owner = begin(target, .asking)
        problem = reason
        do {
            guard let client = clientProvider() else { throw SkillsAPIError.notConfigured }
            let answer = try await client.deletionPreview(of: target)
            guard owner == generation else { return }
            stage = .question(answer)
        } catch {
            guard owner == generation else { return }
            stage = .closed
            problem = Self.words(for: error)
        }
    }

    private func begin(_ target: PlayerDataTarget, _ stage: Stage) -> Int {
        generation &+= 1
        (self.target, self.stage, problem) = (target, stage, nil)
        return generation
    }

    private func forget() {
        generation &+= 1
        (target, stage, problem, weighIns) = (nil, .closed, nil, [])
    }

    /// The request may have reached the server, and only its answer been lost.
    private static func mayHaveGone(_ error: any Error) -> Bool {
        switch error as? SkillsAPIError {
        case .transport, .malformedResponse: true
        case .server(let status): status == 502 || status == 504
        default: false
        }
    }

    private static func words(for error: any Error) -> String {
        if let refusal = error as? PlayerDataRefusal { return DataDeletionCopy.refused(refusal) }
        return switch error as? SkillsAPIError {
        case .transport: DataDeletionCopy.noSignal
        case .notConfigured, .writeNotConfigured, .unauthorised: ConnectionCopy.needsFullAccess(to: DataDeletionCopy.toDelete)
        default: DataDeletionCopy.failed
        }
    }
}
