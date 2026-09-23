import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Skill grid accessibility")
struct SkillGridAccessibilityTests {
    static func tile(
        level: Int = 62, currentLevel: Int? = nil, progress: Double = 0.58,
        decayDays: Int? = nil, pet: Bool = false, warned: Bool = false
    ) -> SkillTileAccessibility {
        SkillTileAccessibility(
            skill: .chest, level: level, currentLevel: currentLevel ?? level, progress: progress,
            decayDaysRemaining: decayDays, hasPet: pet, hasDecayWarning: warned
        )
    }

    /// Every state a tile can be in, named for the failure message.
    static let states: [(name: String, tile: SkillTileAccessibility)] = [
        ("plain", tile()),
        ("decaying", tile(decayDays: 2)),
        ("decaying tomorrow", tile(decayDays: 1)),
        ("warned", tile(warned: true)),
        ("decaying and warned", tile(decayDays: 2, warned: true)),
        ("maximum level", tile(level: 99, progress: 0)),
        ("pet", tile(pet: true)),
        ("lowered", tile(currentLevel: 55)),
        ("raised", tile(currentLevel: 66)),
        ("level one", tile(level: 1, progress: 0))
    ]

    @Test("Every tile state has a spoken label and value that pass the speech rule")
    func everyStateIsSpoken() {
        for (name, tile) in Self.states {
            #expect(!tile.label.isEmpty, "\(name)")
            #expect(!tile.value.isEmpty, "\(name)")
            for text in [tile.label, tile.value] {
                #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(name): \(text)")
            }
        }
    }

    @Test("The words: UK per cent, maximum level, and a drained level against its base")
    func words() {
        #expect(Self.tile().label == "Chest, level 62")
        #expect(Self.tile().value == "58 per cent to next level")
        #expect(Self.tile(level: 99, progress: 0).value == "maximum level")
        #expect(Self.tile(currentLevel: 55).label == "Chest, level 55, lowered from 62")
        #expect(Self.tile(currentLevel: 66).label == "Chest, level 66, raised from 62")
        #expect(Self.tile(decayDays: 1).value == "58 per cent to next level, decaying in 1 day")
        #expect(Self.tile(pet: true, warned: true).value
            == "58 per cent to next level, pet obtained, \(SkillDecayForecastContent.warning)")
        for (name, tile) in Self.states {
            #expect(!tile.value.contains("percent"), "\(name)")
        }
        #expect(Self.tile(progress: 0.996).percentToNextLevel == 99)
        #expect(Self.tile(progress: 0).percentToNextLevel == 0)
    }

    @Test("A decaying bar is told apart from an advancing one without its red")
    func progressBarIsColourIndependent() {
        let violations = ColourIndependence.violations(
            element: "skill tile progress bar",
            states: Self.states.map { ($0.name, $0.tile.progressBar) }
        )
        #expect(violations.isEmpty, "\(violations)")
        #expect(Self.tile(decayDays: 2).progressBar.tone == .decay)
        #expect(Self.tile(decayDays: 2).cornerGlyph == SkillTileAccessibility.decayingGlyph)
        #expect(Self.tile(warned: true).cornerGlyph == SkillTileAccessibility.decayWarningGlyph)
        #expect(Self.tile().cornerGlyph == nil)
        #expect(SkillTileAccessibility.decayingGlyph != SkillTileAccessibility.decayWarningGlyph)
    }
}
