import Foundation

/// Where a grouped figure ("2,547", "+16,435") can come from, for
/// `HouseNumberCommaScanTests`. A figure rarely reaches a `Text` straight from
/// `XPFormat`: it is usually formatted into a computed property, a helper, a
/// struct field or a function parameter first. This follows those routes over
/// the masked sources (comments and string literals blanked, code inside
/// interpolations kept).
///
/// - A **formatter** is `XPFormat.`, `CountFormat.`, a number `.formatted(`,
///   a grouping `format:` style, `NumberFormatter` or `groupingSeparator`.
/// - A **producer** is a text-valued declaration (a function returning
///   `String`, or a property typed `String` or inferred from its initialiser)
///   whose body uses a formatter or another producer, followed to a fixed
///   point. It is matched by its qualified name anywhere
///   (`SkillLiftsPresentation.volume(`, `PhoneLogFormat.number(`), and by its
///   bare name in its own file (`signedAmountText`, `xpValueText`).
/// - A **parameter** of type `String` is a producer in its own file when any
///   call of its function there passes a produced value (`countColumn(value)`
///   fed `SkillLiftsPresentation.count(…)`).
/// - A **field** is a producer when a labelled argument or a `self.`
///   assignment gives it a formatted value. In its own file any field name
///   counts (`value: PhoneLogFormat.number(x)` taints `metric.value`); across
///   files only a distinctive name declared `String` beside the assignment
///   (`countText: count(n)` taints `row.countText`), so a generic name such
///   as `title` or `value` does not taint the whole app.
///
/// Views and other values are not followed: a view that formats a figure for
/// its own `numberText` does not taint its callers. What is missed: an
/// unqualified call to a producer declared in another file, and a font set
/// on a parent container.
struct GroupedFigureFlow {
    private(set) var qualified: Set<String> = []
    private(set) var fields: Set<String> = []
    private(set) var local: [String: Set<String>] = [:]

