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
        Drawn(.lastOfExercise, 7_188, [444, 253, 1_532, 1_532, 1_747, 1_680]), Drawn(.outOfOrder, 7_939, []),
        Drawn(.allDone, 12_450, [360, 360, 360]), Drawn(.sprint, 7_285, [2_428, 2_428, 2_428]),
    ])
    func boards(_ drawn: Drawn) throws {
        let scene = try #require(TrainBoards.scene(for: drawn.board)), store = Self.store()
        store.adopt(home: TrainFixture.home, opened: nil, workout: scene.workout, problem: nil)
        if let tap = scene.tap { store.log(tap) }
        let workout = try #require(store.workout), reading = try #require(store.reading)
        #expect(abs(reading.total - drawn.total) <= Double(max(2, workout.blocks.map(\.loggedCount).reduce(0, +))))
        let paid = try #require(workout.inHand.flatMap(workout.block)).rows.compactMap { row -> Double? in
            if case .xp(let xp)? = reading.rows[row.id] { xp } else { nil }
        }
        #expect(paid.count == drawn.rows.count)
        for (paid, drawn) in zip(paid, drawn.rows) { #expect(abs(paid - drawn) <= 2, "\(paid) for \(drawn)") }
    }

    @Test("The longest name in the catalogue is whole on two lines, and the set in hand is still on screen", arguments: [375.0, 402.0])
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
        store.adopt(home: TrainFixture.home, opened: nil, workout: LiveWorkout(payload, id: UUID(), at: TrainFixture.instant), problem: nil)
        let host = try WorkoutViewHost(LiveWorkoutScreen(store: store, place: place, workout: try #require(store.workout), isInFront: true,
                                                         isPad: false, contentPadding: 6).background(.black).preferredColorScheme(.dark))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: width, height: 667)
        try await Task.sleep(for: .milliseconds(900))
        let page = try PageReading(host.window)
        let name = page.lines.filter { line in ["single", "standing", "calf", "raise", "dumbbell"].contains { line.text.lowercased().contains($0) } }
        #expect(name.count == 2, "\(name.map(\.text))")
        let words = name.map(\.text).joined(separator: " ").lowercased()
        for word in ["single", "leg", "standing", "calf", "raise", "dumbbell"] { #expect(words.contains(word), "\(word) in \(words)") }
    }

    private static func store() -> LiveWorkoutStore {
        let files = LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString)"))
        return LiveWorkoutStore(.init(client: { nil }, scope: { "one" }, energy: { nil }, now: { TrainFixture.instant }, isReady: true, canLog: true,
                                      defaults: UserDefaults(suiteName: "page-\(UUID().uuidString)")!, files: files))
    }
}
