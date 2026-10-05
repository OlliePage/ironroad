import CoreText
import Testing
@testable import Ironroad

/// The diary celebration used to be drawn in a second pixel family, Pixelify
/// Sans, whose 5 read as S and 0 as 8 (audit 3 Oct 2026, F37 and F38). It
/// now speaks in the one house face like every other screen. If that face
/// ever stopped registering, every string would silently fall back to
/// monospace, so this proves it ships in the iPhone app and resolves.
struct CelebrationFontTests {
    @Test("The house face is bundled in the iPhone app and registers with CoreText")
    func houseFaceRegisters() throws {
        let name = try #require(IronroadStyle.runeScapeFontName)
        #expect(name == "RuneScape-UF")
        let font = CTFontCreateWithName(name as CFString, 16, nil)
        #expect(CTFontCopyPostScriptName(font) as String == name)
    }
}
