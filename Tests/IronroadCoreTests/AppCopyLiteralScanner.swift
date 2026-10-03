import Foundation

/// Pulls the player-facing string literals out of the Swift sources under
/// `Apps/`, so `DisplayCopyRegistryTests` can judge what the app itself says,
/// not only the content tables registered with `DisplayCopyRegistry`.
///
/// It is a small lexer, not a parser, and errs towards reporting:
/// - comments (`//`, nested `/* */`) are skipped;
/// - `#if DEBUG` branches are skipped, which removes every developer-only
///   screen, proof and demo fixture (all of them are compiled out of release
///   builds that way); the `#else` of such a block is still scanned;
/// - plain, multi-line and raw (`#"…"#`) literals are read, interpolations
///   become `\(…)` and the literals nested inside an interpolation are read
///   as literals of their own (listed before the literal that holds them);
/// - each literal carries its callee: the name before the innermost open
///   `(` around it (`Text`, `accessibilityIdentifier`, `logger.error`, …),
///   or nil inside a `{` or `[` or a bare group.
///
/// `isPlayerFacing` then drops identifier-shaped literals (no whitespace and
/// a key, path or camel shape: `phone.skill.\(…).xp-ledger`, `ledger`,
/// `X-Ironroad-Decay-Ledger`) unless they sit in a call that always shows
/// text to the player, and drops anything passed to a developer sink (an
/// accessibility identifier, a print, an assertion, a header, a path or
/// an asset name).
struct AppCopyLiteralScanner {
    struct Literal: Equatable {
        let line: Int
        let text: String
        /// The last component of the innermost call's name, if any.
        let callee: String?
    }

    /// Calls whose string arguments are always shown or spoken to the
    /// player, whatever the literal's shape.
    static let playerFacingCallees: Set<String> = [
        "Text", "Label", "Button", "Toggle", "Section", "Link", "Menu", "Picker",
        "LabeledContent", "ContentUnavailableView", "alert", "confirmationDialog",
        "navigationTitle", "accessibilityLabel", "accessibilityHint", "accessibilityValue", "help",
    ]

    /// Calls whose string arguments never reach the player. Kept short on
    /// purpose: the app has no logger, and a generic name such as `error`
    /// would also hide `.error("…")` states that are shown.
    static let developerSinks: Set<String> = [
        "accessibilityIdentifier", "print", "debugPrint", "fatalError", "precondition",
        "preconditionFailure", "assert", "assertionFailure", "setValue", "addValue",
        "appendingPathComponent", "appendingPathExtension", "URL", "Image",
    ]

    static func isPlayerFacing(_ literal: Literal) -> Bool {
        if let callee = literal.callee {
            if developerSinks.contains(callee) { return false }
            if playerFacingCallees.contains(callee) { return true }
        }
        return !isIdentifierShaped(literal.text)
    }

    /// No whitespace, and either a separator a sentence never uses inside a
    /// word (`.`, `_`, `-`, `/`, `:`, an interpolation), a lower-to-upper
    /// camel step, or no capital letter at all. "LEDGER" and "Ledger" are
    /// words; "ledger", "xp-ledger" and "recoveryEnergySnapshot" are keys.
    static func isIdentifierShaped(_ text: String) -> Bool {
        if text.isEmpty { return true }
        if text.contains(where: { $0.isWhitespace }) { return false }
        if text.contains(where: { ".-_/:\\".contains($0) }) { return true }
        var previousWasLower = false
        for character in text {
            if character.isUppercase, previousWasLower { return true }
            previousWasLower = character.isLowercase
        }
        return !text.contains(where: { $0.isUppercase })
    }

    // MARK: - Lexing

    private let bytes: [UInt8]
    private var index = 0
    private var line = 1
    /// Code seen so far with comments and literal bodies removed; only its
    /// tail is ever read, to find the name before an open parenthesis.
    private var code: [UInt8] = []
    private var calls: [String?] = []
    private var found: [Literal] = []

    private init(source: String) {
        bytes = Array(Self.removingDebugBranches(source).utf8)
    }

    static func literals(in source: String) -> [Literal] {
        var scanner = AppCopyLiteralScanner(source: source)
        scanner.scanCode(stopsAtCloseParen: false)
        return scanner.found
    }

    private static let quote = UInt8(ascii: "\"")
    private static let hash = UInt8(ascii: "#")
    private static let backslash = UInt8(ascii: "\\")
    private static let slash = UInt8(ascii: "/")
    private static let star = UInt8(ascii: "*")
    private static let newline = UInt8(ascii: "\n")
    private static let openParen = UInt8(ascii: "(")
    private static let closeParen = UInt8(ascii: ")")

    private func byte(at offset: Int) -> UInt8? {
        offset < bytes.count ? bytes[offset] : nil
    }

