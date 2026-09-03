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
    public enum FileError: Error, Equatable, CustomStringConvertible {
        /// Line `number` contains no `=`, so it cannot be split into a key
        /// and a value. `text` is the offending line, kept on the error for
        /// a caller that wants to inspect it directly, but `description`
        /// never repeats it: a line with no `=` is exactly what a credential
        /// pasted without its `KEY=` prefix looks like, so printing it back
        /// would put that value in a log or a terminal.
        case malformedLine(number: Int, text: String)
        /// Line `number` assigns to `key`, but `key` does not match
        /// `keyPattern`. `key` is safe to name in `description`: it is only
        /// the text before the first `=` on that line, never the value
        /// after it.
        case invalidKey(number: Int, key: String)

        public var description: String {
            switch self {
            case let .malformedLine(number, _):
                return "Line \(number) of the QA environment file has no '=' and cannot be "
                    + "parsed as KEY=value."
            case let .invalidKey(number, key):
                return "Line \(number) of the QA environment file assigns to \"\(key)\", which "
                    + "is not a valid variable name (expected to match \(keyPattern))."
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

    /// Parses `KEY=value` lines out of `contents`. A line that is blank once
    /// trimmed, or that starts with `commentPrefix` once trimmed, is
    /// ignored. Every other line must contain `=`; the text before the
    /// first `=` must match `keyPattern`. The value is everything after
    /// that `=`, unmodified — no quoting, no escaping, no interpolation, so
    /// a value may itself contain `=` or leading and trailing spaces.
    public static func parse(_ contents: String) throws -> [String: String] {
        var values: [String: String] = [:]

        let lines = contents.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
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
    /// — the exact format `parse` reads back, and what `ironroad-qa reset`
    /// writes to the file. An empty `values` renders to an empty string.
    public static func render(_ values: [String: String]) -> String {
        let sortedPairs = values.sorted { $0.key < $1.key }
        guard !sortedPairs.isEmpty else {
            return ""
        }

        return sortedPairs.map { "\($0.key)=\($0.value)" }.joined(separator: "\n") + "\n"
    }

    /// Whether `key` matches `keyPattern` in its entirety, not merely
    /// somewhere within it. Uses `range(of:options:.regularExpression)`
    /// rather than a Swift regex literal, matching the same choice and
    /// reasoning as `FixtureReplayTests`'s timestamp check: it depends only
    /// on `NSRegularExpression`, which both Darwin's and Linux's Foundation
    /// implement.
    private static func isValidKey(_ key: String) -> Bool {
        guard let range = key.range(of: keyPattern, options: .regularExpression) else {
            return false
        }
        return range == key.startIndex..<key.endIndex
    }
}
