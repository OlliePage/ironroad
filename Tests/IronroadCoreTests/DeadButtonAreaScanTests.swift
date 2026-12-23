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
    /// cannot see the `List` around them, so each is named here by a call that
    /// only it makes.
    private static let listRows: [(path: String, call: String)] = [
        ("Apps/iOS/PhoneInventoryScreen.swift", "PhoneInventoryItemDetail("),
        ("Apps/iOS/PhoneInventoryScreen.swift", "PhoneBagItemDetail("),
        ("Apps/iOS/SettingsScreen.swift", "showsDeveloperSettings.toggle("),
        ("Apps/iOS/SettingsScreen.swift", "showsIndividualKeys.toggle("),
    ]

    /// Paint or a stated shape inside a label: the whole of it takes the tap.
    /// The lamp's own panel is not one of them, because it refuses touches.
    private static let covers = ["contentShape(", ".background", "Surface(", "WatchMasterPanel", ".fill("]

    /// The controls in `source` that show more than they react to.
    static func deadControls(in source: String, onWatch: Bool = false) -> [SwiftCallChain.Call] {
        ["Button", "NavigationLink"]
            .filter(source.contains)
            .flatMap { SwiftCallChain.calls(named: $0, in: source) }
            .filter { control in
                let style = control.modifiers.first { $0.name == "buttonStyle" }?.arguments
                return (style == ".plain" || (style == nil && !onWatch))
                    && !covers.contains(where: control.content.contains)
                    && (hasClearRoom(control.content) || isPaintedFromOutside(control.modifiers))
            }
            .sorted { $0.line < $1.line }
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
        var rows = Self.listRows
        for file in try SwiftLiteralMask.swiftFiles(under: "Apps") {
            plain += file.source.components(separatedBy: ".buttonStyle(.plain)").count - 1
            for control in Self.deadControls(in: file.source, onWatch: file.path.contains("/watchOS/")) {
                if let row = rows.firstIndex(where: { $0.path == file.path && control.content.contains($0.call) }) {
                    rows.remove(at: row)
                } else {
                    offenders.append("\(file.path):\(control.line)")
                }
            }
        }
        // A wrong path or a broken parser would otherwise pass vacuously.
        #expect(plain >= 100, "found only \(plain) plain controls under Apps")
        #expect(offenders.isEmpty, """
            Part of what is drawn here ignores a tap. Give the label its size and paint, \
            and add .contentShape(Rectangle()) to it: \(offenders.joined(separator: ", "))
            """)
        #expect(rows.isEmpty, "Take these rows off the list, the scan no longer finds them: \(rows)")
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
        #expect(Self.deadControls(in: source).map(\.line) == [4, 13, 15, 19])
        #expect(Self.deadControls(in: source, onWatch: true).map(\.line) == [4, 15],
                "the Watch draws a button in the default style")
    }
}
