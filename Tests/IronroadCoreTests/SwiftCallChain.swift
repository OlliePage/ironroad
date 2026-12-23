import Foundation

/// Finds every call to a named view (`Text`, `NavigationLink`) in code, and
/// the expression it heads: its balanced argument list, trailing closures
/// (`{ } label: { }` included) and the `.modifier(…)` chain applied directly
/// to it, however many lines that takes. Reads `SwiftLiteralMask`ed source, so
/// comments and string contents never count and a modifier written in a
/// comment is not seen. A font or limit set on a parent container is outside
/// the expression and is not seen either; the scans that use this say so.
enum SwiftCallChain {
    struct Modifier {
        let name: String
        /// The text between the modifier's parentheses (empty if it has none).
        let arguments: String
    }

    struct Call {
        /// 1-based line of the call's name.
        let line: Int
        /// The text between the call's own parentheses (empty if it has none).
        let arguments: String
        let modifiers: [Modifier]
        /// The masked text of the call and its closures, before any modifier.
        let content: String
        /// The masked text of the whole expression, for substring checks.
        let expression: String

        func hasModifier(_ name: String) -> Bool { modifiers.contains { $0.name == name } }
    }

    /// Every call of `name(` or `name {` in `source`, in order. `name` must
    /// stand alone (`Text(` is not matched inside `RichText(`).
    static func calls(named name: String, in source: String) -> [Call] {
        let code = SwiftLiteralMask.mask(source)
        let token = Array(name.utf8)
        var calls: [Call] = []
        var i = 0
        while i + token.count <= code.count {
            guard code[i..<(i + token.count)].elementsEqual(token),
                  i == 0 || !isIdentifier(code[i - 1]),
                  i + token.count == code.count || !isIdentifier(code[i + token.count]) else {
                i += 1
                continue
            }
            // `Foo.Text(` and `x.NavigationLink` are other things, not the view.
            if i > 0, code[i - 1] == UInt8(ascii: ".") {
                i += 1
                continue
            }
            let line = code[0..<i].reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
            var j = skip(code, from: i + token.count, newlines: false)
            var arguments = ""
            if at(code, j, "(") {
                let end = closing(code, from: j)
                arguments = text(code, j + 1, max(j + 1, end - 1))
                j = end
            }
            let trailing = skip(code, from: j, newlines: false)
            if at(code, trailing, "{") {
                j = closing(code, from: trailing)
                // Labelled trailing closures: `} label: { ... }`.
                while true {
                    let label = skip(code, from: j, newlines: true)
                    let labelEnd = identifierEnd(code, from: label)
                    guard labelEnd > label else { break }
                    let colon = skip(code, from: labelEnd, newlines: true)
                    guard at(code, colon, ":") else { break }
                    let brace = skip(code, from: colon + 1, newlines: true)
                    guard at(code, brace, "{") else { break }
                    j = closing(code, from: brace)
                }
            }
            let contentEnd = j
            var modifiers: [Modifier] = []
            while true {
                let dot = skip(code, from: j, newlines: true)
                guard at(code, dot, "."), dot + 1 < code.count, isIdentifierStart(code[dot + 1]) else { break }
                let nameEnd = identifierEnd(code, from: dot + 1)
                let modifierName = text(code, dot + 1, nameEnd)
                j = nameEnd
                var modifierArguments = ""
                var next = skip(code, from: j, newlines: false)
                if at(code, next, "(") {
                    let end = closing(code, from: next)
                    modifierArguments = text(code, next + 1, max(next + 1, end - 1))
                    j = end
                    next = skip(code, from: j, newlines: false)
                }
                if at(code, next, "{") { j = closing(code, from: next) }
                modifiers.append(Modifier(name: modifierName, arguments: modifierArguments))
            }
            calls.append(Call(line: line, arguments: arguments, modifiers: modifiers,
                              content: text(code, i, contentEnd), expression: text(code, i, j)))
            i += token.count
        }
        return calls
    }

    private static func text(_ code: [UInt8], _ from: Int, _ to: Int) -> String {
        String(decoding: code[from..<min(to, code.count)], as: UTF8.self)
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

    /// The index just past the bracket that closes the one at `start`. Strings
    /// and comments are already blanked, so every bracket seen is code.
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
