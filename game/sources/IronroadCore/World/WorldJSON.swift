/// A region or vista document value. Documents hold integers, strings,
/// booleans, null, arrays and string-keyed objects only (W-DET-01); a float
/// never appears, so there is no case for one and the parser rejects one.
public indirect enum WorldJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case string(String)
    case array([WorldJSON])
    case object([String: WorldJSON])

    public subscript(key: String) -> WorldJSON? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    public var intValue: Int? {
        if case .int(let v) = self { return v }
        return nil
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var arrayValue: [WorldJSON]? {
        if case .array(let v) = self { return v }
        return nil
    }

    // MARK: Serialisation (Appendix B)

    /// Canonical form: keys sorted by code point, `,` and `:` with no
    /// whitespace, non-ASCII escaped as lower-case `\uXXXX`, no trailing
    /// newline. What every hash and W-DET-02 compare.
    public var canonicalBytes: [UInt8] {
        var out = ""
        write(to: &out, indent: nil, level: 0)
        return Array(out.utf8)
    }

    /// Committed form: exactly Python's `json.dumps(doc, sort_keys=True,
    /// indent=2, ensure_ascii=True) + "\n"`, the bytes golden files hold.
    public var committedText: String {
        var out = ""
        write(to: &out, indent: "  ", level: 0)
        return out + "\n"
    }

    public var canonicalSHA256: String {
        SHA256.hexDigest(canonicalBytes)
    }

    private func write(to out: inout String, indent: String?, level: Int) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let v): out += String(v)
        case .string(let s): Self.writeString(s, to: &out)
        case .array(let items):
            guard !items.isEmpty else { out += "[]"; return }
            out += "["
            for (index, item) in items.enumerated() {
                if index > 0 { out += "," }
                Self.newline(&out, indent, level + 1)
                item.write(to: &out, indent: indent, level: level + 1)
            }
            Self.newline(&out, indent, level)
            out += "]"
        case .object(let fields):
            guard !fields.isEmpty else { out += "{}"; return }
            out += "{"
            let keys = fields.keys.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
            for (index, key) in keys.enumerated() {
                if index > 0 { out += "," }
                Self.newline(&out, indent, level + 1)
                Self.writeString(key, to: &out)
                out += indent == nil ? ":" : ": "
                fields[key]!.write(to: &out, indent: indent, level: level + 1)
            }
            Self.newline(&out, indent, level)
            out += "}"
        }
    }

    private static func newline(_ out: inout String, _ indent: String?, _ level: Int) {
        guard let indent else { return }
        out += "\n" + String(repeating: indent, count: level)
    }

    /// Python's `ensure_ascii` escaping: `"` and `\` escaped, the five short
    /// control escapes, and everything outside printable ASCII as `\uxxxx`
    /// (UTF-16 surrogate pairs above the BMP).
    private static func writeString(_ s: String, to out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value >= 0x20 && scalar.value <= 0x7E {
                    out.unicodeScalars.append(scalar)
                } else {
                    for unit in String(scalar).utf16 {
                        let hex = String(unit, radix: 16)
                        out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                    }
                }
            }
        }
        out += "\""
    }

    // MARK: Parsing

    public static func parse(_ text: String) throws -> WorldJSON {
        var parser = Parser(scalars: Array(text.unicodeScalars))
        let value = try parser.value()
        parser.skipWhitespace()
        guard parser.index == parser.scalars.count else { throw WorldSpecError.malformed("trailing content") }
        return value
    }

    private struct Parser {
        let scalars: [Unicode.Scalar]
        var index = 0

        mutating func skipWhitespace() {
            while index < scalars.count, [" ", "\n", "\r", "\t"].contains(scalars[index]) { index += 1 }
        }

        mutating func value() throws -> WorldJSON {
            skipWhitespace()
            guard index < scalars.count else { throw WorldSpecError.malformed("unexpected end") }
            switch scalars[index] {
            case "{":
                index += 1
                var fields: [String: WorldJSON] = [:]
                skipWhitespace()
                if peek("}") { index += 1; return .object(fields) }
                repeat {
                    skipWhitespace()
                    let key = try string()
                    skipWhitespace()
                    try expect(":")
                    fields[key] = try value()
                    skipWhitespace()
                } while consume(",")
                try expect("}")
                return .object(fields)
            case "[":
                index += 1
                var items: [WorldJSON] = []
                skipWhitespace()
                if peek("]") { index += 1; return .array(items) }
                repeat {
                    items.append(try value())
                    skipWhitespace()
                } while consume(",")
                try expect("]")
                return .array(items)
            case "\"": return .string(try string())
            case "t": try literal("true"); return .bool(true)
            case "f": try literal("false"); return .bool(false)
            case "n": try literal("null"); return .null
            default: return .int(try integer())
            }
        }

        func peek(_ c: Unicode.Scalar) -> Bool { index < scalars.count && scalars[index] == c }

        mutating func consume(_ c: Unicode.Scalar) -> Bool {
            guard peek(c) else { return false }
            index += 1
            return true
        }

        mutating func expect(_ c: Unicode.Scalar) throws {
            guard consume(c) else { throw WorldSpecError.malformed("expected \(c) at \(index)") }
        }

        mutating func literal(_ word: String) throws {
            for c in word.unicodeScalars { try expect(c) }
        }

        mutating func integer() throws -> Int {
            let start = index
            if peek("-") { index += 1 }
            while index < scalars.count, ("0"..."9").contains(scalars[index]) { index += 1 }
            if peek(".") || peek("e") || peek("E") { throw WorldSpecError.malformed("float in document at \(start)") }
            guard let v = Int(String(String.UnicodeScalarView(scalars[start..<index]))) else {
                throw WorldSpecError.malformed("bad number at \(start)")
            }
            return v
        }

        mutating func string() throws -> String {
            try expect("\"")
            var units: [UInt16] = []
            while index < scalars.count, scalars[index] != "\"" {
                let c = scalars[index]
                index += 1
                guard c == "\\" else { units.append(contentsOf: String(c).utf16); continue }
                guard index < scalars.count else { break }
                let e = scalars[index]
                index += 1
                switch e {
                case "n": units.append(0x0A)
                case "r": units.append(0x0D)
                case "t": units.append(0x09)
                case "b": units.append(0x08)
                case "f": units.append(0x0C)
                case "u":
                    guard index + 4 <= scalars.count,
                          let unit = UInt16(String(String.UnicodeScalarView(scalars[index..<index + 4])), radix: 16)
                    else { throw WorldSpecError.malformed("bad \\u escape") }
                    units.append(unit)
                    index += 4
                default: units.append(contentsOf: String(e).utf16)
                }
            }
            try expect("\"")
            return String(decoding: units, as: UTF16.self)
        }
    }
}
