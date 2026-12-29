import Foundation
@testable import Ironroad
import IronroadCore
import SwiftUI
import Testing

/// The workout's page as it is drawn, and what the boards say it pays.
@Suite("Live workout page", .serialized)
@MainActor
struct LiveWorkoutPresentationTests {
    /// What a board says: the total, and the XP of the logged sets in hand.
    struct Drawn: Sendable, CustomTestStringConvertible {
        let board: TrainFixture.Board, total: Double, rows: [Double]
        var testDescription: String { board.rawValue }
        init(_ board: TrainFixture.Board, _ total: Double, _ rows: [Double]) { (self.board, self.total, self.rows) = (board, total, rows) }
    }

    /// From `design/contract/train/contract.json`. The app's own scoring has to
    /// come to them. The boards were rounded skill by skill, so each figure may
    /// be two out.
    @Test("Each board's sets pay what the board says", arguments: [
        Drawn(.workout, 3_761, [444, 253, 1_532, 1_532]), Drawn(.hit, 5_508, [444, 253, 1_532, 1_532, 1_747]),
        Drawn(.loadAdded, 13_370, [1_643]), Drawn(.loadAssist, 13_076, [1_349]), Drawn(.loadDumbbell, 7_939, [751]),
        Drawn(.loadMachine, 13_285, [1_558]), Drawn(.cable, 12_087, [360]), Drawn(.hold, 11_955, [853]),
        Drawn(.bodyweight, 14_415, [1_594, 1_719]), Drawn(.firstTime, 7_188, []), Drawn(.firstTimeSum, 11_679, []),
        Drawn(.lastOfExercise, 7_188, [444, 253, 1_532, 1_532, 1_747, 1_680]), Drawn(.outOfOrder, 7_939, []), Drawn(.doneListed, 7_939, []),
        Drawn(.allDone, 12_450, [360, 360, 360]), Drawn(.sprint, 7_285, [2_428, 2_428, 2_428]),
        Drawn(.restFirstSet, 2_253, [751, 751, 751]),
    ])
    func boards(_ drawn: Drawn) throws {
        let scene = try #require(TrainBoards.scene(for: drawn.board)), store = Self.store()
        store.adopt(home: TrainFixture.home, routine: nil, workout: scene.workout, problem: nil)
        if let tap = scene.tap { store.log(tap) }
        let workout = try #require(store.workout), reading = try #require(store.reading)
        #expect(abs(reading.total - drawn.total) <= Double(max(2, workout.blocks.map(\.loggedCount).reduce(0, +))))
        let paid = try #require(workout.inHand.flatMap(workout.block)).rows.compactMap { row -> Double? in
            if case .xp(let xp)? = reading.rows[row.id] { xp } else { nil }
        }
        #expect(paid.count == drawn.rows.count)
        for (paid, drawn) in zip(paid, drawn.rows) { #expect(abs(paid - drawn) <= 2, "\(paid) for \(drawn)") }
    }

