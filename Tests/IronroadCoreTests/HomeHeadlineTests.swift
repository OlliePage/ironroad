import Foundation
import Testing

@testable import IronroadCore

/// Audit F03: the phone's Home led with Power level and the Watch's with
/// Total level, because each hero was written separately. Ollie ruled the
/// disagreement a bug (3 October 2026). Both Home screens and the Watch's
/// headline complication now read one `HomeHeadline`.
@Suite("Home headline")
struct HomeHeadlineTests {
    private func levels(_ value: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, value) })
    }

    @Test("Power leads and Total level follows")
    func leadAndSecondary() {
        var levelsBySkill = levels(30)
        levelsBySkill[.chest] = 60
        let headline = HomeHeadline(levelsBySkill: levelsBySkill)

        #expect(HomeHeadline.leadMetric == .power,
                "the complication's art, 1-99 range and copy are Power's; move them with the lead")
        #expect(HomeHeadline.secondaryMetric == .total)
        #expect(headline.lead == .init(metric: .power, value: HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill)))
        #expect(headline.secondary == .init(metric: .total, value: HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)))
        #expect(headline.lead.metric.title == "Power level")
        #expect(headline.secondary.metric.title == "Total level")
    }

    @Test("Phone Home, Watch Home and the complication read the one headline")
    func everySurfaceReadsTheSharedHeadline() throws {
        // The two Home heroes read `SkillGridViewModel.homeHeadline`; the
        // complication builds its reading from `HomeHeadline` on both paths
        // (the app's publish and the widget's own read).
        let readers = [
            "Apps/iOS/PhoneHomeScreen.swift": "viewModel.homeHeadline",
            "Apps/watchOS/WatchCharacterHomeScreen.swift": "skills.homeHeadline",
            "Apps/watchOS/WatchComplicationPublisher.swift": "skills.homeHeadline",
            "Apps/WatchComplicationSupport/WatchComplicationData.swift": "HomeHeadline(levelsBySkill:",
            "Apps/Shared/SkillGridViewModel.swift": "var homeHeadline: HomeHeadline"
        ]
        for (path, reader) in readers {
            let source = try SwiftLiteralMask.source(path)
            let code = SwiftLiteralMask.maskedLines(source, keepingStrings: true).joined(separator: "\n")
            #expect(code.contains(reader), "\(path) no longer reads the shared headline (\(reader))")
        }

        // Neither Home may pick its own headline number or title again.
        for path in ["Apps/iOS/PhoneHomeScreen.swift", "Apps/watchOS/WatchCharacterHomeScreen.swift"] {
            let source = try SwiftLiteralMask.source(path)
            let code = SwiftLiteralMask.maskedLines(source, keepingStrings: true).joined(separator: "\n")
            for chosen in ["\"POWER LEVEL\"", "\"TOTAL LEVEL\"", ".fitnessLevel", ".totalLevel"] {
                #expect(!code.contains(chosen), "\(path) chooses its own headline with \(chosen)")
            }
        }
    }

    @Test("The progress bar reads as per cent to a named level")
    func progressCopy() {
        #expect(SkillProgressCopy.accessibilityValue(level: 69, progress: 0.42) == "42 per cent to level 70")
        #expect(SkillProgressCopy.accessibilityValue(level: 88, progress: 0) == "0 per cent to level 89")
        #expect(SkillProgressCopy.accessibilityValue(level: 98, progress: 0.999) == "99 per cent to level 99")
        #expect(SkillProgressCopy.accessibilityValue(level: 99, progress: 1) == "maximum level")
        #expect(SkillProgressCopy.label(level: 69) == "TO LEVEL 70")
        #expect(SkillProgressCopy.label(level: 99) == nil)
        #expect(SkillProgressCopy.percent(.nan) == 0)
        #expect(SkillProgressCopy.percent(1.4) == 100)
    }
}
