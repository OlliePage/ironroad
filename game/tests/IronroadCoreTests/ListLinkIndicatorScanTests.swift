import Foundation
import Testing

/// Audit F43: a `NavigationLink` in a `List` row gets a system chevron in the
/// row's trailing margin, outside the card that already draws its own, so
/// Collections showed chevrons hanging off the cards while Workouts, which
/// hid them, did not.
///
/// Whether a link ends up inside a `List` cannot be read reliably from source
/// (rows are built in computed properties and other files and placed into a
/// `List` elsewhere), so the rule is stricter and simple to check: every
/// `NavigationLink` in `app/sources/iOS` carries `phoneLinkIndicatorHidden()` in its
/// own modifier chain. Outside a `List` the modifier changes nothing. A row
/// that has no card of its own draws `PhoneLinkChevron` to keep a tap cue. The
/// Watch draws no disclosure chevron, so `app/sources/watchOS` is not scanned. The
/// links are read with `SwiftCallChain`, so a modifier in a comment, or on a
/// container around the link, does not count.
@Suite("List link indicator scan",
       .notBeforeARelease("an arrow beside a row is a matter of looks"))
struct ListLinkIndicatorScanTests {
    static let modifier = "phoneLinkIndicatorHidden"

    @Test("Every phone NavigationLink hides the system chevron")
    func everyPhoneLinkHidesTheSystemChevron() throws {
        var links = 0
        var offenders: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "app/sources/iOS") {
            for link in SwiftCallChain.calls(named: "NavigationLink", in: file.source) {
                links += 1
                if !link.hasModifier(Self.modifier) { offenders.append("\(file.path):\(link.line)") }
            }
        }
        // A wrong path or a broken parser would otherwise pass vacuously.
        #expect(links >= 10, "found only \(links) NavigationLinks under app/sources/iOS")
        #expect(offenders.isEmpty, """
            NavigationLink without .\(Self.modifier)(); draw the card's own chevron \
            (PhoneLinkChevron) and hide the system one: \(offenders.joined(separator: ", "))
            """)
    }

    @Test("The parser reads the link's own chain, whatever its shape")
    func parserReadsTheLinksOwnChain() {
        let source = #"""
        struct Rows: View {
            var body: some View {
                // NavigationLink { } in a comment is not a link.
                Text("NavigationLink in a string is not a link")
                NavigationLink {
                    Detail(title: "a \(value) b")
                } label: {
                    Row()
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                NavigationLink(value: route) { Row() }.buttonStyle(.plain)
                NavigationLink("Title", value: route)
                    .accessibilityIdentifier("x").phoneLinkIndicatorHidden()
                NavigationLink(destination: Detail()) {
                    Row()
                }
                // .phoneLinkIndicatorHidden()
                Group { NavigationLink { A() } label: { B() } }
                    .phoneLinkIndicatorHidden()
            }
        }
        """#
        let links = SwiftCallChain.calls(named: "NavigationLink", in: source)
        #expect(links.map(\.line) == [5, 12, 13, 15, 19])
        #expect(links.map { $0.hasModifier(Self.modifier) } == [true, false, true, false, false],
                "a modifier in a comment, or on a container, does not count")
    }
}
