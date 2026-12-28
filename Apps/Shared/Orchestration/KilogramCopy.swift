import Foundation
import IronroadCore

/// A weight in words. By itself, because the Lock Screen panel needs it without the lifts page.
public enum KilogramCopy {
    /// "112.5 kg", "100 kg": en_GB, at most one decimal.
    public static func kilograms(_ value: Double) -> String {
        "\(trimmedDecimal(value)) kg"
    }

    /// "81.25 kg", "82.5 kg", "80 kg": a weight as it was lifted. The finest
    /// change of weight is 0.25 kg, which one decimal would round away.
    public static func liftedKilograms(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return "\(twoDecimalFormatter.string(from: NSNumber(value: rounded)) ?? String(rounded)) kg"
    }

    /// The same two for a weight beside the body, where below nothing is help:
    /// "+12.5 kg", "−17.5 kg", and "0 kg" for the body alone.
    public static func kilograms(_ value: Double, load: LiftLoadKind) -> String { sign(value, load) + kilograms(abs(value)) }
    public static func liftedKilograms(_ value: Double, load: LiftLoadKind) -> String { sign(value, load) + liftedKilograms(abs(value)) }

    private static func sign(_ value: Double, _ load: LiftLoadKind) -> String {
        load == .load || value == 0 ? "" : value < 0 ? "\u{2212}" : "+"
    }

    /// At most one decimal place, trailing zero dropped, en_GB grouping.
    /// The shared formatter is never reconfigured per call: callers format from
    /// several threads, and its zero-to-one fraction digits already drop ".0".
    static func trimmedDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return oneDecimalFormatter.string(from: NSNumber(value: rounded)) ?? String(rounded)
    }

    private static let oneDecimalFormatter = decimalFormatter(1)
    private static let twoDecimalFormatter = decimalFormatter(2)

    private static func decimalFormatter(_ digits: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        return formatter
    }
}
