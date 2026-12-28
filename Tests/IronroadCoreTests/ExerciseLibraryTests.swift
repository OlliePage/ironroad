import Foundation
import Testing
@testable import IronroadCore

@Suite("Ironroad's own list of exercises")
struct ExerciseLibraryTests {
    private static let ids = Set(ExerciseLibrary.all.map(\.id))

    /// Hevy gives a player's own exercise a long ID with dashes, and its own
    /// ones eight letters and figures, so a private one put here fails.
    @Test("All 452 are there once, and none is anybody's own")
    func whole() throws {
        #expect(ExerciseLibrary.all.count == 452 && Self.ids.count == 452)
        let plain = Set("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        #expect(Self.ids.filter { $0.count != 8 || !plain.isSuperset(of: $0) } == [])
        let bench = try #require(ExerciseLibrary.all.first { $0.id == "79D0BB3A" })
        #expect(bench.name == "Bench Press (Barbell)" && bench.type == "weight_reps")
        #expect(bench.mainMuscle == "chest" && bench.otherMuscles == ["triceps", "shoulders"] && bench.replacedBy == nil)
    }

    @Test("No two that a player is offered have the same name")
    func names() {
        let offered = ExerciseLibrary.all.filter { !ExerciseLibrary.replacedIDs.contains($0.id) }
        // "Pull-Up", "Pull Up" and "pull up " are one name to whoever reads the list.
        let read = Dictionary(grouping: offered) { String($0.name.lowercased().filter { $0.isLetter || $0.isNumber }) }
        #expect(read.values.filter { $0.count > 1 }.map { $0.map(\.name) } == [])
        #expect(offered.allSatisfy { !$0.name.isEmpty })
    }

    @Test("One that was replaced names one that is still offered")
    func replaced() {
        #expect(ExerciseLibrary.replacedIDs == ["7757171F"])
        for next in ExerciseLibrary.all.compactMap(\.replacedBy) {
            #expect(Self.ids.contains(next) && !ExerciseLibrary.replacedIDs.contains(next))
        }
    }

    @Test("Every exercise that Ironroad's own tables name is in the list")
    func everythingNamed() throws {
        let content = try JSONDecoder().decode(ContentDocument.self, from: Data(BuiltInContent.json.utf8))
        let named: [(String, Set<String>)] = [
            ("shares", Set(content.attribution.map(\.templateID))),
            ("pictures", ExerciseArtworkCoverage.knownTemplateIDs),
            ("pictures left out", Set(ExerciseArtworkCoverage.exclusionReasons.keys)),
            ("movements", Set(CanonicalLiftMovements.entries.map(\.templateID))),
            ("ready-made routines", Set(StarterRoutines.all.flatMap { $0.exercises.map { $0.templateID } })),
        ]
        for (table, ids) in named {
            // Shares and pictures exist for exercises one player made as well.
            // The picture of rowing outdoors belongs to an activity.
            let unknown = ids.subtracting(Self.ids).filter { UUID(uuidString: $0) == nil && $0 != "outdoor-row" }
            #expect(unknown == [], "\(table)")
        }
        #expect(Self.ids.subtracting(CanonicalLiftMovements.entries.map(\.templateID)) == [], "a movement for every one")
    }
}
