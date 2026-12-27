import Foundation

/// How a logged set stands beside last time's, and what each row is called.
/// It only ever says what went up. A lighter or shorter set says nothing.
public enum SetComparison {
    public static func line(_ set: LoggedSet, last: LoggedSet?, kind: LiftEntryKind) -> String? {
        guard let last else { return nil }
        switch kind {
        case .distance:
            return nil
        case .timed:
            guard let now = set.durationSeconds, let then = last.durationSeconds, now > then else { return nil }
            return "+\(plain(now - then)) s"
        case .weighted, .bodyweight, .weightedBodyweight, .assisted:
            guard let now = set.repetitions, let then = last.repetitions, now >= then else { return nil }
            let gain = kind == .bodyweight ? 0 : (set.weightKilograms ?? 0) - (last.weightKilograms ?? 0)
            if kind == .assisted, gain != 0 { return gain < 0 ? "\(plain(-gain)) kg less help" : nil }
            if gain != 0 { return gain > 0 ? "+\(plain(gain)) kg" : nil }
            return now > then ? "+\(now - then) \(now - then == 1 ? "rep" : "reps")" : nil
        }
    }

    /// "W" for a warm-up and "D" for a drop set, which use up no number, and
    /// "F" for a set to failure, which does.
    public static func marks(_ kinds: [String]) -> [String] {
        var number = 0
        return kinds.map { kind in
            switch kind {
            case "warmup": return "W"
            case "dropset": return "D"
            default:
                number += 1
                return kind == "failure" ? "F" : String(number)
            }
        }
    }

    private static func plain(_ value: Double) -> String {
        let hundredths = (value * 100).rounded() / 100
        return hundredths == hundredths.rounded() ? String(Int(hundredths)) : String(hundredths)
    }
}
