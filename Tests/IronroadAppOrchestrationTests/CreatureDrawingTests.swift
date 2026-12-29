import Foundation
import Testing

@testable import IronroadAppOrchestration

/// A creature's drawings: the right one for what it does, and never a hole
/// where one is missing.
@Suite("Which drawing of a creature is on the stage")
struct CreatureDrawingTests {
    private static let wolf = "species_fell_wolf"
    private static let endings = ["", "_readied", "_drawn", "_struck", "_jolted", "_down", "_raised"]

    @Test("The wolf is drawn doing each thing, and its two moves are never the same drawing")
    func wolf() {
        let drawn = Set(Self.endings.map { Self.wolf + $0 })
        func name(_ posture: FightPosture) -> String? {
            CreatureDrawing.name(of: Self.wolf, posture) { drawn.contains($0) }
        }
        #expect(name(.guarding) == Self.wolf)
        #expect(name(.readied) == Self.wolf + "_readied" && name(.drawn) == Self.wolf + "_drawn")
        #expect(name(.struck) == Self.wolf + "_struck" && name(.raised) == Self.wolf + "_raised")
        #expect(name(.jolted) == Self.wolf + "_jolted" && name(.down) == Self.wolf + "_down")
        let missing = FightPosture.allCases.filter { name($0) == nil }
        #expect(missing.isEmpty)
        let isPosed = CreatureDrawing.isPosed(Self.wolf, isDrawn: { drawn.contains($0) })
        #expect(isPosed)
    }

    @Test("One drawing stands for all of it, and with none there is none")
    func fewer() {
        for posture in FightPosture.allCases {
            let one = CreatureDrawing.name(of: Self.wolf, posture, isDrawn: { $0 == Self.wolf })
            let none = CreatureDrawing.name(of: Self.wolf, posture, isDrawn: { _ in false })
            #expect(one == Self.wolf && none == nil)
        }
        let isPosed = CreatureDrawing.isPosed(Self.wolf, isDrawn: { $0 == Self.wolf })
        #expect(!isPosed)
    }

    @Test("Every drawing the wolf needs is in the app")
    func files() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pictures = root.appendingPathComponent("Apps/iOS/CreatureAssets.xcassets")
        for ending in Self.endings {
            let name = Self.wolf + ending
            let file = pictures.appendingPathComponent("\(name).imageset/\(name).png")
            #expect(FileManager.default.fileExists(atPath: file.path), "\(name)")
        }
    }

    @Test("A drawn creature stays upright and on the ground, arrives, and lies where it falls")
    func stands() {
        let leaping = FightPlace(forward: 0.4, lift: 0.2, lean: 9, scale: 1.1, opacity: 0)
        let cries = leaping.posed(.raised)
        #expect(cries.lean == 0 && cries.lift == 0 && cries.opacity == 1)
        #expect(cries.scale > FightMarks.nearness(forward: 0.4))
        #expect(leaping.posed(.down).opacity == 1)
        #expect(leaping.posed(.guarding).opacity == 0)
    }
}
