#if DEBUG
import Foundation
import HealthKit
import IronroadCore

/// `WatchCalling` without a mirrored session: Apple still opens the app on the
/// Watch, and the two then talk by `BesidePost`. If the trial says that a run
/// needs this, it goes into the real branch as it is.
@MainActor
final class MessagedWatchCalling: WatchCalling {
    let sessions: AsyncStream<any SharedWatchSession>
    private let voice: AsyncStream<any SharedWatchSession>.Continuation
    private let health = HKHealthStore()
    private let presence: () -> WatchPresence?
    private var current: MessagedWatchSession?

    init(presence: @escaping () -> WatchPresence?) {
        self.presence = presence
        (sessions, voice) = AsyncStream.makeStream(of: (any SharedWatchSession).self)
        Task { [weak self] in for await data in BesidePost.inbox.stream { self?.hear(data) } }
    }

    var hasWatch: Bool? { presence().map { $0.isPaired && $0.hasIronroad } }

    func open(_ kind: WorkoutRecordingKind?) async throws { try await health.startWatchApp(toHandle: WorkoutConfiguration.make(kind)) }

    private func hear(_ data: Data) {
        guard let (sort, words) = BesidePost.open(data) else { return }
        switch sort {
        case .here:
            current?.voice.yield(.lost)
            let session = MessagedWatchSession()
            current = session
            voice.yield(session)
        case .words: current?.voice.yield(.heard(words))
        case .end:
            current?.voice.yield(.lost)
            current = nil
        }
    }
}

@MainActor
final class MessagedWatchSession: SharedWatchSession {
    let events: AsyncStream<SharedWatchEvent>
    fileprivate let voice: AsyncStream<SharedWatchEvent>.Continuation

    init() { (events, voice) = AsyncStream.makeStream(of: SharedWatchEvent.self) }

    func send(_ data: Data) async throws {
        do { try await BesidePost.send(.words, data) } catch {
            BesideTrial.say("Q2 a message did not go: \(BesideTrial.name(error))")
            throw error
        }
    }

    func end() { Task { try? await BesidePost.send(.end) } }
}
#endif
