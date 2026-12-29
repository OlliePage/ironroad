import Foundation
import HealthKit
import IronroadCore

/// Records one workout with Apple Health on this device. Health refusing, or
/// losing it, never stops the workout: it says so in `state` and that is all.
@MainActor
protocol WorkoutRecorder: AnyObject {
    var state: WorkoutRecorderState { get }
    /// Never throws. `workoutID` is Ironroad's own, kept in Health as the external ID.
    /// From here the session is this workout's, however long Health takes to give it.
    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async
    func pause(at: Date)
    func resume(at: Date)
    /// Saves it, once: a workout Health already has from Ironroad under this ID
    /// is the answer. It also saves one whose session is gone, after a crash.
    /// Its session is let go of before Health is asked anything. Health can
    /// answer after the next workout has begun, and must leave that one alone.
    func finish(_ figures: RecordedFigures, at: Date) async -> WorkoutRecorderSave
    /// Ends this workout's session and leaves nothing in Health. Another's is left alone.
    func discard(workoutID: String) async
    /// Takes up a session Apple kept while this app was closed. False when there is none.
    func recover() async -> Bool
}

extension HKHealthStore {
    /// Asks for what a workout needs. The player may read the question for as long as they like. With an answer to all of it
    /// there is no question to read, and Health has this long and no longer.
    @MainActor
    func ask(toShare: Set<HKSampleType>, read: Set<HKObjectType>, within wait: Duration = .seconds(10)) async {
        let ask: @MainActor () async -> Void = { _ = try? await self.requestAuthorization(toShare: toShare, read: read) }
        if toShare.contains(where: { authorizationStatus(for: $0) == .notDetermined }) { return await ask() }
        _ = await RunSender.first(within: wait, ask)
    }
}

/// Something that measures how far this run has gone. Its metres are the total
/// since START, and never fall.
@MainActor
protocol RaceDistanceSource: AnyObject {
    var kind: ActivityDistanceSource { get }
    /// One stream for the life of the run. Ask for it before `start`.
    func readings() -> AsyncStream<DistanceReading>
    /// `metres` is 0 at START, and the total so far for a run taken up again,
    /// whose way while the app was closed counts too.
    func start(from metres: Double, at: Date) async
    /// Before `start`, for a run taken up again: when its distance was last read.
    func tookUp(from last: Date)
    func pause(at: Date)
    func resume(at: Date)
    func stop()

    /// How far, and for how long, the player had gone before START. Only a
    /// machine knows, and only the player can say that it was them.
    var beforeStart: MachineFigures? { get }
    /// What to keep with the run, so that it goes on after the app was closed.
    func keep() -> SavedMachine?
    /// What it would say now. For the press that ends the run, which must not
    /// wait for the next reading.
    var newest: DistanceReading? { get }
    /// A heart rate that comes with the distance, and strokes a minute.
    var beats: HeartRateReading? { get }
    var cadence: Double? { get }
    /// Tells of the effort too: a bike's watts and turns. Ask before `start`.
    func onEffort(_ hear: @escaping (MachineReading, Date) -> Void)

    /// The player pressed something, so whoever goes on is them (`MachineTurn`).
    func pressed(at: Date)
    /// Whoever goes on now may be somebody else.
    var isInDoubt: Bool { get }
    /// Metres that wait for the player's word. Nil when there is nothing to ask.
    var unclaimed: Double? { get }
    func settle(isOurs: Bool, at: Date)
}

extension RaceDistanceSource {
    func tookUp(from last: Date) {}
    var beforeStart: MachineFigures? { nil }
    func keep() -> SavedMachine? { nil }
    var newest: DistanceReading? { nil }
    var beats: HeartRateReading? { nil }
    var cadence: Double? { nil }
    func onEffort(_ hear: @escaping (MachineReading, Date) -> Void) {}
    func pressed(at: Date) {}
    var isInDoubt: Bool { false }
    var unclaimed: Double? { nil }
    func settle(isOurs: Bool, at: Date) {}
}

@MainActor
protocol HeartRateSource: AnyObject {
    func readings() -> AsyncStream<HeartRateReading>
}
