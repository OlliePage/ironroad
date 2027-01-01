import Foundation

/// Reads the app's Swift sources for the source-scan guards
/// (`RoutineTitleCaseScanTests`, `LedgerRowLineLimitScanTests`,
/// `ListLinkIndicatorScanTests`, `MaximumLevelDenominatorScanTests`,
/// `LiftIconScanTests`, `HomeHeadlineTests`;
/// most go through `SwiftCallChain`). The files belong to no SwiftPM target, so they are
/// read straight off disk, locating the repository from `#filePath` as
/// `ReleaseLogFileTests` does.
enum SwiftLiteralMask {
    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    // The checkout is fixed for a test run. Only the complete app tree is shared.
    // A new process gets a fresh snapshot, and read failures reach every caller.
    private static let appFiles = Result { try readFiles(under: "app/sources") }

    /// App code checked for backups and player isolation. Keep the strings that
    /// name files and settings, leaving out pages opened only by tests or reviews.
    static let playerFiles = Result {
        try appFiles.get()
            .filter { !$0.path.contains(#/(?:Proof|Fixture|Demo|Review|Samples|Practice|Scripted)\w*\.swift$/#) }
            .map { file in
                (path: file.path, name: String(file.path.split(separator: "/").last?.dropLast(".swift".count) ?? ""),
                 code: String(decoding: mask(file.source, keepingStrings: true), as: UTF8.self))
            }
    }

    /// Every `.swift` file under `directory` (relative to the repository),
    /// as (repository-relative path, contents), in a stable order.
    static func swiftFiles(under directory: String) throws -> [(path: String, source: String)] {
        if directory == "app/sources" { return try appFiles.get() }
        return try readFiles(under: directory)
    }

    private static func readFiles(under directory: String) throws -> [(path: String, source: String)] {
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
        let both = masks(source)
        return keepingStrings ? both.withStrings : both.code
    }

    private static let lineComment = Array("//".utf8)
    private static let blockOpen = Array("/*".utf8)
    private static let blockClose = Array("*/".utf8)
    private static let rawOpen = Array("#\"".utf8)
    private static let rawClose = Array("\"#".utf8)
    private static let tripleQuote = Array("\"\"\"".utf8)

    /// Both masks from one pass: `code` blanks comments and string contents,
    /// `withStrings` blanks comments only. The scan guards read every app
    /// file this way, so the pass compares against pre-built token bytes
    /// rather than re-encoding a token at every position.
    static func masks(_ source: String) -> (code: [UInt8], withStrings: [UInt8]) {
        let newline = UInt8(ascii: "\n")
        let space = UInt8(ascii: " ")
        let quote = UInt8(ascii: "\"")
        let backslash = UInt8(ascii: "\\")
        let openParen = UInt8(ascii: "(")
        let closeParen = UInt8(ascii: ")")

        let src = Array(source.utf8)
        let n = src.count
        var code = src
        var withStrings = src
        var i = 0
        var inString = false
        // One entry per open `\(`: the depth of ordinary parentheses inside it.
        var interpolations: [Int] = []

        func starts(_ bytes: [UInt8], at j: Int) -> Bool {
            guard j + bytes.count <= n else { return false }
            for k in bytes.indices where src[j + k] != bytes[k] { return false }
            return true
        }
        func blankComment(_ j: Int) {
            if j < n, src[j] != newline {
                code[j] = space
                withStrings[j] = space
            }
        }
        func blankLiteral(_ j: Int) {
            if j < n, src[j] != newline { code[j] = space }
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
            if starts(lineComment, at: i) {
                while i < n, src[i] != newline {
                    blankComment(i)
                    i += 1
                }
                continue
            }
            if starts(blockOpen, at: i) {
                var depth = 0
                while i < n {
                    if starts(blockOpen, at: i) {
                        depth += 1
                        blankComment(i); blankComment(i + 1)
                        i += 2
                    } else if starts(blockClose, at: i) {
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
            if starts(rawOpen, at: i) {
                blankLiteral(i); blankLiteral(i + 1)
                i += 2
                while i < n, !starts(rawClose, at: i) {
                    blankLiteral(i)
                    i += 1
                }
                blankLiteral(i); blankLiteral(i + 1)
                i += 2
                continue
            }
            if starts(tripleQuote, at: i) {
                blankLiteral(i); blankLiteral(i + 1); blankLiteral(i + 2)
                i += 3
                while i < n, !starts(tripleQuote, at: i) {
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
        return (code, withStrings)
    }

    /// The masked source as text, one entry per line.
    static func maskedLines(_ source: String, keepingStrings: Bool = false) -> [String] {
        lines(mask(source, keepingStrings: keepingStrings))
    }

    static func lines(_ masked: [UInt8]) -> [String] {
        String(decoding: masked, as: UTF8.self).components(separatedBy: "\n")
    }
}
