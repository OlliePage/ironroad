import Foundation

/// Reads and writes `qa/data/qa.env`, the one file where the QA webhook
/// secret, read key and app write key live on disk, so the QA server (which
/// reads them at start-up) and `ironroad-qa` (which reads and rewrites them
/// on `reset`) can never disagree about the credential that authenticates
/// one to the other.
///
/// The format is deliberately minimal: one `KEY=value` assignment per line,
/// `#`-prefixed comments, blank lines ignored, no quoting, no escaping, no
/// interpolation. The value is everything after the first `=`, taken
/// verbatim — a webhook secret can and does contain a space
/// (`Bearer <token>`), so trimming or tokenising the remainder would corrupt
/// it.
///
/// Every parse failure below is diagnosed by line number or by the variable
/// name that failed to validate, never by the value that followed it, since
/// that value may be one of the credentials this file exists to hold.
public enum QAEnvironmentFile {

    /// Why `parse` could not turn a line of the file into a `KEY=value` pair.
    public enum FileError: Error, Equatable, CustomStringConvertible, Sendable {
        /// Line `number` contains no `=`, so it cannot be split into a key
        /// and a value. `text` is the offending line, kept on the error for
        /// a caller that wants to inspect it directly, but `description`
        /// never repeats it: a line with no `=` is exactly what a credential
        /// pasted without its `KEY=` prefix looks like, so printing it back
        /// would put that value in a log or a terminal.
        case malformedLine(number: Int, text: String)
        /// Line `number` assigns to `key`, but `key` does not match
        /// `keyPattern`. Naming `key` in `description` is *not* automatic —
        /// see `isEchoable(_:)` — because `key` is only guaranteed to be the
        /// text before the first `=` on that line, and the first `=` in a
        /// pasted credential is not guaranteed to be near the front: a
        /// base64 secret's only `=` is its trailing padding, so splitting on
        /// it hands almost the entire secret to this case as `key`.
        case invalidKey(number: Int, key: String)

        public var description: String {
            switch self {
            case let .malformedLine(number, _):
                return "Line \(number) of the QA environment file has no '=' and cannot be "
                    + "parsed as KEY=value."
            case let .invalidKey(number, key):
                // Trimmed only at the ends, so a stray leading or trailing
                // space (a realistic typo: "KEY =value") does not by itself
                // disqualify `key` from being named — but a space anywhere
                // in the *middle* survives the trim and still fails
                // `isEchoable`, which is what keeps `Bearer abc123=…` out.
                let trimmedKey = key.trimmingCharacters(in: .whitespaces)
                guard QAEnvironmentFile.isEchoable(trimmedKey) else {
                    return "Line \(number) of the QA environment file does not begin with a "
                        + "valid variable name."
                }
                return "Line \(number) of the QA environment file assigns to "
                    + "\"\(trimmedKey)\", which is not a valid variable name (expected to "
                    + "match \(keyPattern))."
            }
        }
    }

    /// Why `render` could not turn `values` into text `parse` would read
    /// back as the same dictionary.
    public enum RenderError: Error, Equatable, CustomStringConvertible, Sendable {
        /// The key stored under this name does not match `keyPattern`, so a
        /// rendered line for it could not be told apart from a comment or
        /// blank line — or from a different key entirely — by `parse`.
        case invalidKey(key: String)
        /// The value stored under `key` contains a newline. Rendering it
        /// unmodified would synthesise extra lines that `parse` would read
        /// back as if they had been present in the original input — so
        /// `render` refuses rather than silently producing a file that
        /// parses to something other than `values`. The value itself is
        /// never named here, only the key it was stored under.
        case valueContainsNewline(key: String)

        public var description: String {
            switch self {
            case let .invalidKey(key):
                return "Cannot render \"\(key)\" to the QA environment file: it is not a valid "
                    + "variable name (expected to match \(QAEnvironmentFile.keyPattern))."
            case let .valueContainsNewline(key):
                return "Cannot render the value stored under \"\(key)\" to the QA environment "
                    + "file: it contains a newline, which the line-based format cannot hold."
            }
        }
    }

    /// The prefix that marks a whole line as a comment; `parse` ignores any
    /// line that starts with it once surrounding whitespace is trimmed.
    public static let commentPrefix = "#"

    /// The shape a variable name must match: an uppercase letter or
    /// underscore, then any number of uppercase letters, digits or
    /// underscores — the `SCREAMING_SNAKE_CASE` every credential and setting
    /// in this file already uses.
    public static let keyPattern = "^[A-Z_][A-Z0-9_]*$"

    /// The shape a candidate key must match before `FileError.invalidKey`'s
    /// `description` will name it: a letter or underscore, then up to 30
    /// more letters, digits, underscores or hyphens (so realistic typos like
    /// `readApiKey`, `READ-API-KEY` or a trailing stray space still get
    /// named). The 31-character ceiling is not arbitrary: every credential
    /// this codebase accepts is validated elsewhere to be at least 32
    /// characters long — `ServerConfiguration.fromEnvironment`'s
    /// `READ_API_KEY`/`APP_WRITE_API_KEY` checks and
    /// `WebhookAuthenticator.validateSecretStrength`'s webhook-secret check
    /// all require `count >= 32` — so nothing 31 characters or shorter can
    /// be a credential this system would ever accept. This does not make a
    /// short string "definitely safe"; it only rules out the specific,
    /// confirmed leak of a long pasted credential being echoed back.
    private static let echoableKeyPattern = "^[A-Za-z_][A-Za-z0-9_-]{0,30}$"

