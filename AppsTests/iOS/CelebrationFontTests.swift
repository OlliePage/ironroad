import CoreText
import Testing
@testable import Ironroad

/// The diary celebration is drawn in Pixelify Sans (nt-diary-celebration);
/// if the bundled face ever stops registering, every celebration string
/// silently falls back to another font and the screen no longer matches the
/// approved design.
struct CelebrationFontTests {
    @Test("Pixelify Sans is bundled in the iPhone app and registers with CoreText")
    func pixelifyRegisters() throws {
        let name = try #require(IronroadStyle.pixelifyFontName)
        #expect(name.hasPrefix("PixelifySans"))
        let font = CTFontCreateWithName(name as CFString, 16, nil)
        #expect(CTFontCopyPostScriptName(font) as String == name)
    }
}