    private mutating func scanCode(stopsAtCloseParen: Bool) {
        var parenDepth = 0
        while index < bytes.count {
            let current = bytes[index]
            let next = byte(at: index + 1)
            if current == Self.slash, next == Self.slash {
                while index < bytes.count, bytes[index] != Self.newline { index += 1 }
                continue
            }
            if current == Self.slash, next == Self.star {
                skipBlockComment()
                continue
            }
            if current == Self.hash {
                var end = index
                while byte(at: end) == Self.hash { end += 1 }
                if byte(at: end) == Self.quote {
                    let hashes = end - index
                    index = end
                    scanString(hashes: hashes)
                    continue
                }
            }
            if current == Self.quote {
                scanString(hashes: 0)
                continue
            }
            switch current {
            case Self.openParen:
                calls.append(nameBeforeOpenParen())
                parenDepth += 1
            case Self.closeParen:
                if stopsAtCloseParen, parenDepth == 0 {
                    index += 1
                    return
                }
                parenDepth -= 1
                _ = calls.popLast()
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                calls.append(nil)
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                _ = calls.popLast()
            case Self.newline:
                line += 1
            default:
                break
            }
            code.append(current)
            index += 1
        }
    }

    private mutating func skipBlockComment() {
        var depth = 0
        while index < bytes.count {
            if bytes[index] == Self.slash, byte(at: index + 1) == Self.star {
                depth += 1
                index += 2
            } else if bytes[index] == Self.star, byte(at: index + 1) == Self.slash {
                depth -= 1
                index += 2
                if depth == 0 { return }
            } else {
                if bytes[index] == Self.newline { line += 1 }
                index += 1
            }
        }
    }

    /// `index` is on the opening quote, after any raw-string hashes.
    private mutating func scanString(hashes: Int) {
        let startLine = line
        let callee = calls.last.flatMap { $0 }
        let isMultiLine = byte(at: index + 1) == Self.quote && byte(at: index + 2) == Self.quote
        index += isMultiLine ? 3 : 1
        var text: [UInt8] = []
        while index < bytes.count {
            let current = bytes[index]
            if current == Self.quote, closes(at: index, isMultiLine: isMultiLine, hashes: hashes) {
                index += (isMultiLine ? 3 : 1) + hashes
                break
            }
            if current == Self.backslash {
                var escape = index + 1
                var seen = 0
                while seen < hashes, byte(at: escape) == Self.hash {
                    seen += 1
                    escape += 1
                }
                if seen == hashes, let escaped = byte(at: escape) {
                    if escaped == Self.openParen {
                        text.append(contentsOf: Array("\\(…)".utf8))
                        index = escape + 1
                        calls.append(nil)
                        scanCode(stopsAtCloseParen: true)
                        _ = calls.popLast()
                        continue
                    }
                    if escaped == Self.newline { line += 1 }
                    text.append(contentsOf: bytes[index...escape])
                    index = escape + 1
                    continue
                }
            }
            if current == Self.newline { line += 1 }
            text.append(current)
            index += 1
        }
        found.append(Literal(line: startLine, text: String(decoding: text, as: UTF8.self), callee: callee))
        code.append(Self.quote)
        code.append(Self.quote)
    }

    private func closes(at offset: Int, isMultiLine: Bool, hashes: Int) -> Bool {
        var next = offset + 1
        if isMultiLine {
            guard byte(at: next) == Self.quote, byte(at: next + 1) == Self.quote else { return false }
            next += 2
        }
        for _ in 0..<hashes {
            guard byte(at: next) == Self.hash else { return false }
            next += 1
        }
        return true
    }

    /// The last dotted component of the name written immediately before an
    /// open parenthesis: `Text(` → "Text", `.accessibilityLabel(` →
    /// "accessibilityLabel", `logger.error(` → "error"; nil for a bare group.
    private func nameBeforeOpenParen() -> String? {
        var end = code.count
        while end > 0, code[end - 1] == UInt8(ascii: " ") || code[end - 1] == UInt8(ascii: "\t") { end -= 1 }
        var start = end
        while start > 0, Self.isNameByte(code[start - 1]) { start -= 1 }
        guard start < end else { return nil }
        let name = String(decoding: code[start..<end], as: UTF8.self)
        let last = name.split(separator: ".").last.map(String.init)
        return last?.isEmpty == false ? last : nil
    }

    private static func isNameByte(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
            || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ".")
    }

    /// Blanks every line inside an `#if DEBUG` branch (keeping the line
    /// count, so reported line numbers stay true). An `#else`/`#elseif` of
    /// such a block is scanned; other `#if` blocks are scanned throughout.
    static func removingDebugBranches(_ source: String) -> String {
        // true: an `#if DEBUG` block, currently in its debug branch;
        // false: an `#if DEBUG` block past its `#else`, or any other block.
        var blocks: [Bool] = []
        var lines: [Substring] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let directive = line.trimmingCharacters(in: .whitespaces)
            if directive.hasPrefix("#if ") || directive == "#if" {
                let condition = directive.dropFirst(3).trimmingCharacters(in: .whitespaces)
                blocks.append(condition == "DEBUG")
                lines.append("")
                continue
            }
            if directive.hasPrefix("#else") || directive.hasPrefix("#elseif") {
                if !blocks.isEmpty { blocks[blocks.count - 1] = false }
                lines.append("")
                continue
            }
            if directive.hasPrefix("#endif") {
                _ = blocks.popLast()
                lines.append("")
                continue
            }
            lines.append(blocks.contains(true) ? "" : line)
        }
        return lines.joined(separator: "\n")
    }
}
