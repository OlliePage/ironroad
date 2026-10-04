import Foundation
import Testing

/// Audit F18: the progress bar drew its track only when its height was above
/// 2pt, so a layout number silently decided what the bar looked like. The track
/// is now an explicit `showsTrack` argument and every call site states it.
@Suite("Skill progress bar track")
struct SkillProgressBarScanTests {
    @Test("the bar has an explicit showsTrack and no height rule, and every use states it")
    func trackIsExplicit() throws {
        let definition = String(decoding: SwiftLiteralMask.mask(try SwiftLiteralMask.source("Apps/Shared/PixelIcon.swift")), as: UTF8.self)
        guard let start = definition.range(of: "struct SkillProgressBar") else {
            Issue.record("SkillProgressBar not found")
            return
        }
        let body = String(definition[start.lowerBound...].prefix(1500))
        #expect(body.contains("showsTrack"), "SkillProgressBar needs an explicit showsTrack parameter")
        #expect(!body.contains("height >"), "the track must not depend on the bar's height")

        var uses = 0
        var silent: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "Apps") {
            for call in SwiftCallChain.calls(named: "SkillProgressBar", in: file.source)
            where call.arguments.contains("progress:") {
                uses += 1
                if !call.arguments.contains("showsTrack:") { silent.append("\(file.path):\(call.line)") }
            }
        }
        #expect(uses == 2, "expected the grid tile and the skill page to draw the bar, found \(uses)")
        #expect(silent.isEmpty, "state showsTrack at each use: \(silent)")
    }
}
