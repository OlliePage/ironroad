import Foundation

/// Reads and writes `tools/qa/data/qa.env`, the one file where the QA webhook
/// secret, read key, app write key and notification write key live on
/// disk, so the QA server (which reads them at start-up) and `ironroad-qa`
/// (which reads and rewrites them on `reset`) can never disagree about the
/// credential that authenticates one to the other.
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
        /// `keyPattern`. `key` is only guaranteed to be the text before the
        /// first `=` on that line, and the first `=` in a pasted credential
        /// is not guaranteed to be near the front — a base64 secret's only
        /// `=` is its trailing padding, so splitting on it hands almost the
        /// entire secret to this case as `key` — so `description` never
        /// names `key` itself. See `recognisedVariableName(matching:)` for
        /// what it names instead.
        case invalidKey(number: Int, key: String)

        public var description: String {
            switch self {
            case let .malformedLine(number, _):
                return "Line \(number) of the QA environment file has no '=' and cannot be "
                    + "parsed as KEY=value."
            case let .invalidKey(number, key):
                guard let recognisedName = QAEnvironmentFile.recognisedVariableName(matching: key)
                else {
                    let recognisedNames = QAEnvironmentFile.knownVariableNames.sorted()
                        .joined(separator: ", ")
                    // "this diagnostic knows about", not "this file accepts":
                    // any syntactically valid SCREAMING_SNAKE_CASE key
                    // parses and stores without complaint whether or not it
                    // is on this list — the list only bounds what a typo can
                    // be corrected against, not what the file may hold.
                    return "Line \(number) of the QA environment file does not look like any "
                        + "variable name this diagnostic knows about. Known names: "
                        + "\(recognisedNames)."
                }
                return "Line \(number) of the QA environment file looks like it means to "
                    + "assign \"\(recognisedName)\", but is not spelled exactly that "
                    + "(expected to match \(keyPattern))."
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
        /// The value stored under `key` contains a `\n` or a `\r`. Rendering
        /// it unmodified would either synthesise extra lines `parse` would
        /// read back as if they had been present in the original input, or
        /// — for a lone `\r` — leave a character `parse` strips as a CRLF
        /// line ending silently stuck to the wrong value. Either way,
        /// `render` refuses rather than silently producing a file that
        /// parses to something other than `values`. The value itself is
        /// never named here, only the key it was stored under.
        case valueContainsLineBreak(key: String)

        public var description: String {
            switch self {
            case let .invalidKey(key):
                return "Cannot render \"\(key)\" to the QA environment file: it is not a valid "
                    + "variable name (expected to match \(QAEnvironmentFile.keyPattern))."
            case let .valueContainsLineBreak(key):
                return "Cannot render the value stored under \"\(key)\" to the QA environment "
                    + "file: it contains a line break, which the line-based format cannot hold."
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

    /// The variable names `FileError.invalidKey`'s `description` can
    /// suggest when a candidate key doesn't parse as one at all — the
    /// credentials this file exists to carry, the QA-specific settings
    /// `QAServerConfiguration` reads alongside them, and the two
    /// general-purpose settings `qa.env` is known to carry in practice
    /// (`PORT`, read directly by `ServerConfiguration.fromEnvironment`, and
    /// `ALLOW_WEAK_WEBHOOK_SECRET`, its strength-check bypass). This is a
    /// diagnostic aid, not an enforcement boundary: any syntactically valid
    /// `SCREAMING_SNAKE_CASE` key parses and stores without complaint
    /// whether or not it appears here — this list only bounds what a typo
    /// can be corrected against.
    ///
    /// This — not a shape or length rule — is what that `description` check
    /// is built on. Two earlier rounds tried to tell a mistyped variable
    /// name apart from a pasted credential by what the text *looked like*
    /// (character class, then length): both failed, because a high-entropy
    /// credential and a plausible identifier are drawn from the same
    /// alphabet, so only length ever separated them — and real credentials
    /// in this system can be as short as one character once
    /// `ALLOW_WEAK_WEBHOOK_SECRET=1` is set (`ServerConfiguration.swift`'s
    /// `allowWeak` bypass), so no length bound is safe either. An allowlist
    /// has no such gap: a candidate is only ever named when it *is*, up to
    /// case, separators and surrounding whitespace, one of these exact
    /// strings — and normalising a high-entropy secret's letters and digits
    /// can coincidentally spell one of these words only by the same
    /// vanishing chance as guessing it outright.
    public static let knownVariableNames: Set<String> = [
        "HEVY_WEBHOOK_SECRET",
        "READ_API_KEY",
        "APP_WRITE_API_KEY",
        "NOTIFICATION_WRITE_API_KEY",
        "CONTENT_PUBLISH_API_KEY",
        "OPERATOR_API_KEY",
        "BODY_MASS_KG",
        "QA_DATA_DIR",
        "QA_TLS_CERTIFICATE",
        "QA_TLS_PRIVATE_KEY",
        "PORT",
        "ALLOW_WEAK_WEBHOOK_SECRET"
    ]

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
    ///
    /// The split runs over the unicode scalars, not the characters, and that
    /// is load-bearing rather than stylistic. `\r\n` is a single grapheme
    /// cluster in Swift, and `String.components(separatedBy: "\n")` splits
    /// inside that cluster on Darwin but not on Linux — so the same CRLF file
    /// parsed to different values on the two platforms, with `\r\n` left
    /// attached to every value on Linux. Scalars behave identically
    /// everywhere, and `render`'s own guard against smuggled line breaks was
    /// already written at scalar level for the same reason.
    public static func parse(_ contents: String) throws -> [String: String] {
        var values: [String: String] = [:]

        let rawLines: [String] = contents.unicodeScalars
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { scalars in
                let withoutCarriageReturn = scalars.last == "\r"
                    ? scalars.dropLast()
                    : scalars
                return String(String.UnicodeScalarView(withoutCarriageReturn))
            }
        for (index, line) in rawLines.enumerated() {
            let number = index + 1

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
    /// Every key must match `keyPattern` and every value must contain
    /// neither `\n` nor `\r`, so that `parse(try render(values)) == values`
    /// always holds — a key `parse` would reject, a value that would
    /// smuggle in extra lines, or a value whose trailing `\r` `parse` would
    /// silently strip back off, is refused here rather than silently
    /// written to the one file this rig treats as the source of truth for
    /// its credentials.
    ///
    /// The check for `\n`/`\r` is done on `unicodeScalars`, not on
    /// `Character`s: Swift's `Character` treats `"\r\n"` as a *single*
    /// grapheme cluster, so `value.contains("\n")` and `value.contains("\r")`
    /// both return `false` for a value containing CRLF — while `parse`
    /// splits with `components(separatedBy: "\n")`, which operates below
    /// grapheme level and *does* split inside that cluster. A
    /// `Character`-based guard would therefore have let a value like
    /// `"a\r\nB_KEY=hijacked"` straight through, defeating the very
    /// injection guard this exists to be. `unicodeScalars` sees the `\r`
    /// and the `\n` as two separate elements regardless of clustering,
    /// matching the level `parse` actually splits at.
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
            guard !value.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) else {
                throw RenderError.valueContainsLineBreak(key: key)
            }
            lines.append("\(key)=\(value)")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// Renders `values` (see `render`) and writes the result to `file`,
    /// creating its parent directory first. The write is atomic
    /// (`Data.write(options: .atomic)`, the same pattern used by
    /// `QAClock.persist` and `FixtureStash.store`), and — because `file`
    /// holds the webhook secret, read key, app write key and notification
    /// write key — its POSIX permission bits are then set to `0o600`
    /// (owner read/write only) so it never lands at the process umask's
    /// default (typically `0644`, world-readable). An atomic write
    /// replaces the file's inode, so the permission bits from a previous
    /// write do not carry over: they are set again after every call, not
    /// only on first creation.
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

    /// The member of `knownVariableNames` that `key` is a realistic
    /// misspelling of, if any — found by comparing both `key` and each known
    /// name in a canonical form with case, `-`/`_`/whitespace separators and
    /// surrounding whitespace all erased, so `readApiKey`, `READ-API-KEY`,
    /// `read_api_key` and a trailing stray space before `=` all match
    /// `READ_API_KEY`. This is an allowlist, not a shape test: `key` is
    /// named only when it collapses to one of a handful of fixed strings,
    /// not merely when it looks plausible.
    private static func recognisedVariableName(matching key: String) -> String? {
        let candidate = normalizedForComparison(key)
        return knownVariableNames.first { normalizedForComparison($0) == candidate }
    }

    /// Reduces `text` to letters and digits only, lowercased — erasing case
    /// and every separator (`-`, `_`, whitespace) so two spellings of the
    /// same name compare equal regardless of which separator convention or
    /// casing was used.
    private static func normalizedForComparison(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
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
