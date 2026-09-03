import Foundation

/// The one definition of "blank" this module uses for a string-shaped
/// input: empty once leading and trailing whitespace and newlines are
/// trimmed.
///
/// Shared by `QAToolSettings` (a present-but-blank environment variable must
/// not defeat its default), `QACommandLine` (a blank CLI argument value —
/// `--as ""`, or `--as "  "` — carries no meaningful content), and
/// `FixtureCodec` (a blank fixture name must never reach
/// `fixtureURL(named:in:)`, whichever caller supplies it) — kept in one
/// place so the three can never quietly define "blank" two different ways.
/// That is exactly what had happened before this type existed:
/// `QAToolSettings` already trimmed before checking, while
/// `QACommandLine`'s `--as` guard checked only the literal empty string and
/// let `--as "  "` straight through.
enum QAText {
    static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
