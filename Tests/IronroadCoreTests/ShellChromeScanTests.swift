import Foundation
import Testing

/// Source scans for the phone shell's one chrome contract (audit root R5).
/// The shell lives in the iOS app, which SwiftPM cannot build, so the free
/// gate reads its source the way `ReleaseLogFileTests` reads `releases.json`.
/// `ShellChromeTests` in `AppsTests/iOS/PhoneShellLayoutTests.swift` checks
/// the contract's values; these check the shell still obeys it.
@Suite("Phone shell chrome source")
struct ShellChromeScanTests {
    /// `Tests/IronroadCoreTests/ShellChromeScanTests.swift` -> up three
    /// components reaches the repo root.
    private static func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// The text of `PhoneRootScreen.shellPresentation`, up to `body`.
    private static func shellPresentation() throws -> String {
        let root = try source("Apps/iOS/PhoneRootScreen.swift")
        let start = try #require(root.range(of: "private var shellPresentation: some View {"))
        let end = try #require(root.range(of: "var body: some View {", range: start.upperBound..<root.endIndex))
        return String(root[start.lowerBound..<end.lowerBound])
    }

    @Test("The shell ignores the keyboard, so it can never squash the panel")
    func shellIgnoresKeyboard() throws {
        let shell = try Self.shellPresentation()
        #expect(shell.contains("GeometryReader { proxy in"),
                "the shell is no longer sized by a GeometryReader; revisit this guard")
        #expect(shell.contains(".ignoresSafeArea(.keyboard)"),
                "the shell is sized from a GeometryReader; without the keyboard rule the keyboard shrinks it (F10)")
        #expect(shell.contains("keyboardTop:"),
                "the panel must be told where the keyboard is to keep the focused field clear of it")
    }

    @Test("The panel gives its content room above the keyboard and fades its bottom edge")
    func panelKeepsFocusAndFades() throws {
        let overlay = try Self.source("Apps/iOS/WorldMap/PhoneShellOverlay.swift")
        #expect(overlay.contains(".safeAreaPadding(.bottom, keyboardOverlap)"))
        #expect(overlay.contains("PhonePanelViewportFade()"), "the viewport clips hard again (F06)")
        #expect(overlay.contains(".contentMargins(.bottom, viewportFade, for: .scrollContent)"),
                "without the margin a screen's last row sits under the fade")
    }

    @Test("No destination decides its own capsule, and the capsule never prints its own dash")
    func capsuleFollowsShellChrome() throws {
        let root = try Self.source("Apps/iOS/PhoneRootScreen.swift")
        // The two names the per-destination rules had before ShellChrome.
        for banned in ["showsResourceIsland", "showsFitness"] {
            #expect(!root.contains(banned), "per-destination capsule rule `\(banned)`; put it in ShellChrome")
        }
        let start = try #require(root.range(of: "private struct PhoneResourceIsland: View {"))
        let island = root[start.lowerBound...]
        let end = island.range(of: "\n}\n")?.upperBound ?? island.endIndex
        #expect(!island[..<end].contains("\"—\""),
                "the capsule's placeholder belongs to ShellChrome, which never shows it unconnected (F02)")
    }
}
