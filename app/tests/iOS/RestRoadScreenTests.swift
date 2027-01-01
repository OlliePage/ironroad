import Foundation
@testable import Ironroad
import IronroadCore
import SwiftUI
import Testing

/// The road between two sets, in the app itself. When it shows is
/// `RestRoadTests`'; here is what the app makes of that, and that nothing is
/// cut from it in a window of any width.
@Suite("Rest road in the app", .serialized)
@MainActor
struct RestRoadScreenTests {
    @Test("What lies on the road is whole, and the painting fills the view", arguments: [
        CGSize(width: 402, height: 600), CGSize(width: 1_194, height: 834), CGSize(width: 834, height: 1_194), CGSize(width: 744, height: 1_133),
        CGSize(width: 834, height: 834), CGSize(width: 507, height: 570), CGSize(width: 640, height: 570), CGSize(width: 402, height: 300),
    ])
    func fits(size: CGSize) {
        for displayScale in [CGFloat(2), 3] {
            let layout = RestRoadLayout.make(size: size, displayScale: displayScale), view = CGRect(origin: .zero, size: size)
            // The painting and what carries its edge on, side by side with nothing between them.
            let painted = [layout.frame(of: CGRect(origin: .zero, size: layout.painting.size)).intersection(view)] + layout.carriedOn(over: size).map(\.seen)
            #expect(abs(painted.reduce(0) { $0 + $1.width * $1.height } - size.width * size.height) < 1)
            let heavy = PlateRule.load(303.75).eachSide
            for piece in [LiftKit.barbell, .dumbbells, .stretching].flatMap({ layout.painting.pieces($0, plates: heavy) }) {
                #expect(view.contains(layout.frame(of: piece.frame)), "\(piece.name) at \(displayScale)")
            }
        }
    }

    /// What each device's road comes to, worked out by hand: how many of the screen's pixels one of the painting's covers, how
    /// many the painting is short of the view, how large the figure stands in points and where the milestone begins.
    struct Device: CustomTestStringConvertible, Sendable {
        let name: String, size: CGSize, displayScale: CGFloat
        let pixels: CGFloat, short: CGSize, figure: CGSize, stone: CGFloat
        /// The −15 button and the arrow under it (`PadTrainRest`), between which the sun shows by day. Nil where no drawing has it so.
        var sun: ClosedRange<CGFloat>?
        var testDescription: String { name }
    }

