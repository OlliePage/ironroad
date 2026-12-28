import Foundation
@testable import Ironroad
import IronroadCore
import Testing

/// What a hold's screens say comes from the app's own scoring and the hold's
/// own clock. The clock's rules are `HoldClockTests`'.
@Suite("Hold ring in the app")
@MainActor
struct HoldRingTests {
    struct Drawn: Sendable, CustomTestStringConvertible {
        let board: TrainFixture.Board, left: Int, fill: Double, mark: Double?, xp: Double?
        var testDescription: String { board.rawValue }
        init(_ board: TrainFixture.Board, left: Int, fill: Double, mark: Double?, xp: Double?) {
            (self.board, self.left, self.fill, self.mark, self.xp) = (board, left, fill, mark, xp)
        }
    }

    @Test("Each board of a hold says what the board says", arguments: [
        Drawn(.holding, left: 17, fill: 28.0 / 45, mark: 40.0 / 45, xp: 496), Drawn(.padHolding, left: 17, fill: 28.0 / 45, mark: 40.0 / 45, xp: 496),
        Drawn(.holdLonger, left: 13, fill: 47.0 / 60, mark: 40.0 / 60, xp: 897), Drawn(.holdFirstTime, left: 18, fill: 0.4, mark: nil, xp: nil),
        Drawn(.holdNoPicture, left: 17, fill: 28.0 / 45, mark: 40.0 / 45, xp: 496), Drawn(.stretch, left: 17, fill: 28.0 / 45, mark: 40.0 / 45, xp: 80),
    ])
    func boards(_ drawn: Drawn) throws {
        let name = "hold-\(UUID().uuidString)", scene = try #require(TrainBoards.scene(for: drawn.board))
        let store = LiveWorkoutStore(.init(
            client: { nil }, scope: { "one" }, energy: { nil }, now: { TrainFixture.instant }, isReady: true, canLog: true,
            defaults: UserDefaults(suiteName: name)!,
            files: LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(name))))
        store.adopt(home: TrainFixture.home, opened: nil, workout: scene.workout, problem: nil)
        let workout = try #require(store.workout), hold = try #require(workout.hold)
        guard case .holding(let elapsed, let left, let fill) = hold.phase(at: TrainFixture.instant) else {
            Issue.record("It is not going on")
            return
        }
        #expect(left == drawn.left && abs(fill - drawn.fill) < 1e-6)
        let last = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).last(hold.row)?.durationSeconds
        #expect(HoldClock.mark(last: last, targetSeconds: hold.targetSeconds) == drawn.mark)
        let xp = store.holdXP(seconds: elapsed)
        #expect((xp == nil) == (drawn.xp == nil) && abs((xp ?? 0) - (drawn.xp ?? 0)) <= 2, "\(xp ?? -1)")
    }
}
