import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A treadmill run that no machine measures, with the steps of an iPhone that is not there.
@Suite("A treadmill run by the iPhone's steps")
@MainActor
struct StepDistanceSourceTests {
    nonisolated private static let start = Date(timeIntervalSince1970: 1_798_394_400)
    private static let treadmill = WorkoutRecordingKind(activity: .running, isIndoor: true)

    /// Apple goes on counting whether the app hears of it or not.
    @MainActor private final class Steps: StepCounting {
        /// When each metre was gone.
        var gone: [Date] = []
        private(set) var isTelling = false
        private var hear: (@MainActor (Double) -> Void)?, since = Date.distantPast

        func begin(from date: Date, _ hear: @escaping @MainActor (Double) -> Void) { (self.hear, since, isTelling) = (hear, date, true) }
        func end() { (hear, isTelling) = (nil, false) }
        func metres(from: Date, to: Date) async -> Double? { Double(gone.count { $0 > from && $0 <= to }) }
        func tell(at now: Date) async { if let metres = await metres(from: since, to: now) { hear?(metres) } }
    }

    @MainActor private final class Gym {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "steps-\(UUID().uuidString)")!
        let steps = Steps()
        var now = StepDistanceSourceTests.start
        private(set) var source: StepDistanceSource?

        func open() -> LiveRun {
            let script = ScriptedRun()
            return LiveRun(.init(
                client: { nil }, scope: { "one" }, now: { self.now }, defaults: defaults, files: LiveWorkoutFiles(directory: folder), recorder: script.recorder,
                distance: { _, _ in
                    let source = StepDistanceSource(steps: self.steps, now: { self.now })
                    self.source = source
                    return source
                }, heart: { script.heart }, recorded: RecordedRuns(defaults: defaults), followsTime: false))
        }

        func settle() async { for _ in 0..<50 { await Task.yield() } }

        /// At 3 m a second. `isAwake` is off with the iPhone locked in a pocket, and `isCarried` with it on the treadmill's shelf.
        func go(_ run: LiveRun, for seconds: Int, isAwake: Bool = true, isCarried: Bool = true) async {
            for second in 1...seconds {
                now = now.addingTimeInterval(1)
                if isCarried { gone(3) }
                guard isAwake else { continue }
                await steps.tell(at: now)
                if second.isMultiple(of: 5) { await source?.look() }
                await settle()
                run.tick()
            }
        }
        private func gone(_ metres: Int) { steps.gone += Array(repeating: now, count: metres) }
    }

    private func start(_ gym: Gym) async -> LiveRun {
        let run = gym.open()
        #expect(await run.start(Self.treadmill, target: .metres(1_000), against: .justAhead(kit: .running)))
        return run
    }

    @Test("The steps are the distance and are raced, and what was gone behind a locked screen is there as it is unlocked")
    func followsTheSteps() async throws {
        let gym = Gym(), run = await start(gym)
        await gym.go(run, for: 60)
        let body = try #require(run.body)
        #expect(body.distanceSource == .steps && body.metres == 180 && body.track.count == 6 && body.race?.race.ghost != nil)
        await gym.go(run, for: 600, isAwake: false)
        #expect(run.body?.metres == 180)
        // It has stopped, so no step tells of the others. The first look does.
        await gym.source?.look()
        await gym.settle()
        #expect(run.signal == .good && run.body?.metres == 1_980)
        await run.discard()
    }

    @Test("Steps in a pause are no part of it, and the last before it are, however late they are told")
    func pauses() async {
        let gym = Gym(), run = await start(gym)
        await gym.go(run, for: 20)
        await gym.go(run, for: 2, isAwake: false)
        run.pause()
        await gym.settle()
        #expect(!gym.steps.isTelling)
        await gym.go(run, for: 30)
        run.resume()
        await gym.go(run, for: 10)
        #expect(run.body?.metres == 96)
        await run.discard()
    }

    @Test("Standing still says so after 15 seconds, and one that counts nothing goes on without a distance and is typed")
    func standsStill() async {
        let gym = Gym(), run = await start(gym)
        await gym.go(run, for: 20)
        await gym.go(run, for: 16, isCarried: false)
        #expect(run.signal == .lost && run.body?.metres == 60)
        await gym.go(run, for: 5)
        #expect(run.signal == .good)
        await run.discard()

        let shelf = Gym(), typed = await start(shelf)
        await shelf.go(typed, for: 40, isCarried: false)
        #expect(typed.signal == .looking)
        await shelf.go(typed, for: 10, isCarried: false)
        #expect(typed.signal == .refused && typed.body?.metres == nil)
        await typed.finish()
        #expect(typed.asksHowFar && typed.body?.needsDistance == true)
        typed.type(metres: 1_000)
        #expect(typed.body?.canBeSaved == true && typed.body.map { RunSender.track($0, recordID: "one").distanceSource } == .typed)
        await typed.discard()
    }

    @Test("Closed part way and opened again, it has every step of the time between")
    func takenUpAgain() async throws {
        let gym = Gym(), run = await start(gym)
        await gym.go(run, for: 30)
        run.pause()
        run.resume()
        await gym.go(run, for: 200, isAwake: false)
        let again = gym.open()
        await again.load()
        await gym.go(again, for: 10)
        #expect(again.body?.metres == 720)
        await again.discard()
    }

    @Test("The finish has what the steps came to, the player may put it right, and an empty field has it back")
    func putRight() async throws {
        let gym = Gym(), run = await start(gym)
        await gym.go(run, for: 300)
        await run.finish()
        let body = try #require(run.body)
        #expect(run.asksHowFar && body.distance == 900 && body.canBeSaved)
        #expect(RunSender.track(body, recordID: "one").distanceSource == .steps)
        run.type(metres: 1_000)
        let right = try #require(run.body)
        #expect(run.asksHowFar && right.distance == 1_000 && right.asksHowFar)
        let sent = RunSender.track(right, recordID: "one")
        #expect(sent.distanceSource == .typed && sent.metres.isEmpty && sent.distanceMetres == 1_000)
        run.type(metres: 0)
        #expect(run.body?.distance == 900)
        run.type(metres: 1_000)
        run.keepGoing()
        await gym.go(run, for: 10)
        #expect(run.body?.distance == 930 && run.body?.isEstimate == true)
        await run.discard()
    }
}