    static let formatter = try! NSRegularExpression(pattern:
        #"\bXPFormat\.|\bCountFormat\.|\.formatted\((?!\s*(?:date:|\.dateTime|\.relative|\.iso8601))|\bformat:\s*\.(?![^\n]*grouping\(\.never\))|\bNumberFormatter\b|\bgroupingSeparator\b"#)
    private static let declaration = try! NSRegularExpression(pattern: #"\b(func|var|let)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
    private static let typeDeclaration = try! NSRegularExpression(
        pattern: #"\b(?:struct|enum|class|actor|extension)\s+([A-Za-z_][A-Za-z0-9_.]*)"#)
    private static let label = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.?])([a-z][A-Za-z0-9_]*):(?!:)"#)
    private static let selfAssignment = try! NSRegularExpression(pattern: #"\bself\.([A-Za-z_][A-Za-z0-9_]*)\s*=(?!=)"#)
    /// An optional `Type.` qualifier, an optional bare `.`, a name, and
    /// whether a call follows.
    private static let reference = try! NSRegularExpression(
        pattern: #"(?:\b([A-Z][A-Za-z0-9_]*)\.|(\.))?\b([A-Za-z_][A-Za-z0-9_]*)\b(\s*\()?"#)
    /// Names too common to follow from one file into every other. Beside a
    /// text of that name there is a number (`xp`), a case (`.standing`,
    /// `.named(`) or a word, and the name says nothing of which it is.
    private static let generic: Set<String> = [
        "value", "text", "title", "name", "label", "detail", "message", "subtitle", "headline",
        "caption", "body", "description", "summary", "line", "note", "status", "kind", "id", "workoutID",
        "xp", "named", "standing",
    ]

    /// Producers that are not followed. A set's distance goes into the line of
    /// a set, whose names in that file (`load`, `size`, `minutes`) belong to
    /// every other line as well: followed, it taints Home and the Log.
    /// `trainWordSites` holds the views that draw it.
    private static let held: Set<String> = ["WorkoutLogCopy.metres"]

    struct Declaration {
        let kind: String
        let name: String
        let type: String?
        let body: String
        let parameters: [String]
        let isText: Bool
    }

    struct File {
        let path: String
        let code: String
        let declarations: [Declaration]
        let stringFields: Set<String>
    }

    init(sources: [(path: String, source: String)]) {
        let files = sources.map { file -> File in
            let code = String(decoding: SwiftLiteralMask.mask(file.source), as: UTF8.self)
            let declarations = Self.declarations(in: code)
            let stringFields = Set(declarations.filter { $0.kind != "func" && $0.isText }.map(\.name))
            return File(path: file.path, code: code, declarations: declarations, stringFields: stringFields)
        }
        for _ in 0..<10 {
            let before = (qualified, fields, local)
            for file in files { absorb(file) }
            if before == (qualified, fields, local) { break }
        }
    }

    /// Whether `expression`, written in `path`, can carry a grouped figure.
    func taints(_ raw: String, in path: String) -> Bool {
        let expression = Self.withoutDrawnFigures(raw)
        if Self.matches(Self.formatter, expression) { return true }
        let names = local[path] ?? []
        let range = NSRange(expression.startIndex..., in: expression)
        for match in Self.reference.matches(in: expression, range: range) {
            guard let nameRange = Range(match.range(at: 3), in: expression) else { continue }
            let name = String(expression[nameRange])
            if let typeRange = Range(match.range(at: 1), in: expression) {
                if qualified.contains("\(expression[typeRange]).\(name)") { return true }
            } else if match.range(at: 2).location != NSNotFound {
                if names.contains(name) || fields.contains(name) { return true }
            } else if names.contains(name) {
                return true
            }
        }
        return false
    }

    private mutating func absorb(_ file: File) {
        var names = local[file.path] ?? []
        for declaration in file.declarations where declaration.isText && !Self.held.contains("\(declaration.type ?? "").\(declaration.name)") && taints(declaration.body, in: file.path) {
            names.insert(declaration.name)
            if let type = declaration.type { qualified.insert("\(type).\(declaration.name)") }
        }
        local[file.path] = names
        for (name, value) in Self.labelledValues(in: file.code) where taints(value, in: file.path) {
            names.insert(name)
            if file.stringFields.contains(name), !Self.generic.contains(name) { fields.insert(name) }
        }
        for declaration in file.declarations where declaration.kind == "func" && !declaration.parameters.isEmpty {
            if Self.callArguments(of: declaration.name, in: file.code).contains(where: { taints($0, in: file.path) }) {
                names.formUnion(declaration.parameters)
            }
        }
        local[file.path] = names
    }

    // MARK: - Reading the masked source

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The text with every `numberText(…)` call removed: a figure that goes
    /// through it already draws the pixel comma, so it carries no taint.
    static func withoutDrawnFigures(_ text: String) -> String {
        guard text.contains("numberText(") else { return text }
        var result = ""
        var rest = Substring(text)
        while let found = rest.range(of: "numberText(") {
            result += rest[..<found.lowerBound]
            var depth = 1
            var end = found.upperBound
            while end < rest.endIndex, depth > 0 {
                if rest[end] == "(" { depth += 1 }
                if rest[end] == ")" { depth -= 1 }
                end = rest.index(after: end)
            }
            rest = rest[end...]
        }
        return result + rest
    }

    static func declarations(in code: String) -> [Declaration] {
        let bytes = Array(code.utf8)
        let types = typeRanges(in: code, bytes: bytes)
        let range = NSRange(code.startIndex..., in: code)
        return declaration.matches(in: code, range: range).compactMap { match in
            guard let kindRange = Range(match.range(at: 1), in: code),
                  let nameRange = Range(match.range(at: 2), in: code) else { return nil }
            let start = code.utf8.distance(from: code.utf8.startIndex, to: kindRange.lowerBound)
            let afterName = code.utf8.distance(from: code.utf8.startIndex, to: nameRange.upperBound)
            let end = bodyEnd(from: afterName, in: bytes)
            let body = String(decoding: bytes[start..<end], as: UTF8.self)
            let kind = String(code[kindRange])
            let afterNameText = String(decoding: bytes[afterName..<end], as: UTF8.self)
            let isText: Bool
            if kind == "func" {
                let signature = afterNameText.prefix { $0 != "{" }
                isText = signature.range(of: #"->\s*String\b"#, options: .regularExpression) != nil
            } else if afterNameText.range(of: #"^\s*:\s*String\b"#, options: .regularExpression) != nil {
                isText = true
            } else if let equals = afterNameText.range(of: #"^\s*=\s*"#, options: .regularExpression) {
                // An untyped initialiser is text only when it plainly is: a
                // string literal or a formatter call. `let dx = a - b` is not
                // followed, or one tainted name would spread through
                // arithmetic across the file.
                let initialiser = afterNameText[equals.upperBound...]
                isText = initialiser.hasPrefix("\"") || matches(formatter, String(initialiser))
            } else {
                isText = false
            }
            let type = types.filter { $0.range.contains(start) }.min { $0.range.count < $1.range.count }?.name
            return Declaration(kind: kind, name: String(code[nameRange]), type: type, body: body,
                               parameters: kind == "func" ? stringParameters(in: body) : [], isText: isText)
        }
    }

    /// Each type's (last name component, byte range of its braces).
    private static func typeRanges(in code: String, bytes: [UInt8]) -> [(name: String, range: Range<Int>)] {
        typeDeclaration.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let nameRange = Range(match.range(at: 1), in: code) else { return nil }
            var i = code.utf8.distance(from: code.utf8.startIndex, to: nameRange.upperBound)
            while i < bytes.count, bytes[i] != UInt8(ascii: "{"), bytes[i] != UInt8(ascii: "}") { i += 1 }
            guard i < bytes.count, bytes[i] == UInt8(ascii: "{") else { return nil }
            let open = i
            var braces = 0
            while i < bytes.count {
                if bytes[i] == UInt8(ascii: "{") { braces += 1 }
                if bytes[i] == UInt8(ascii: "}") {
                    braces -= 1
                    if braces == 0 { break }
                }
                i += 1
            }
            let name = String(code[nameRange]).split(separator: ".").last.map(String.init) ?? ""
            return (name, open..<min(i + 1, bytes.count))
        }
    }

    /// The end of a declaration that starts before `index`: its balanced
    /// `{…}` block if one opens before the statement ends, otherwise the end
    /// of the statement (a line that the next does not continue).
    private static func bodyEnd(from index: Int, in bytes: [UInt8]) -> Int {
        var depth = 0
        var i = index
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: "("), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: ")"), UInt8(ascii: "]"): depth -= 1
            case UInt8(ascii: "{") where depth <= 0:
                var braces = 0
                while i < bytes.count {
                    if bytes[i] == UInt8(ascii: "{") { braces += 1 }
                    if bytes[i] == UInt8(ascii: "}") {
                        braces -= 1
                        if braces == 0 { return i + 1 }
                    }
                    i += 1
                }
                return bytes.count
            case UInt8(ascii: "}") where depth <= 0:
                return i
            case UInt8(ascii: "\n") where depth <= 0:
                if !continues(after: i, in: bytes) { return i }
            default:
                break
            }
            i += 1
        }
        return bytes.count
    }

    /// Whether the statement carries on past the newline at `index`: the
    /// line ended in an operator, or the next line starts with one.
    private static func continues(after index: Int, in bytes: [UInt8]) -> Bool {
        var back = index - 1
        while back >= 0, bytes[back] == UInt8(ascii: " ") || bytes[back] == UInt8(ascii: "\t") { back -= 1 }
        if back >= 0, "=,(?:+&|".utf8.contains(bytes[back]) { return true }
        var next = index + 1
        while next < bytes.count, bytes[next] == UInt8(ascii: " ") || bytes[next] == UInt8(ascii: "\t") { next += 1 }
        guard next < bytes.count else { return false }
        return ".?:+&|".utf8.contains(bytes[next])
    }

    /// Parameter names of type `String` in a function's signature.
    private static func stringParameters(in body: String) -> [String] {
        guard let open = body.firstIndex(of: "("), let close = body[open...].firstIndex(of: ")") else { return [] }
        return body[body.index(after: open)..<close]
            .split(separator: ",")
            .compactMap { parameter in
                let parts = parameter.split(separator: ":", maxSplits: 1)
                guard parts.count == 2,
                      parts[1].trimmingCharacters(in: .whitespaces).hasPrefix("String") else { return nil }
                return parts[0].split(separator: " ").last.map(String.init)
            }
    }

    /// `label: value` pairs and `self.field = value` assignments.
    private static func labelledValues(in code: String) -> [(String, String)] {
        var result: [(String, String)] = []
        for regex in [label, selfAssignment] {
            for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let nameRange = Range(match.range(at: 1), in: code),
                      let whole = Range(match.range, in: code) else { continue }
                result.append((String(code[nameRange]), expression(from: whole.upperBound, in: code)))
            }
        }
        return result
    }

    /// The expression starting at `start`, up to a `,` or closing bracket at
    /// its own depth, or the end of its line.
    private static func expression(from start: String.Index, in code: String) -> String {
        var depth = 0
        var end = start
        while end < code.endIndex {
            let character = code[end]
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) {
                if depth == 0 { break }
                depth -= 1
            }
            if depth == 0, character == "," || character == "\n" { break }
            end = code.index(after: end)
        }
        return String(code[start..<end])
    }

    /// The argument lists of every call to `name(` in `code`. Where the
    /// function is declared is not one: its own parameters feed it nothing.
    private static func callArguments(of name: String, in code: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "(?<!func )(?<![A-Za-z0-9_])\(NSRegularExpression.escapedPattern(for: name))\\(") else { return [] }
        return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let range = Range(match.range, in: code) else { return nil }
            var depth = 1
            var end = range.upperBound
            while end < code.endIndex, depth > 0 {
                if code[end] == "(" { depth += 1 }
                if code[end] == ")" { depth -= 1 }
                end = code.index(after: end)
            }
            return String(code[range.upperBound..<end])
        }
    }
}