    @Test("The longest name in the catalogue is whole, and the set in hand is still on screen",
          .notBeforeARelease("reads a long name at two widths"), arguments: [375.0, 402.0])
    func longestName(width: Double) async throws {
        let longest = "Single Leg Standing Calf Raise (Dumbbell)", start = TrainFixture.start, first = start.exercises[0]
        let old = try #require(start.figures.exercises.first { $0.templateID == first.templateID })
        let figures = TrainExerciseFigures(templateID: old.templateID, title: longest, entryKind: .weighted, shares: old.shares,
                                           rollingBest: old.rollingBest, lastSets: old.lastSets)
        let payload = TrainStartPayload(
            schemaVersion: 1, routineID: "long", title: "Push A",
            exercises: [.init(templateID: first.templateID, title: longest, notes: nil, supersetID: nil, restSeconds: 150, targets: first.targets)],
            figures: .init(player: start.figures.player, exercises: [figures]), lastXP: 11_571)
        let store = Self.store(), place = TrainPlace()
        store.adopt(home: TrainFixture.home, routine: nil, workout: LiveWorkout(payload, id: UUID(), at: TrainFixture.instant), problem: nil)
        let host = try WorkoutViewHost(LiveWorkoutScreen(store: store, place: place, workout: try #require(store.workout), isInFront: true,
                                                         isPad: false, contentPadding: 6).background(.black).preferredColorScheme(.dark))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: width, height: 667)
        try await Task.sleep(for: .milliseconds(900))
        let page = try PageReading(host.window)
        let name = page.lines.filter { line in ["single", "standing", "calf", "raise", "dumbbell"].contains { line.text.lowercased().contains($0) } }
        // Beside the room for Swap.
        #expect((2...3).contains(name.count), "\(name.map(\.text))")
        #expect(page.text.lowercased().contains("reps"))
        let words = name.map(\.text).joined(separator: " ").lowercased()
        // The reader takes a g for a q or a C for an l in this face, but a cut name would be shorter.
        #expect(words.count == longest.count && zip(words, longest.lowercased()).count { $0 != $1 } <= 3, "\(words)")
    }

    /// The board draws a name of one line, where the bar is 50 high.
    @Test("Shrunk, the workout's bar grows for a long name, which is whole",
          .notBeforeARelease("reads a long name in the bar"))
    func longNameInTheBar() async throws {
        let long = "Seated Cable Row - Bar Wide Grip", start = TrainFixture.start, first = start.exercises[0]
        let payload = TrainStartPayload(
            schemaVersion: 1, routineID: "long", title: "Pull A",
            exercises: [.init(templateID: "no short name", title: long, notes: nil, supersetID: nil, restSeconds: 150, targets: first.targets)],
            figures: start.figures, lastXP: nil)
        var workout = LiveWorkout(payload, id: UUID(), at: TrainFixture.instant)
        try workout.log(.repetitions(8), at: TrainFixture.instant)
        func bar(_ workout: LiveWorkout) -> some View {
            LiveWorkoutBar(workout: workout, isPad: false, open: {})
                .environment(\.workoutInstant, TrainFixture.instant).frame(width: 358)
        }
        func height(_ workout: LiveWorkout) -> CGFloat {
            UIHostingController(rootView: bar(workout)).sizeThatFits(in: CGSize(width: 358, height: 400)).height
        }
        #expect(height(LiveWorkout(start, id: UUID(), at: TrainFixture.instant)) == 50)
        #expect(height(workout) > 60)
        let host = try WorkoutViewHost(bar(workout).background(.black).preferredColorScheme(.dark))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(600))
        let page = try PageReading(host.window), words = page.text.lowercased()
        if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
            try page.image.pngData()?.write(to: URL(fileURLWithPath: "\(folder)/long-bar.png"))
        }
        for word in ["seated", "cable", "row", "wide", "grip"] { #expect(words.contains(word), "\(word) in \(words)") }
    }

    /// The boards give the name's own line to the way to swap the exercise too.
    /// Its room is kept until the list to choose from is here, so nothing moves then.
    @Test("A name with no room beside Swap is whole on two lines",
          .notBeforeARelease("reads a long name beside a button"), arguments: [true, false])
    func nameBesideSwap(hasList: Bool) async throws {
        let host = try Self.page(.loadAdded, hasList: hasList)
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(900))
        let lines = try PageReading(host.window).lines.map { $0.text.lowercased() }
        // Without its w, which the reader takes for "w'" in this face.
        let name = lines.filter { $0.contains("triceps") || $0.contains("eighted)") }
        #expect(name.count == 2, "\(name) in \(lines)")
        #expect(lines.contains { $0.contains("swap") } == hasList, "\(lines)")
    }

    /// Two warm-ups and four sets would leave the button half under the rest clock.
    @Test("The next exercise is whole above the rest clock, with the one after it, and the page still says which was finished",
          .notBeforeARelease("reads the words that show above the rest clock"),
          .enabled("An iPhone's page, which is never another size than it opened at") { await UIDevice.current.userInterfaceIdiom == .phone })
    func nextExerciseInView() async throws {
        let host = try Self.page(.lastOfExercise)
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(900))
        let words = try PageReading(host.window).text.lowercased()
        for word in ["bench press", "reps", "add a set", "incline press", "next exercise", "45 kg"] {
            #expect(words.contains(word), "\(word) in \(words)")
        }
    }

    @Test("A finished exercise is at the foot of the list with what it paid",
          .notBeforeARelease("reads the words at the foot of the list"))
    func finishedListed() async throws {
        let host = try Self.page(.doneListed)
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(900))
        let lines = try PageReading(host.window).lines.map { $0.text.lowercased() }
        let raise = try #require(lines.firstIndex { $0.contains("lateral") }), done = try #require(lines.firstIndex { $0.contains("bench press") })
        #expect(raise < done, "\(lines)")
        #expect(lines.contains { $0.contains("finished") } && lines.contains { $0.filter(\.isNumber) == "7188" }, "\(lines)")
    }

    @Test("The longest name is whole there too, for an exercise of the player's own",
          .notBeforeARelease("reads a long name at the foot of the list"))
    func longFinishedName() async throws {
        let longest = "Single Leg Standing Calf Raise (Dumbbell)", start = TrainFixture.start, first = start.exercises[0], second = start.exercises[1]
        let old = try #require(start.figures.exercises.first { $0.templateID == first.templateID })
        let own = TrainExerciseFigures(templateID: "own-1", title: longest, entryKind: .weighted, shares: old.shares, rollingBest: nil)
        let payload = TrainStartPayload(
            schemaVersion: 1, routineID: "long", title: "Push A",
            exercises: [.init(templateID: "own-1", title: longest, notes: nil, supersetID: nil, restSeconds: 0, targets: Array(first.targets.prefix(1))), second],
            figures: .init(player: start.figures.player, exercises: start.figures.exercises + [own]), lastXP: nil)
        var workout = LiveWorkout(payload, id: UUID(), at: TrainFixture.instant)
        try workout.log(.repetitions(8), at: TrainFixture.instant)
        workout.bringForward(workout.blocks[1].id)
        let store = Self.store(), place = TrainPlace()
        store.adopt(home: TrainFixture.home, routine: nil, workout: workout, problem: nil)
        let host = try WorkoutViewHost(LiveWorkoutScreen(store: store, place: place, workout: try #require(store.workout), isInFront: true,
                                                         isPad: false, contentPadding: 6).background(.black).preferredColorScheme(.dark))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        try await Task.sleep(for: .milliseconds(900))
        // The reader takes a g for a q in this face.
        let words = try PageReading(host.window).text.lowercased().replacingOccurrences(of: "q", with: "g")
        for word in ["single", "standing", "raise", "dumbbell", "finished"] { #expect(words.contains(word), "\(word) in \(words)") }
        #expect(!words.contains("…") && !words.contains("..."), "\(words)")
    }

    /// The road is as wide as the sets, and a ring half as wide again would leave it.
    @Test("A level at either end of the road keeps its ring on the page")
    func ringsAtTheEnds() {
        let ends: [(SetTableSizes, CGFloat)] = [(.phone, 8), (.pad, 0), (.upright, 8), (.narrow, 17)]
        for (sizes, past) in ends {
            let place = { SessionRoad.ring(at: $0, end: 100, across: 370, sizes: sizes) }
            #expect(place(100) + sizes.marker / 2 == 370 + past)
            #expect(place(0) - sizes.marker / 2 == -past)
            #expect(place(50) == 185)
        }
    }

    /// As on `PadTrainNarrow`, whose road is 582 points long: last time ended
    /// just before the end of it, where the last level's ring stands.
    @Test("In one column the last ring stands clear of last time's tick")
    func ringClearOfTheTick() {
        let sizes = SetTableSizes.narrow, width: CGFloat = 582
        let tick = width * 11_571 / 12_450 + sizes.tick.width
        let ring = SessionRoad.ring(at: 12_450, end: 12_450, across: width, sizes: sizes) - sizes.marker / 2
        #expect(ring - tick >= 6, "\(ring - tick) points apart")
    }

    @Test("The exercises to come, two by two under the sets, are as high as `PadTrainNarrow` draws them")
    func pairsAsHighAsDrawn() throws {
        let workout = try #require(TrainBoards.scene(for: .workoutNarrow)).workout
        let list = PadWorkoutList(page: LiveWorkoutPresentation(workout: workout, reading: nil, road: nil), arrangement: .pairs, isUpright: false) { _ in }
        let height = UIHostingController(rootView: list).sizeThatFits(in: CGSize(width: 602, height: 2_000)).height
        #expect(abs(height - (74 + 8 + 74)) < 0.1, "\(height)")
    }

    @Test("On iPad a finished exercise says so and what it paid, and every row is as high as its board draws it",
          .notBeforeARelease("measures rows against their drawing"))
    func finishedOnIPad() async throws {
        let store = Self.store()
        store.adopt(home: TrainFixture.home, routine: nil, workout: try #require(TrainBoards.scene(for: .padDoneListed)).workout, problem: nil)
        let page = LiveWorkoutPresentation(workout: try #require(store.workout), reading: store.reading, road: store.road)
        func list(_ arrangement: PadWorkoutList.Arrangement, isUpright: Bool = false) -> PadWorkoutList {
            PadWorkoutList(page: page, arrangement: arrangement, isUpright: isUpright) { _ in }
        }
        func height(_ list: PadWorkoutList, _ width: CGFloat) -> CGFloat {
            UIHostingController(rootView: list).sizeThatFits(in: CGSize(width: width, height: 2_000)).height
        }
        let heights = [height(list(.column), 320), height(list(.column, isUpright: true), 258), height(list(.pairs), 602)]
        let drawn: [CGFloat] = [5 * 76 + 4 * 8, 5 * 84 + 4 * 8, 74 + 8 + 74]
        for (found, board) in zip(heights, drawn) { #expect(abs(found - board) < 0.1, "\(heights)") }
        let host = try WorkoutViewHost(list(.pairs).frame(width: 602).background(.black).preferredColorScheme(.dark))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: 744, height: 400)
        try await Task.sleep(for: .milliseconds(600))
        // Small words, which the reader sees at one size and not at another.
        var lines: [(text: String, box: CGRect)] = []
        for scale in PageReading.scales { lines += try PageReading(host.window, scale: scale).lines }
        #expect(lines.contains { $0.text.contains("finished") } && lines.contains { $0.text.filter(\.isNumber) == "7188" }, "\(lines)")
        // Under those still to do. The reader counts from the foot.
        let done = try #require(lines.first { $0.text.contains("bench press") }), first = try #require(lines.first { $0.text.contains("overhead") })
        #expect(done.box.midY < first.box.midY && done.box.midX > first.box.midX, "\(lines)")
    }

    /// Its keyboard leaves less room than the set is high.
    /// Of a sprint that is the figure. Of a lift it is the weight's button and, over the keys, the XP of the counts.
    @Test("Typing on iPad, what is typed is whole under the table's heads",
          .notBeforeARelease("reads a figure in a narrow column"), arguments: [TrainFixture.Board.padSprint, .padSet])
    func typedFigureIsWhole(board: TrainFixture.Board) async throws {
        let store = Self.store(), place = TrainPlace(), sizes = SetTableSizes.pad
        store.adopt(home: TrainFixture.home, routine: nil, workout: try #require(TrainBoards.scene(for: board)).workout, problem: nil)
        let workout = try #require(store.workout), row = try #require(workout.current)
        let host = try WorkoutViewHost(LiveWorkoutScreen(store: store, place: place, workout: workout, isInFront: true,
                                                         isPad: true, contentPadding: 14).background(.black).preferredColorScheme(.dark)
            // The shell stands still under a keyboard.
            .environment(\.workoutInstant, TrainFixture.instant).ignoresSafeArea(.keyboard, edges: .bottom))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: 1_084, height: 800)
        try await Task.sleep(for: .milliseconds(700))
        let isWeight = board == .padSet
        place.panel = isWeight ? .weight(row) : .entry(row, .distance)
        try await Task.sleep(for: .milliseconds(700))
        @MainActor
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap { all($0) } }
        let sets = try #require(all(host.window).compactMap { $0 as? UIScrollView }.first { $0.bounds.width > 600 })
        let top = sets.convert(sets.bounds, to: host.window).minY, room: CGFloat = 170
        // The page measures a keyboard against the window in front. Suites that run beside this one bring
        // theirs there, and the real keyboard can come late, so it is said again until the page has moved.
        let deadline = ContinuousClock.now + .seconds(10)
        repeat {
            host.window.makeKey()
            NotificationCenter.default.post(name: UIResponder.keyboardWillChangeFrameNotification, object: nil, userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey: CGRect(x: 0, y: top + room, width: 1_084, height: 800 - top - room),
            ])
            try await Task.sleep(for: .milliseconds(900))
        } while abs(sets.bounds.height - room) >= 1 && ContinuousClock.now < deadline
        #expect(abs(sets.bounds.height - room) < 1, "\(sets.bounds)")
        // The finished sets are over it: three, and nothing of its own, or four and the panel's edge.
        let own = sets.contentOffset.y - (isWeight ? 4 : 3) * (sizes.row + sizes.rowGap)
        #expect(abs(own - (isWeight ? 12 : 0)) < 1, "\(sets.contentOffset)")
        guard isWeight else { return }
        #expect(own < sizes.panelPadding.top && own + room > sizes.panel - sizes.panelPadding.bottom - sizes.cellFoot)
        #expect(sizes.typingWeight(in: 150) == nil && sizes.typingWeight(in: 300) == nil, "with less room the counts are kept, and with more there is nothing to do")
    }

    private static func page(_ board: TrainFixture.Board, hasList: Bool = true) throws -> WorkoutViewHost {
        let scene = try #require(TrainBoards.scene(for: board)), store = store(), place = TrainPlace()
        // Without the list there is nothing to swap to, and so no Swap.
        if hasList { store.exerciseList.adopt(TrainBoards.exerciseList) }
        store.adopt(home: TrainFixture.home, routine: nil, workout: scene.workout, problem: nil)
        let host = try WorkoutViewHost(LiveWorkoutScreen(store: store, place: place, workout: try #require(store.workout), isInFront: true,
                                                         isPad: false, contentPadding: 6).background(.black).preferredColorScheme(.dark)
            // The same picture each time, so it is read the same.
            .environment(\.workoutInstant, TrainFixture.instant))
        host.window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        return host
    }

    private static func store() -> LiveWorkoutStore {
        let files = LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString)"))
        return LiveWorkoutStore(.init(client: { nil }, scope: { "one" }, energy: { nil }, now: { TrainFixture.instant }, isReady: true, canLog: true,
                                      defaults: UserDefaults(suiteName: "page-\(UUID().uuidString)")!, files: files))
    }
}
