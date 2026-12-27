import Foundation
import HevyKit
import IronroadCore
import IronroadServer
import Testing

struct PlayerExerciseTemplatesTests {
    /// The shared list, which remembers what it was asked for. Asking it for an
    /// ID it lacks would read every exercise from Hevy again.
    private actor Library: ExerciseTemplateProviding {
        private(set) var asked: [[String]] = []

        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
            asked.append(ids)
            return ["BENCH": HevyExerciseTemplate(id: "BENCH", title: "Bench")].filter { ids.contains($0.key) }
        }
    }

    private actor OwnExercises {
        private(set) var asked: [(ids: [String], user: UserID)] = []

        func read(_ ids: [String], for user: UserID) -> [String: HevyExerciseTemplate] {
            asked.append((ids, user))
            return user == .owner ? ["own-1": HevyExerciseTemplate(id: "own-1", title: "Mine", isCustom: true)] : [:]
        }
    }

    @Test("The player's own exercises are never looked for in the shared list")
    func keepsOwnApart() async throws {
        let library = Library(), own = OwnExercises()
        let templates = PlayerExerciseTemplates(library: library, own: { await own.read($0, for: $1) })
        let found = try await templates.templates(forIDs: ["own-1", "BENCH"], for: .owner)
        #expect(found.mapValues(\.title) == ["own-1": "Mine", "BENCH": "Bench"])
        #expect(await library.asked == [["BENCH"]])
        #expect(await own.asked.map(\.ids) == [["own-1"]])
    }

    @Test("They are looked up for the player who asked, and scoring asks the same way")
    func forThePlayer() async throws {
        let friend = try UserID("friend")
        let library = Library(), own = OwnExercises()
        let templates = PlayerExerciseTemplates(library: library, own: { await own.read($0, for: $1) })
        #expect(try await templates.provider(for: friend).templates(forIDs: ["own-1"]).isEmpty)
        #expect(try await templates.provider(for: .owner).templates(forIDs: ["own-1"]).keys.sorted() == ["own-1"])
        #expect(await own.asked.map(\.user) == [friend, .owner])
        #expect(await library.asked.isEmpty)
    }

    @Test("Until players can make exercises, one that is unknown is simply absent")
    func unknown() async throws {
        let library = Library()
        #expect(try await PlayerExerciseTemplates(library: library).templates(forIDs: ["own-1", "NEW"], for: .owner).isEmpty)
        #expect(await library.asked == [["NEW"]])
    }
}
