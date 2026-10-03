import Foundation

/// A short display title derived from a workout's raw Hevy routine title
/// (audit F16). Hevy titles carry programme scaffolding such as
/// "Reintro - Full Body A (4 to 6 weeks)"; a compact surface wants the part
/// that names the workout, "Full Body A".
///
/// The rule: bracketed qualifiers are dropped, the title is split on spaced
/// separators (" - ", " – ", " — ", " | ", ": ") and the last non-empty part
/// is kept, because Hevy's convention is "programme - workout". A title with
/// nothing left falls back to "Workout".
public enum WorkoutDisplayTitle {
    public static let fallback = "Workout"

    public static func make(_ raw: String) -> String {
        var unbracketed = ""
        var depth = 0
        for character in raw {
            if character == "(" || character == "[" {
                depth += 1
            } else if character == ")" || character == "]" {
                if depth > 0 { depth -= 1 }
            } else if depth == 0 {
                unbracketed.append(character)
            }
        }
        var segments = [unbracketed]
        for separator in [" - ", " – ", " — ", " | ", ": "] {
            segments = segments.flatMap { $0.components(separatedBy: separator) }
        }
        let cleaned = segments
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
        return cleaned.last ?? fallback
    }
}

/// Energy history copy shared by the Energy card, its detail and the Watch.
/// Workout entries use the derived title, never the raw routine title.
public extension RecoveryEnergyLedgerEntry {
    var displayTitle: String {
        kind == .workout ? WorkoutDisplayTitle.make(title) : title
    }

    /// "+3", "-21", "+0": the applied change with an explicit sign.
    var signedChangeText: String {
        appliedDelta < 0 ? "\(appliedDelta)" : "+\(appliedDelta)"
    }

    /// The Energy card's one-line summary of this change.
    var changeSummary: String {
        switch kind {
        case .sleep:
            isDeepSleepBonus
                ? "\(signedChangeText) Deep sleep bonus"
                : "\(signedChangeText) from sleep"
        case .workout:
            "\(signedChangeText) after \(displayTitle)"
        case .passiveRest:
            "\(signedChangeText) from rest"
        }
    }

    /// The spoken form of `changeSummary`.
    var accessibilitySummary: String {
        let amount = abs(appliedDelta)
        switch kind {
        case .sleep:
            return isDeepSleepBonus
                ? "\(amount) bonus Energy restored for Deep sleep."
                : "\(amount) Energy restored from sleep."
        case .workout:
            return "\(amount) Energy spent by \(displayTitle)."
        case .passiveRest:
            return "\(amount) Energy restored by rest."
        }
    }
}
