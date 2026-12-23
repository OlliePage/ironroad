import Foundation

/// The exact-token, no-stemming scan every copy policy in the app shares.
///
/// Lowercases `text`, normalises curly apostrophes (`\u{2019}`) to straight
/// ones, splits on everything that is not a letter or an apostrophe (so
/// digits, punctuation and hyphens all act as separators), and drops a
/// trailing possessive `'s` or bare `'` from each token. A banned word is
/// matched against a whole token (a single-word entry) or against the
/// token stream rejoined with single spaces (a multi-word phrase entry,
/// recognised because it itself contains a space).
///
/// There is deliberately no stemming: a banned word only matches its exact
/// spelling. `FightSurfaceStyle`'s doc comment records why a stemming
/// extension was tried and reverted for that policy; the same reasoning
/// applies here, and `DisplayCopyPolicy`'s `wholeTokensNoStemming` test
/// asserts it directly.
public enum CopyTokeniser {
    /// `text`, lowercased and split into letter-only tokens.
    public static func tokens(in text: String) -> [String] {
        let lowered = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return lowered
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map { token -> String in
                var stem = String(token)
                if stem.hasSuffix("'s") { stem.removeLast(2) } else if stem.hasSuffix("'") { stem.removeLast() }
                return stem
            }
    }

    /// The entries of `bannedWords` found in `text`, in alphabetical
    /// order. Single-word entries match a whole token; entries containing
    /// a space match as a phrase against the token stream rejoined with
    /// single spaces. Case-insensitive. Empty when `text` is clean.
    public static func violations(in text: String, bannedWords: Set<String>) -> [String] {
        let toks = tokens(in: text)
        let joined = toks.joined(separator: " ")
        return bannedWords.filter { word in
            if word.contains(" ") {
                return (" " + joined + " ").contains(" " + word + " ")
            }
            return toks.contains(word)
        }.sorted()
    }
}
