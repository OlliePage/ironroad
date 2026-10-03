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
/// `NavigationLink` in `Apps/iOS` carries `phoneLinkIndicatorHidden()` in its
/// own modifier chain. Outside a `List` the modifier changes nothing. The
/// Watch draws no disclosure chevron, so `Apps/watchOS` is not scanned.
@Suite("List link indicator scan")
struct ListLinkIndicatorScanTests {
    static let modifier = "phoneLinkIndicatorHidden"

    @Test("Every phone NavigationLink hides the system chevron")
    func everyPhoneLinkHidesTheSystemChevron() throws {
        var links = 0
        var offenders: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "Apps/iOS") {
            for link in NavigationLinkScan.links(in: file.source) {
                links += 1
                if !link.modifiers.contains(Self.modifier) {
                    offenders.append("\(file.path):\(link.line)")
                }
            }
        }
        // A wrong path or a broken parser would otherwise pass vacuously.
        #expect(links >= 10, "found only \(links) NavigationLinks under Apps/iOS")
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
        let links = NavigationLinkScan.links(in: source)
        #expect(links.map(\.line) == [5, 12, 13, 15, 19])
        #expect(links.map { $0.modifiers.contains(Self.modifier) } == [true, false, true, false, false],
                "a modifier in a comment, or on a container, does not count")
    }
}

/// Finds each `NavigationLink` in code (not comments or strings) and the
/// modifiers applied directly to it: the `.name(...)` chain that follows its
/// arguments and trailing closures (`{ } label: { }` included).
enum NavigationLinkScan {
    struct Link {
        let line: Int
        let modifiers: [String]
    }

    static func links(in source: String) -> [Link] {
        let code = SwiftLiteralMask.mask(source)
        let token = Array("NavigationLink".utf8)
        var links: [Link] = []
        var i = 0
        while i + token.count <= code.count {
            guard code[i..<(i + token.count)].elementsEqual(token),
                  i == 0 || !isIdentifier(code[i - 1]),
                  i + token.count == code.count || !isIdentifier(code[i + token.count]) else {
                i += 1
                continue
            }
            let line = code[0..<i].reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
            var j = skip(code, from: i + token.count, newlines: false)
            if at(code, j, "(") { j = closing(code, from: j) }
            let trailing = skip(code, from: j, newlines: false)
            if at(code, trailing, "{") {
                j = closing(code, from: trailing)
                // Labelled trailing closures: `} label: { ... }`.
                while true {
                    let name = skip(code, from: j, newlines: true)
                    let nameEnd = identifierEnd(code, from: name)
                    guard nameEnd > name else { break }
                    let colon = skip(code, from: nameEnd, newlines: true)
                    guard at(code, colon, ":") else { break }
                    let brace = skip(code, from: colon + 1, newlines: true)
                    guard at(code, brace, "{") else { break }
                    j = closing(code, from: brace)
                }
            }
            var modifiers: [String] = []
            while true {
                let dot = skip(code, from: j, newlines: true)
                guard at(code, dot, "."), dot + 1 < code.count, isIdentifierStart(code[dot + 1]) else { break }
                let nameEnd = identifierEnd(code, from: dot + 1)
                modifiers.append(String(decoding: code[(dot + 1)..<nameEnd], as: UTF8.self))
                j = nameEnd
                var next = skip(code, from: j, newlines: false)
                if at(code, next, "(") {
                    j = closing(code, from: next)
                    next = skip(code, from: j, newlines: false)
                }
                if at(code, next, "{") { j = closing(code, from: next) }
            }
            links.append(Link(line: line, modifiers: modifiers))
            i += token.count
        }
        return links
    }

    private static func at(_ code: [UInt8], _ i: Int, _ character: Unicode.Scalar) -> Bool {
        i < code.count && code[i] == UInt8(ascii: character)
    }

    private static func skip(_ code: [UInt8], from start: Int, newlines: Bool) -> Int {
        var i = start
        while i < code.count {
            let c = code[i]
            let isSpace = c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") || c == UInt8(ascii: "\r")
            guard isSpace || (newlines && c == UInt8(ascii: "\n")) else { break }
            i += 1
        }
        return i
    }

    /// The index just past the bracket that closes the one at `start`.
    private static func closing(_ code: [UInt8], from start: Int) -> Int {
        let open = code[start]
        let close: UInt8 = open == UInt8(ascii: "(") ? UInt8(ascii: ")")
            : open == UInt8(ascii: "{") ? UInt8(ascii: "}") : UInt8(ascii: "]")
        var depth = 0
        var i = start
        while i < code.count {
            if code[i] == open {
                depth += 1
            } else if code[i] == close {
                depth -= 1
                if depth == 0 { return i + 1 }
            }
            i += 1
        }
        return code.count
    }

    private static func identifierEnd(_ code: [UInt8], from start: Int) -> Int {
        guard start < code.count, isIdentifierStart(code[start]) else { return start }
        var i = start
        while i < code.count, isIdentifier(code[i]) { i += 1 }
        return i
    }

    private static func isIdentifierStart(_ c: UInt8) -> Bool {
        (c >= UInt8(ascii: "a") && c <= UInt8(ascii: "z"))
            || (c >= UInt8(ascii: "A") && c <= UInt8(ascii: "Z"))
            || c == UInt8(ascii: "_")
    }

    private static func isIdentifier(_ c: UInt8) -> Bool {
        isIdentifierStart(c) || (c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9"))
    }
}
