import Foundation
import Testing

/// Audit F24: a skill-history row whose exercise has no picture showed "#2",
/// which reads as a rank. It now shows the generic dumbbell the Log already
/// drew for the same case, and there is one such icon, `InterfacePixelArt.lift`,
/// so the two screens cannot drift apart. A source scan, because the Core test
/// target cannot render SwiftUI.
@Suite("Generic lift icon",
       .notBeforeARelease("which small picture is drawn is a matter of looks"))
struct LiftIconScanTests {
    private static let dumbbellRow = "kGGGGkGGGGkGGGGk"

    @Test("the skill page's no-picture fallback and the Log both use InterfacePixelArt.lift")
    func bothScreensShareTheOneIcon() throws {
        let skillPage = try SwiftLiteralMask.source("app/sources/iOS/PhoneSkillDetailScreen.swift")
        let log = try SwiftLiteralMask.source("app/sources/iOS/PhoneAdventureLogScreen.swift")
        for (name, source) in [("skill page", skillPage), ("Log", log)] {
            let code = String(decoding: SwiftLiteralMask.mask(source), as: UTF8.self)
            #expect(code.contains("InterfacePixelArt.lift"), "\(name) must draw InterfacePixelArt.lift for a lift with no picture")
        }
    }

    /// True when the source builds a bare rank marker like "#2" in a string.
    static func hasRankFallback(_ source: String) -> Bool {
        String(decoding: SwiftLiteralMask.mask(source, keepingStrings: true), as: UTF8.self).contains("\"#\\(")
    }

    @Test("the rank-marker check flags the old fallback and spares a comment")
    func rankFallbackCheckCanFail() {
        #expect(Self.hasRankFallback(##"Text("#\(index + 1)")"##))
        #expect(!Self.hasRankFallback(##"// was Text("#\(index + 1)")"##))
        #expect(!Self.hasRankFallback(#"PixelIcon(rows: InterfacePixelArt.lift)"#))
    }

    @Test("no rank-looking '#' fallback marker, and one dumbbell drawing in the apps")
    func noRankFallbackAndNoSecondDumbbell() throws {
        let skillPage = try SwiftLiteralMask.source("app/sources/iOS/PhoneSkillDetailScreen.swift")
        #expect(!Self.hasRankFallback(skillPage), "an exercise with no picture must not show a bare #N")

        var drawings: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "app/sources") where file.source.contains(Self.dumbbellRow) {
            drawings.append(file.path)
        }
        #expect(drawings == ["app/sources/Shared/PixelIcon.swift"], "the generic dumbbell is drawn once, in InterfacePixelArt: \(drawings)")
    }
}