    /// Parses `KEY=value` lines out of `contents`. A line that is blank once
    /// trimmed, or that starts with `commentPrefix` once trimmed, is
    /// ignored. Every other line must contain `=`; the text before the
    /// first `=` must match `keyPattern`. The value is everything after
    /// that `=`, unmodified — no quoting, no escaping, no interpolation, so
    /// a value may itself contain `=` or leading and trailing spaces.
    ///
    /// Lines are split on `\n` alone, then a single trailing `\r` is
    /// stripped from each one, so a file saved with CRLF line endings reads
    /// identically to the same file saved with LF alone: neither a `\r`
    /// leaking into the last value on a line, nor a CRLF-only blank line
    /// being mistaken for `malformedLine`, nor a shift in reported line
    /// numbers (splitting on `\r\n` as a character set would insert a spurious
    /// empty element between the `\r` and the `\n` of every line and throw
    /// numbering off).
    public static func parse(_ contents: String) throws -> [String: String] {
        var values: [String: String] = [:]

        let rawLines = contents.components(separatedBy: "\n")
        for (index, rawLine) in rawLines.enumerated() {
            let number = index + 1
            var line = rawLine
            if line.hasSuffix("\r") {
                line.removeLast()
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix(commentPrefix) {
                continue
            }

            guard let equalsIndex = line.firstIndex(of: "=") else {
                throw FileError.malformedLine(number: number, text: line)
            }

            let key = String(line[line.startIndex..<equalsIndex])
            guard isValidKey(key) else {
                throw FileError.invalidKey(number: number, key: key)
            }

            let value = String(line[line.index(after: equalsIndex)...])
            values[key] = value
        }

        return values
    }

    /// Layers `fileValues` beneath `environment`: a key already present in
    /// `environment` — even one set to an empty string — is left exactly as
    /// it is, since a key's presence, not the truthiness of its value, is
    /// what "already set" means. Only a key `environment` does not carry at
    /// all is taken from `fileValues`.
    public static func merge(
        fileValues: [String: String],
        into environment: [String: String]
    ) -> [String: String] {
        var merged = environment
        for (key, value) in fileValues where merged[key] == nil {
            merged[key] = value
        }
        return merged
    }

    /// Reads and parses `file`, then merges it beneath `environment` (see
    /// `merge`). A `file` that does not exist on disk is not an error: QA
    /// can run from real environment variables alone, so this returns
    /// `environment` unchanged in that case.
    public static func load(
        from file: URL,
        into environment: [String: String]
    ) throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return environment
        }

        let contents = try String(contentsOf: file, encoding: .utf8)
        let fileValues = try parse(contents)
        return merge(fileValues: fileValues, into: environment)
    }

    /// Renders `values` as sorted `KEY=value` lines with a trailing newline
    /// — the exact format `parse` reads back, and what `write` and
    /// `ironroad-qa reset` put in the file. An empty `values` renders to an
    /// empty string.
    ///
    /// Every key must match `keyPattern` and every value must contain no
    /// newline, so that `parse(try render(values)) == values` always holds
    /// — a key `parse` would reject, or a value that would smuggle in extra
    /// lines, is refused here rather than silently written to the one file
    /// this rig treats as the source of truth for its credentials.
    public static func render(_ values: [String: String]) throws -> String {
        let sortedPairs = values.sorted { $0.key < $1.key }
        guard !sortedPairs.isEmpty else {
            return ""
        }

        var lines: [String] = []
        lines.reserveCapacity(sortedPairs.count)
        for (key, value) in sortedPairs {
            guard isValidKey(key) else {
                throw RenderError.invalidKey(key: key)
            }
            guard !value.contains("\n") else {
                throw RenderError.valueContainsNewline(key: key)
            }
            lines.append("\(key)=\(value)")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// Renders `values` (see `render`) and writes the result to `file`,
    /// creating its parent directory first. The write is atomic
    /// (`Data.write(options: .atomic)`, the same pattern used by
    /// `QAClock.persist` and `FixtureStash.store`), and — because `file`
    /// holds the webhook secret, read key and app write key — its POSIX
    /// permission bits are then set to `0o600` (owner read/write only) so
    /// it never lands at the process umask's default (typically `0644`,
    /// world-readable). An atomic write replaces the file's inode, so the
    /// permission bits from a previous write do not carry over: they are
    /// set again after every call, not only on first creation.
    public static func write(_ values: [String: String], to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let rendered = try render(values)
        try Data(rendered.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: file.path
        )
    }

    /// Whether `key` matches `keyPattern` in its entirety, not merely
    /// somewhere within it. Uses `range(of:options:.regularExpression)`
    /// rather than a Swift regex literal, matching the same choice and
    /// reasoning as `FixtureReplayTests`'s timestamp check: it depends only
    /// on `NSRegularExpression`, which both Darwin's and Linux's Foundation
    /// implement.
    private static func isValidKey(_ key: String) -> Bool {
        matchesEntirely(key, pattern: keyPattern)
    }

    /// Whether `key` is safe for `FileError.invalidKey.description` to name
    /// — see `echoableKeyPattern` for why this is a distinct, looser check
    /// from `isValidKey`, and why its length bound is the load-bearing part.
    private static func isEchoable(_ key: String) -> Bool {
        matchesEntirely(key, pattern: echoableKeyPattern)
    }

    /// Whether `text` matches `pattern` in its entirety, not merely
    /// somewhere within it.
    private static func matchesEntirely(_ text: String, pattern: String) -> Bool {
        guard let range = text.range(of: pattern, options: .regularExpression) else {
            return false
        }
        return range == text.startIndex..<text.endIndex
    }
}
