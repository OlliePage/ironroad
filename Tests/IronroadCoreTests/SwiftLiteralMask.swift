import Foundation

/// Reads the app's Swift sources for the source-scan guards
/// (`RoutineTitleCaseScanTests`, `LedgerRowLineLimitScanTests`,
/// `ListLinkIndicatorScanTests`, `MaximumLevelDenominatorScanTests`,
/// `LiftIconScanTests`, `SkillProgressBarScanTests`, `HomeHeadlineTests`;
/// most go through `SwiftCallChain`). The files belong to no SwiftPM target, so they are
/// read straight off disk, locating the repository from `#filePath` as
/// `ReleaseLogFileTests` does.
enum SwiftLiteralMask {
    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Every `.swift` file under `directory` (relative to the repository),
    /// as (repository-relative path, contents), in a stable order.
    static func swiftFiles(under directory: String) throws -> [(path: String, source: String)] {
        let root = repositoryRoot.appendingPathComponent(directory)
        return try FileManager.default.subpathsOfDirectory(atPath: root.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { subpath -> (path: String, source: String) in
                let source = try String(contentsOf: root.appendingPathComponent(subpath), encoding: .utf8)
                return (path: directory + "/" + subpath, source: source)
            }
    }

    static func source(_ path: String) throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The source with every comment replaced by spaces and, unless
    /// `keepingStrings`, every string literal's contents too. Newlines and
    /// UTF-8 offsets are preserved, so positions map back to lines. Code
    /// inside a string interpolation stays code.
    static func mask(_ source: String, keepingStrings: Bool = false) -> [UInt8] {
        let newline = UInt8(ascii: "\n")
        let space = UInt8(ascii: " ")
        let quote = UInt8(ascii: "\"")
        let backslash = UInt8(ascii: "\\")
        let openParen = UInt8(ascii: "(")
        let closeParen = UInt8(ascii: ")")

        let src = Array(source.utf8)
        let n = src.count
        var out = src
        var i = 0
        var inString = false
        // One entry per open `\(`: the depth of ordinary parentheses inside it.
        var interpolations: [Int] = []

        func starts(_ token: String, at j: Int) -> Bool {
            let bytes = Array(token.utf8)
            guard j + bytes.count <= n else { return false }
            return src[j..<(j + bytes.count)].elementsEqual(bytes)
        }
        func blankComment(_ j: Int) {
            if j < n, out[j] != newline { out[j] = space }
        }
        func blankLiteral(_ j: Int) {
            if !keepingStrings { blankComment(j) }
        }

        while i < n {
            let c = src[i]
            if inString {
                if c == backslash, i + 1 < n {
                    let opensInterpolation = src[i + 1] == openParen
                    blankLiteral(i)
                    blankLiteral(i + 1)
                    i += 2
                    if opensInterpolation {
                        interpolations.append(0)
                        inString = false
                    }
                    continue
                }
                if c == quote || c == newline {
                    // A newline here is an unterminated literal: recover.
                    if c == quote { blankLiteral(i) }
                    inString = false
                    i += 1
                    continue
                }
                blankLiteral(i)
                i += 1
                continue
            }
            if starts("//", at: i) {
                while i < n, src[i] != newline {
                    blankComment(i)
                    i += 1
                }
                continue
            }
            if starts("/*", at: i) {
                var depth = 0
                while i < n {
                    if starts("/*", at: i) {
                        depth += 1
                        blankComment(i); blankComment(i + 1)
                        i += 2
                    } else if starts("*/", at: i) {
                        depth -= 1
                        blankComment(i); blankComment(i + 1)
                        i += 2
                        if depth == 0 { break }
                    } else {
                        blankComment(i)
                        i += 1
                    }
                }
                continue
            }
            if starts("#\"", at: i) {
                blankLiteral(i); blankLiteral(i + 1)
                i += 2
                while i < n, !starts("\"#", at: i) {
                    blankLiteral(i)
                    i += 1
                }
                blankLiteral(i); blankLiteral(i + 1)
                i += 2
                continue
            }
            if starts("\"\"\"", at: i) {
                blankLiteral(i); blankLiteral(i + 1); blankLiteral(i + 2)
                i += 3
                while i < n, !starts("\"\"\"", at: i) {
                    blankLiteral(i)
                    i += 1
                }
                blankLiteral(i); blankLiteral(i + 1); blankLiteral(i + 2)
                i += 3
                continue
            }
            if c == quote {
                blankLiteral(i)
                i += 1
                inString = true
                continue
            }
            if let last = interpolations.indices.last {
                if c == openParen {
                    interpolations[last] += 1
                } else if c == closeParen {
                    if interpolations[last] == 0 {
                        interpolations.removeLast()
                        blankLiteral(i)
                        i += 1
                        inString = true
                        continue
                    }
                    interpolations[last] -= 1
                }
            }
            i += 1
        }
        return out
    }

    /// The masked source as text, one entry per line.
    static func maskedLines(_ source: String, keepingStrings: Bool = false) -> [String] {
        String(decoding: mask(source, keepingStrings: keepingStrings), as: UTF8.self)
            .components(separatedBy: "\n")
    }
}
