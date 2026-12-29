import Foundation
import HealthKit
import IronroadCore

/// Apple's part of `PhoneBesideLink`. A run may need another way to the Watch
/// than this one, if the iPhone cannot hold a session of its own beside it.
@MainActor
protocol WatchCalling: AnyObject {
    /// Whether a Watch with Ironroad is paired. Nil while nobody knows.
    var hasWatch: Bool? { get }
    /// Every session that a Watch shows to this iPhone, asked for or not.
    var sessions: AsyncStream<any SharedWatchSession> { get }
    /// Opens Ironroad on the Watch, to help with this. Nil is a lift.
    func open(_ kind: WorkoutRecordingKind?) async throws
}

/// A session on the Watch, as this iPhone has it.
@MainActor
protocol SharedWatchSession: AnyObject {
    var events: AsyncStream<SharedWatchEvent> { get }
    func send(_ data: Data) async throws
    /// Ends it on the Watch as well.
    func end()
    /// Not Apple's, but the other way (`BesideWire`). The Watch asks for it when it hears nothing by the first.
    var isOtherWay: Bool { get }
}

extension SharedWatchSession {
    var isOtherWay: Bool { false }
}

enum SharedWatchEvent: Sendable { case heard(Data), lost }

@MainActor
final class AppleWatchCalling: WatchCalling {
    let sessions: AsyncStream<any SharedWatchSession>
    private let health = HKHealthStore()
    private let presence: () -> WatchPresence?
    private let voice: AsyncStream<any SharedWatchSession>.Continuation
    private weak var wire: (any BesideWire)?
    private var wired: WiredWatchSession?

    /// Made as the app starts: iOS may have started it unseen, only to hand a session over.
    init(wire: (any BesideWire)? = nil, presence: @escaping () -> WatchPresence?) {
        self.presence = presence
        let (sessions, voice) = AsyncStream.makeStream(of: (any SharedWatchSession).self)
        (self.sessions, self.voice, self.wire) = (sessions, voice, wire)
        health.workoutSessionMirroringStartHandler = { voice.yield(MirroredWatchSession($0)) }
        wire?.listen { [weak self] in self?.hear($0) }
    }

    /// A Watch that hears nothing says so. One that was helping when this app was closed only sends its heart.
    private func hear(_ data: Data) {
        guard let wire else { return }
        if data == BesideState.hello || wired == nil {
            let session = WiredWatchSession(wire)
            wired = session
            voice.yield(session)
        }
        if data != BesideState.hello { wired?.heard(data) }
    }

    var hasWatch: Bool? { presence().map { $0.isPaired && $0.hasIronroad } }

    func open(_ kind: WorkoutRecordingKind?) async throws {
        try await health.startWatchApp(toHandle: WorkoutConfiguration.make(kind))
    }
}

/// Bound to no actor, because Apple hands it over, and speaks to it, on queues of its own.
final class MirroredWatchSession: NSObject, Sendable {
    let events: AsyncStream<SharedWatchEvent>
    private let voice: AsyncStream<SharedWatchEvent>.Continuation
    private let session: HKWorkoutSession

    init(_ session: HKWorkoutSession) {
        let (events, voice) = AsyncStream.makeStream(of: SharedWatchEvent.self)
        self.events = events
        self.voice = voice
        self.session = session
        super.init()
        // At once, or what the Watch says first is said to nobody.
        session.delegate = self
    }
}

extension MirroredWatchSession: SharedWatchSession {
    func send(_ data: Data) async throws { try await session.sendToRemoteWorkoutSession(data: data) }
    func end() { session.end() }
}

extension MirroredWatchSession: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .ended { voice.yield(.lost) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) { voice.yield(.lost) }

    func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        for message in data { voice.yield(.heard(message)) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: (any Error)?) { voice.yield(.lost) }
}

/// The Watch by the other way. It is never said to be lost: a message that does not go is what tells.
@MainActor
final class WiredWatchSession: SharedWatchSession {
    let events: AsyncStream<SharedWatchEvent>
    let isOtherWay = true
    private let voice: AsyncStream<SharedWatchEvent>.Continuation
    private let wire: any BesideWire

    init(_ wire: any BesideWire) {
        (events, voice) = AsyncStream.makeStream(of: SharedWatchEvent.self)
        self.wire = wire
    }

    func heard(_ data: Data) { voice.yield(.heard(data)) }
    func send(_ data: Data) async throws { try await wire.tell(data) }
    /// Apple's session is the Watch's own, which it ends when it is told, or after hearing nothing for a while.
    func end() {}
}
