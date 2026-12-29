import Foundation
import HealthKit
import IronroadCore
import Observation

/// How it stands between a workout on this device and the Watch that may help with it.
enum BesideLinkState: Equatable, Sendable {
    /// No Watch, or one that did not answer. Every screen is as it is without one.
    case none
    case asking, helping
    /// It was helping and cannot be heard. It may come back by itself, or be asked again.
    case lost
}

/// The Watch as a workout on an iPhone or an iPad sees it: it is told how the
/// workout stands, and says what the heart does. Nothing here is ever waited
/// for: a caller that must go on starts each of these in a `Task`.
@MainActor
protocol BesideLink: HeartRateSource {
    var state: BesideLinkState { get }
    /// The last reading for this workout, however old. A screen shows `heart(at:)`.
    var latest: HeartRateReading? { get }
    /// A Watch is there to be asked. That it is charged, or on a wrist, nobody knows before it answers.
    var isReady: Bool { get }
    /// A workout is being set up, or no longer is.
    func prepare()
    func standDown()
    /// Has the Watch open Ironroad and help with this workout. Asking twice for the same one asks once.
    func ask(_ state: BesideState) async
    /// How it stands now. Only the newest goes, once a second at most.
    func send(_ state: BesideState) async
    /// Saved or discarded: the Watch may go.
    func end(_ state: BesideState) async
}

/// The other way between an iPhone and its Watch, beside Apple's shared workout session. The same messages go by it.
@MainActor
protocol BesideWire: AnyObject {
    /// Whoever listens last is the one that hears.
    func listen(_ heard: @escaping @MainActor (Data) -> Void)
    /// Throws when it was not taken at the other end.
    func tell(_ data: Data) async throws
}

extension BesideLink {
    var isReady: Bool { false }
    func prepare() {}
    func standDown() {}
    /// The heart as it is now, by when the reading was taken and not by when it came.
    func heart(at now: Date) -> HeartRateReading? { latest.flatMap { $0.isFresh(at: now) ? $0 : nil } }
}

/// What a workout is to Apple, on whichever device it is asked of. Nil is a lift.
enum WorkoutConfiguration {
    static func make(_ kind: WorkoutRecordingKind?) -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = switch kind?.activity {
        case .walking: .walking
        case .rowing: .rowing
        case .cycling: .cycling
        case nil: .traditionalStrengthTraining
        default: .running
        }
        configuration.locationType = kind?.isIndoor == false ? .outdoor : .indoor
        return configuration
    }

    /// One this app does not know is helped with as a lift: the heart and the time are the same.
    static func kind(_ configuration: HKWorkoutConfiguration) -> WorkoutRecordingKind? {
        let isIndoor = configuration.locationType != .outdoor
        return switch configuration.activityType {
        case .running: WorkoutRecordingKind(activity: .running, isIndoor: isIndoor)
        case .walking: WorkoutRecordingKind(activity: .walking, isIndoor: isIndoor)
        case .rowing: WorkoutRecordingKind(activity: .rowing, isIndoor: true)
        case .cycling: WorkoutRecordingKind(activity: .cycling, isIndoor: isIndoor)
        default: nil
        }
    }
}

#if DEBUG
/// A Watch that says what it is told to, for tests and for photographs.
@MainActor @Observable
final class ScriptedBesideLink: BesideLink {
    var state: BesideLinkState
    var isReady = false
    private(set) var latest: HeartRateReading?
    /// What it answers when it is asked.
    var answer = BesideLinkState.helping
    /// `end` never comes back.
    var hangs = false
    @ObservationIgnored private(set) var asked: [BesideState] = []
    @ObservationIgnored private(set) var sent: [BesideState] = []
    @ObservationIgnored private(set) var ended: [BesideState] = []
    @ObservationIgnored private var voice: AsyncStream<HeartRateReading>.Continuation?

    init(_ state: BesideLinkState = .none) { self.state = state }

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        return stream
    }

    func ask(_ state: BesideState) async {
        asked.append(state)
        self.state = answer
    }

    func send(_ state: BesideState) async { sent.append(state) }

    func end(_ state: BesideState) async {
        ended.append(state)
        while hangs, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        (self.state, latest) = (.none, nil)
    }

    func say(_ beats: Double, at: Date) {
        let reading = HeartRateReading(beats: beats, at: at)
        latest = reading
        voice?.yield(reading)
    }
}
#endif
