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
}

enum SharedWatchEvent: Sendable { case heard(Data), lost }

@MainActor
final class AppleWatchCalling: WatchCalling {
    let sessions: AsyncStream<any SharedWatchSession>
    private let health = HKHealthStore()
    private let presence: () -> WatchPresence?

    /// Made as the app starts: iOS may have started it unseen, only to hand a session over.
    init(presence: @escaping () -> WatchPresence?) {
        self.presence = presence
        let (sessions, voice) = AsyncStream.makeStream(of: (any SharedWatchSession).self)
        self.sessions = sessions
        health.workoutSessionMirroringStartHandler = {
            BesideTrial.say("Apple hands over a mirrored session, state \($0.state.rawValue)")
            voice.yield(MirroredWatchSession($0))
        }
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
    func send(_ data: Data) async throws {
        let began = Date()
        do {
            try await session.sendToRemoteWorkoutSession(data: data)
            if Date().timeIntervalSince(began) > 1 { BesideTrial.say("Q2 a message took \(BesideTrial.seconds(since: began)) to go") }
        } catch {
            BesideTrial.say("Q2 a message did not go, after \(BesideTrial.seconds(since: began)): \(BesideTrial.name(error))")
            throw error
        }
    }
    func end() { session.end() }
}

extension MirroredWatchSession: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        BesideTrial.say("the mirrored session went from \(fromState.rawValue) to \(toState.rawValue)")
        if toState == .ended { voice.yield(.lost) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        BesideTrial.say("the mirrored session failed: \(BesideTrial.name(error))")
        voice.yield(.lost)
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        for message in data { voice.yield(.heard(message)) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: (any Error)?) {
        BesideTrial.say("Q2 Apple says the Watch is disconnected: \(error.map(BesideTrial.name) ?? "no error")")
        voice.yield(.lost)
    }
}
