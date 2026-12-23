import Foundation
import Testing

/// 23 December 2026: taps on the forge's bar, the Power level heading and
/// "Add another" did nothing beside their words. SwiftUI takes a tap where a
/// button's label draws something, and a few points round it. Clear room inside
/// the label (a `Spacer`, a stretched frame, a tall box round one line) ignores
/// the finger, and so does paint put on the button from outside.
/// `.contentShape(Rectangle())` on the label cures the first; the second has to
/// move into the label.
///
/// This reads the source for both. It cannot tell how far a finger would land
/// from the words, so it also finds room too small to be missed in practice;
/// the cure is the same line and does no harm there. A label that is a view of
/// its own is not looked into. A button style other than `.plain` answers for
/// its own shape, and so does the Watch's default one.
@Suite("Dead button area scan")
struct DeadButtonAreaScanTests {
    /// Rows of a `List` in the default style, which react as a whole. The scan
    /// cannot see the `List` around them, so they are counted here.
    private static let listRows = [
        "Apps/iOS/PhoneInventoryScreen.swift": 2,
        "Apps/iOS/SettingsScreen.swift": 2,
    ]

    /// Paint or a stated shape inside a label: the whole of it takes the tap.
    private static let covers = ["contentShape(", ".background", "Surface(", "Panel", ".fill("]

    /// Lines of the controls in `source` that show more than they react to.
    static func deadControls(in source: String, onWatch: Bool = false) -> [Int] {
        ["Button", "NavigationLink"]
            .filter(source.contains)
            .flatMap { SwiftCallChain.calls(named: $0, in: source) }
            .filter { control in
                let style = control.modifiers.first { $0.name == "buttonStyle" }?.arguments
                return (style == ".plain" || (style == nil && !onWatch))
                    && !covers.contains(where: control.content.contains)
                    && (hasClearRoom(control.content) || isPaintedFromOutside(control.modifiers))
            }
            .map(\.line).sorted()
    }

    /// A stretch of the label that draws nothing.
    private static func hasClearRoom(_ label: String) -> Bool {
        ["Spacer(", "maxWidth: .infinity", "minHeight:"].contains(where: label.contains)
            || (label.contains("Image(systemName:")
                && (label.contains(".frame(width:") || label.contains(".frame(height:")))
    }

    /// Room added to the button itself and then painted.
    private static func isPaintedFromOutside(_ modifiers: [SwiftCallChain.Modifier]) -> Bool {
        guard let room = modifiers.firstIndex(where: { $0.name == "frame" || $0.name == "padding" }) else { return false }
        return modifiers[room...].contains {
            $0.name == "background" || $0.name == "overlay" || $0.name.hasSuffix("Surface")
        }
    }

    @Test("Every control in the apps reacts wherever it is drawn")
    func everyControlReactsWhereItIsDrawn() throws {
        var plain = 0
        var offenders: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "Apps") {
            plain += file.source.components(separatedBy: ".buttonStyle(.plain)").count - 1
            let lines = Self.deadControls(in: file.source, onWatch: file.path.contains("/watchOS/"))
            if lines.count != Self.listRows[file.path, default: 0] { offenders += lines.map { "\(file.path):\($0)" } }
        }
        // A wrong path or a broken parser would otherwise pass vacuously.
        #expect(plain >= 100, "found only \(plain) plain controls under Apps")
        #expect(offenders.isEmpty, """
            Part of what is drawn here ignores a tap. Give the label its size and paint, \
            and add .contentShape(Rectangle()) to it: \(offenders.joined(separator: ", "))
            """)
    }

    @Test("The scan tells a control that reacts all over from one that does not")
    func scanTellsThemApart() {
        let source = #"""
        struct Controls: View {
            var body: some View {
                Button("Words and nothing drawn round them") { act() }.buttonStyle(.plain)
                Button(action: act) {
                    Text("Clear room round the words").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.plain)
                Button(action: act) {
                    Text("The same, all of it stated").frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button("Painted from outside", action: act)
                    .frame(maxWidth: .infinity, minHeight: 48).background(Color.brown)
                NavigationLink { Detail() } label: {
                    HStack { Text("A name"); Spacer(); Text("A figure") }
                }
                .buttonStyle(.plain)
                Button { act() } label: { Image(systemName: "bell").frame(width: 44, height: 44) }
                Button(action: act) { HStack { Text("A style of its own"); Spacer() } }
                    .buttonStyle(PanelButtonStyle())
            }
        }
        """#
        #expect(Self.deadControls(in: source) == [4, 13, 15, 19])
        #expect(Self.deadControls(in: source, onWatch: true) == [4, 15], "the Watch draws a button in the default style")
    }
}