    @Test("Every device has the road at the nearest whole size, with the milestone and the sun as drawn", arguments: [
        Device(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 600), displayScale: 3,
               pixels: 6, short: .zero, figure: CGSize(width: 92, height: 168), stone: 14),
        Device(name: "iPad Pro 11-inch on its side", size: CGSize(width: 1_210, height: 834), displayScale: 2,
               pixels: 6, short: CGSize(width: 32, height: 0), figure: CGSize(width: 186, height: 339), stone: 30, sun: 223...246),
        Device(name: "iPad Pro 11-inch upright", size: CGSize(width: 834, height: 1_210), displayScale: 2,
               pixels: 8, short: CGSize(width: 60, height: 20), figure: CGSize(width: 184, height: 336), stone: 28),
        Device(name: "the boards' iPad on its side", size: CGSize(width: 1_194, height: 834), displayScale: 2,
               pixels: 6, short: .zero, figure: CGSize(width: 186, height: 339), stone: 30, sun: 223...246),
        Device(name: "iPad mini on its side", size: CGSize(width: 1_133, height: 744), displayScale: 2,
               pixels: 6, short: .zero, figure: CGSize(width: 186, height: 339), stone: 12),
        // The painting is a little too narrow here for the milestone and the figure both, and the figure comes first.
        Device(name: "iPad mini upright", size: CGSize(width: 744, height: 1_133), displayScale: 2,
               pixels: 8, short: .zero, figure: CGSize(width: 184, height: 336), stone: -12),
        Device(name: "an iPad's narrow window", size: CGSize(width: 507, height: 576), displayScale: 2,
               pixels: 5, short: CGSize(width: 9, height: 0), figure: CGSize(width: 115, height: 210), stone: 17.5),
    ])
    func devices(_ device: Device) throws {
        let layout = RestRoadLayout.make(size: device.size, displayScale: device.displayScale), isWide = layout.painting == .wide
        #expect(abs(layout.scale * device.displayScale - device.pixels) < 0.001)
        let painting = layout.frame(of: CGRect(origin: .zero, size: layout.painting.size))
        #expect(abs(max(0, device.size.width - painting.maxX) * device.displayScale - device.short.width) < 0.01)
        #expect(abs(max(0, painting.minY) * device.displayScale - device.short.height) < 0.01)
        #expect(abs(painting.maxY - device.size.height) < 0.01)
        let figure = layout.frame(of: try #require(layout.painting.pieces(.stretching, plates: []).first).frame)
        #expect(abs(figure.width - device.figure.width) < 0.5 && abs(figure.height - device.figure.height) < 0.5)
        // As they are painted.
        let stone = layout.frame(of: isWide ? CGRect(x: 10, y: 143, width: 75, height: 107) : CGRect(x: 7, y: 162, width: 35, height: 53))
        #expect(abs(stone.minX - device.stone) < 0.01)
        if let gap = device.sun { #expect(gap.contains(layout.frame(of: CGRect(x: 41, y: 67, width: 25, height: 25)).midY)) }
    }

    @Test("The bar on the road has the plates of the next set, each end the other's mirror, and a heavy one's stay on it")
    func plates() {
        let drawn = RestRoadLayout.Painting.tall.pieces(.barbell, plates: PlateRule.load(82.5).eachSide)
        #expect(drawn.map(\.name) == ["Sitting", "Barbell", "Plate20", "Plate20", "Plate10", "Plate10", "Plate125", "Plate125"])
        // Where the board has them, on its left end and its right.
        #expect(drawn[2...].map(\.frame.minX) == [56, 160, 50, 167, 44, 175])
        #expect(RestRoadLayout.Painting.tall.pieces(.barbell, plates: PlateRule.load(20).eachSide).count == 2)
        for painting in [RestRoadLayout.Painting.tall, .wide] {
            let pieces = painting.pieces(.barbell, plates: PlateRule.load(303.75).eachSide), bar = pieces[1].frame
            #expect(pieces[2...].allSatisfy { bar.contains($0.frame) })
            // The two ends keep apart.
            #expect(pieces[2].frame.maxX + 20 < pieces[3].frame.minX)
        }
    }

    @Test("Only a complete fit replaces the existing traveller")
    func portraits() {
        let items: [(WornSlot, ItemID)] = [(.body, "plate_cuirass"), (.legs, "leather_leggings"), (.feet, "wooden_heeled_boots")]
        for bits in 0..<8 {
            var worn: [WornSlot: ItemID] = [:]
            for (index, pair) in items.enumerated() where bits & (1 << index) != 0 { worn[pair.0] = pair.1 }
            let actor = OwnBody(levels: [.chest: 55], worn: worn)
            #expect(RestPortrait(actor, wide: false, standing: false, light: 0.36) != nil)
            let stretch = RestPortrait(actor, wide: true, standing: true, light: 1)
            #expect((stretch != nil) == (bits == 0))
            worn[.head] = "plate_helm"
            #expect(RestPortrait(OwnBody(levels: [:], worn: worn), wide: true, standing: false, light: 1) == nil)
        }
    }

    @Test("Training changes the muscle in the resting pose, leaving the face, feet and other limbs alone")
    func paintedGrowth() throws {
        let kit: [WornSlot: ItemID] = [.body: "plate_cuirass", .legs: "leather_leggings", .feet: "wooden_heeled_boots"]
        let poses: [(Bool, [WornSlot: ItemID])] = [(true, [:]), (false, [:]), (false, kit)]
        for (standing, worn) in poses {
            let size = standing ? CGSize(width: 248, height: 397) : CGSize(width: 272, height: 362)
            func draw(_ levels: [Skill: Int]) throws -> CGImage {
                let actor = OwnBody(levels: levels, worn: worn)
                let portrait = try #require(RestPortrait(actor, wide: standing, standing: standing, light: 1))
                let renderer = ImageRenderer(content: portrait.frame(width: size.width, height: size.height))
                return try #require(renderer.cgImage)
            }
            func pixels(_ picture: CGImage, y: Int, rows: Int) throws -> Data {
                let crop = try #require(picture.cropping(to: CGRect(x: 0, y: CGFloat(y), width: size.width, height: CGFloat(rows))))
                return try #require(UIImage(cgImage: crop).pngData())
            }
            let start = try draw([:]), arms = try draw([.biceps: 51]), legs = try draw([.calves: 51])
            let upper = standing ? 74 : 109, lower = standing ? 289 : 240
            #expect(try pixels(start, y: upper, rows: 50) != pixels(arms, y: upper, rows: 50))
            #expect(try pixels(start, y: upper, rows: 50) == pixels(legs, y: upper, rows: 50))
            #expect(try pixels(start, y: lower, rows: 40) != pixels(legs, y: lower, rows: 40))
            #expect(try pixels(start, y: lower, rows: 40) == pixels(arms, y: lower, rows: 40))
            let strong = try draw(Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) }))
            #expect(try pixels(strong, y: 0, rows: 46) == pixels(start, y: 0, rows: 46))
            #expect(try pixels(strong, y: Int(size.height) - 48, rows: 48) == pixels(start, y: Int(size.height) - 48, rows: 48))
        }
    }

    @Test("The painted iron keeps the next set's plates on each sleeve")
    func paintedIron() {
        #expect(RestIron.paint != nil)
        for weight in [20, 22.5, 82.5, 105, 180, 303.75] {
            let load = PlateRule.load(weight).eachSide
            let discs = RestIron.sleeve(load)
            #expect(discs.count == load.count)
            #expect(discs.allSatisfy { $0.x + $0.width / 2 <= 72 })
            for (inside, outside) in zip(discs, discs.dropFirst()) {
                #expect(inside.x < outside.x && inside.height >= outside.height)
            }
        }
    }

    /// A workout whose clock the test moves, with a set just logged.
    @MainActor private struct Rested {
        let store: LiveWorkoutStore, place = TrainPlace(), clock: Clock
        final class Clock { var now = Date(timeIntervalSince1970: 1_798_394_640) }

        func follow(_ seconds: TimeInterval, isPad: Bool = false) {
            clock.now.addTimeInterval(seconds)
            if let workout = store.workout { place.followRest(workout, now: clock.now, isPad: isPad) }
        }

        var showsRoad: Bool { store.workout.map(place.showsRoad) ?? false }
    }

    private static func rested() -> Rested {
        let clock = Rested.Clock(), name = "road-\(UUID().uuidString)"
        let files = LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(name))
        let store = LiveWorkoutStore(.init(client: { nil }, scope: { "one" }, energy: { nil }, now: { clock.now }, isReady: true, canLog: true,
                                           defaults: UserDefaults(suiteName: name)!, files: files))
        store.adopt(home: TrainFixture.home, routine: nil, workout: LiveWorkout(TrainBoards.pushA, id: UUID(), at: clock.now), problem: nil)
        store.log(.repetitions(8))
        return Rested(store: store, clock: clock)
    }

    @Test("A set logged from the road shows the sets, and its own rest opens the road again")
    func nextSetFromTheRoad() {
        let rested = Self.rested()
        rested.follow(1)
        #expect(!rested.showsRoad)
        rested.follow(1.1)
        #expect(rested.showsRoad)
        rested.store.log(.repetitions(5))
        // At once, and not only when the rule is next asked.
        #expect(!rested.showsRoad)
        rested.follow(1)
        #expect(!rested.showsRoad)
        rested.follow(1.1)
        #expect(rested.showsRoad)
    }

    @Test("Left while the clock runs, the sets stay through the next rest, until the clock is tapped")
    func leftForTheSets() {
        let rested = Self.rested()
        rested.follow(2.1)
        rested.place.leaveRoad(rested.store)
        rested.follow(10)
        #expect(!rested.showsRoad)
        rested.store.log(.repetitions(5))
        rested.follow(5)
        #expect(!rested.showsRoad)
        rested.place.openRoad(rested.store, isPad: false)
        rested.follow(1)
        #expect(rested.showsRoad)
        rested.store.log(.repetitions(8))
        rested.follow(2.1)
        #expect(rested.showsRoad)
    }

    @Test("An exercise opened again stays as its rest ends, and the clock's road takes the player back")
    func openedAgain() throws {
        let rested = Self.rested(), store = rested.store, bench = try #require(store.workout?.blocks.first?.id)
        while store.workout?.current?.block == bench { store.log(.repetitions(8)) }
        store.change { $0.bringForward(bench) }
        store.moveRest(by: -600)
        #expect(store.workout?.reopened?.block == bench && store.workout?.rest != nil)
        rested.place.openRoad(store, isPad: false)
        #expect(rested.showsRoad && store.workout?.reopened == nil && store.workout?.current?.block == store.workout?.blocks[1].id)
    }

    @Test("On an iPad the sets come back by themselves after Ready, and the next rest has its road")
    func readyOnAnIPad() {
        let rested = Self.rested()
        rested.follow(2.1, isPad: true)
        rested.store.moveRest(by: -600)
        rested.follow(1, isPad: true)
        #expect(rested.showsRoad)
        rested.follow(1.1, isPad: true)
        #expect(!rested.showsRoad)
        rested.store.log(.repetitions(5))
        rested.follow(2.1, isPad: true)
        #expect(rested.showsRoad)
    }

    /// The words that cannot be read on the road, and what was read last. The
    /// reader loses a word or two in a hundred, and others at another size of
    /// picture, so each has to be read whole at one size or another.
    private static func unread(_ words: [String], on shell: TrainShellTests.Shell) async throws -> (words: [String], read: String) {
        let clock = ContinuousClock(), deadline = clock.now.advanced(by: .seconds(10))
        while !shell.place.train.isRoadOpen, clock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        // The sets are under the road until it has faded in, and have some of its words.
        try await Task.sleep(for: .seconds(TrainPlace.roadFadeTime + 0.3))
        // It closes some gaps of the house font: "2of 3".
        var left: [String] = words.map { $0.replacingOccurrences(of: " ", with: "") }, read = ""
        for scale in PageReading.scales where !left.isEmpty {
            read = try PageReading(shell.host.window, scale: scale).text.lowercased().filter { !$0.isWhitespace }
            left.removeAll { read.contains($0) }
            if !left.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        }
        return (left, read)
    }

    @Test("The road opens by itself, and the longest words on it are whole in any window",
          .notBeforeARelease("reads the longest words in five sizes of window"), arguments: [402, 507, 744, 834, 1_194])
    func words(width: Int) async throws {
        let shell = try await TrainShellTests.shell(width: CGFloat(width), page: .train,
                                                    workout: try #require(TrainBoards.scene(for: .restNoPicture)).workout, still: TrainFixture.instant)
        defer { shell.host.close() }
        shell.host.window.frame = CGRect(x: 0, y: 0, width: width, height: [402: 874, 744: 1_133, 834: 1_194][width] ?? 834)
        shell.place.train.isWorkoutOpen = true
        let words = ["low incline", "dumbbell", "press", "neutral grip", "set 2 of 3", "your note", "elbows in", "way down"]
        let unread = try await Self.unread(words + (width < 700 ? ["28 in", "each hand", "7,939 xp"] : ["28 kg"]), on: shell)
        #expect(shell.place.train.isRoadOpen)
        #expect(unread.words.isEmpty, "\(width): \(unread.words) in \(unread.read)")
        try Self.photograph(shell, "road-\(width)")
    }

    /// 137.5 kg takes six plates a side, more than one line of the corner holds.
    @Test("A long row of plates is whole beside its weight",
          .notBeforeARelease("a rare size: more plates than most bars hold"))
    func longRow() async throws {
        var workout = try #require(TrainBoards.scene(for: .restFirstSet)).workout
        workout.setWeight(137.5, try #require(workout.current))
        let shell = try await TrainShellTests.shell(width: 402, page: .train, workout: workout, still: TrainFixture.instant)
        defer { shell.host.close() }
        shell.host.window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        shell.place.train.isWorkoutOpen = true
        let unread = try await Self.unread(["137.5 kg", "20+20+10", "5+2.5+1.25", "each side"], on: shell)
        #expect(unread.words.isEmpty, "\(unread.words) in \(unread.read)")
        try Self.photograph(shell, "road-plates")
        // `simctl` cannot make a window narrow, so this is that board's photograph.
        shell.store.asDrawn = TrainBoards.drawn
        shell.store.adopt(home: TrainFixture.home, routine: nil, workout: try #require(TrainBoards.scene(for: .padRestNarrow)).workout, problem: nil)
        shell.host.window.frame = CGRect(x: 0, y: 0, width: 507, height: 834)
        // An iPad has less at its edges than the iPhone this runs on.
        shell.host.window.rootViewController?.additionalSafeAreaInsets = UIEdgeInsets(top: -38, left: 0, bottom: -14, right: 0)
        try await Task.sleep(for: .seconds(1.6))
        try Self.photograph(shell, "PadRestNarrow")
    }

    /// The boards of a run at this size. `simctl` cannot make a window narrow, so these are their photographs too.
    @Test("A run in an iPad's narrow window has its clock, its zones and both buttons whole",
          .notBeforeARelease("a rare size: an iPad's narrow window"), arguments: ["PadRunNarrow", "PadRunNarrowHeart"])
    func narrowRun(board name: String) async throws {
        let board = try #require(TrainFixture.Board(rawValue: name)), now = Date(timeIntervalSince1970: board.runInstant)
        let source = RunProof(board, at: now), last = try #require(source.reading(at: now))
        let page = PadTrainRun(isPaused: false, read: { source.reading(at: $0) ?? last }, actions: RunActions())
        let host = try WorkoutViewHost(page.environment(\.workoutInstant, now).preferredColorScheme(.dark))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: 507, height: 834)
        host.window.rootViewController?.additionalSafeAreaInsets = UIEdgeInsets(top: -38, left: 0, bottom: -14, right: 0)
        try await Task.sleep(for: .milliseconds(700))
        try Self.photograph(host.window, name)
        var left = ["23:28", "pause", "finish"] + (name.hasSuffix("Heart") ? ["159", "12:03"] : [])
        for scale in PageReading.scales where !left.isEmpty {
            let read = try PageReading(host.window, scale: scale).text.lowercased()
            left.removeAll { read.contains($0) }
        }
        #expect(left.isEmpty)
    }

    private static func photograph(_ shell: TrainShellTests.Shell, _ name: String) throws { try photograph(shell.host.window, name) }

    private static func photograph(_ window: UIWindow, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] else { return }
        try windowPicture(window).pngData()?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}
