import Foundation
import Testing

/// Audit F18: the progress bar drew its track only when its height was above
/// 2pt, so a layout number silently decided what the bar looked like. The track
/// is now an explicit `showsTrack` argument (required, no default, so the compiler makes every call site state it).
@Suite("Skill progress bar track")
struct SkillProgressBarScanTests {
    @Test("the bar has an explicit showsTrack and no height rule, ")
    func trackIsExplicit() throws {
        let definition = String(decoding: SwiftLiteralMask.mask(try SwiftLiteralMask.source("Apps/Shared/PixelIcon.swift")), as: UTF8.self)
        guard let start = definition.range(of: "struct SkillProgressBar") else {
            Issue.record("SkillProgressBar not found")
            return
        }
        let body = String(definition[start.lowerBound...].prefix(1500))
        #expect(body.contains("showsTrack"), "SkillProgressBar needs an explicit showsTrack parameter")
        #expect(!body.contains("height >"), "the track must not depend on the bar's height")
    }
}
