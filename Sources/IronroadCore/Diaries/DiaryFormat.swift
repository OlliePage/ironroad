import Foundation

/// Evidence and progress text for the diaries, formatted without a locale so
/// the server's strings never depend on the host it runs on: comma thousands,
/// a full stop for decimals, trailing zeros trimmed, UK units.
public enum DiaryFormat {

    /// `value` to exactly `decimals` places, with thousands separators.
    public static func number(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "0" }
        let places = max(0, min(decimals, 6))
        var factor: Int64 = 1
        for _ in 0..<places { factor *= 10 }
        let scaled = Int64((abs(value) * Double(factor)).rounded())
        let whole = scaled / factor
        let fraction = scaled % factor
        let sign = value < 0 && scaled != 0 ? "-" : ""
        let grouped = group(String(whole))
        guard places > 0 else { return sign + grouped }
        let digits = String(fraction)
        let padded = String(repeating: "0", count: max(0, places - digits.count)) + digits
        return sign + grouped + "." + padded
    }

    /// `value` to at most `maximumDecimals` places, trailing zeros dropped.
    public static func trimmed(_ value: Double, maximumDecimals: Int) -> String {
        let text = number(value, decimals: maximumDecimals)
        guard text.contains(".") else { return text }
        var result = text
        while result.hasSuffix("0") { result.removeLast() }
        if result.hasSuffix(".") { result.removeLast() }
        return result
    }

    public static func count(_ value: Double) -> String { trimmed(value, maximumDecimals: 0) }

    public static func kilograms(_ value: Double) -> String { trimmed(value, maximumDecimals: 1) + " kg" }

    public static func ratio(_ value: Double) -> String { trimmed(value, maximumDecimals: 2) }

    public static func metres(_ value: Double) -> String { trimmed(value, maximumDecimals: 0) + " m" }

    /// Under a kilometre in metres, otherwise kilometres to two places.
    public static func distance(metres value: Double) -> String {
        value < 1_000 ? metres(value) : trimmed(value / 1_000, maximumDecimals: 2) + " km"
    }

    /// "24:31" under an hour, "1:45:30" from an hour.
    public static func clock(seconds value: Double) -> String {
        let total = value.isFinite ? max(0, Int(value.rounded())) : 0
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        let paddedSeconds = seconds < 10 ? "0\(seconds)" : "\(seconds)"
        guard hours > 0 else { return "\(minutes):\(paddedSeconds)" }
        let paddedMinutes = minutes < 10 ? "0\(minutes)" : "\(minutes)"
        return "\(hours):\(paddedMinutes):\(paddedSeconds)"
    }

    public static func minutes(seconds value: Double) -> String { count(value / 60) }

    public static func hours(seconds value: Double) -> String { trimmed(value / 3_600, maximumDecimals: 1) }

    /// "1 repetition", "5 repetitions".
    public static func repetitions(_ value: Double) -> String {
        let text = count(value)
        return text == "1" ? "1 repetition" : "\(text) repetitions"
    }

    private static func group(_ digits: String) -> String {
        var result = ""
        for (index, character) in digits.reversed().enumerated() {
            if index > 0, index % 3 == 0 { result.append(",") }
            result.append(character)
        }
        return String(result.reversed())
    }
}
