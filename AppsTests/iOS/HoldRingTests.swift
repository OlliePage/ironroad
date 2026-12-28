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
        store.adopt(home: TrainFixture.home, routine: nil, workout: scene.workout, problem: nil)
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

    @Test("A picture's drawn pixels each cover a whole number of the screen's, on iPhone and iPad", arguments: [
        // What the figure in the ring, the lists, the cards and the bar are given.
        (2, [256, 64, 72, 108]), (3, [192, 60, 58, 54, 48, 42, 40]),
    ] as [(CGFloat, [CGFloat])])
    func wholePixels(displayScale: CGFloat, rooms: [CGFloat]) {
        for room in rooms {
            let side = WholePixelImage.side(within: room, grid: 64, displayScale: displayScale), times = side * displayScale / 64
            #expect(abs(times - times.rounded()) < 1e-6 && times >= 1, "\(room)")
            #expect(side <= room * 1.2 && side >= room * 0.8, "\(room)")
        }
        // The plain icon stands inside its row on an iPad's list.
        #expect(WholePixelImage.side(within: 64, grid: 50, displayScale: 2, most: 1.1) == 50)
    }

    @Test("A picture in a box with a border never crosses it, at any width the card gives it", arguments: [(CGFloat(3), true), (2, false)])
    func insideItsBox(displayScale: CGFloat, isPhone: Bool) {
        let sizes = isPhone ? TrainSizes.phone : .pad
        // Five share the card, so a narrow window makes each box smaller than its board.
        for box in stride(from: sizes.picture, through: sizes.picture * 0.6, by: -1) {
            let room = box - 2 * sizes.pictureInset
            for grid in [CGFloat(64), 50] {
                let side = WholePixelImage.side(within: room, grid: grid, displayScale: displayScale, most: WholePixelImage.inside)
                #expect(side <= room && side >= room * 0.6, "\(grid) in \(box)")
            }
        }
    }

    /// The room each is given, and the largest whole-pixel size that stays in it.
    @Test("Beside a name a picture is a size down: an iPad's exercise cards, the workouts that count, the swap cards", arguments: [
        (112, 2, 96), (54, 3, 128.0 / 3), (76, 3, 64), (76, 2, 64),
    ] as [(CGFloat, CGFloat, CGFloat)])
    func besideAName(room: CGFloat, displayScale: CGFloat, side: CGFloat) {
        #expect(abs(WholePixelImage.side(within: room, grid: 64, displayScale: displayScale, most: WholePixelImage.inside) - side) < 1e-6)
    }
}
