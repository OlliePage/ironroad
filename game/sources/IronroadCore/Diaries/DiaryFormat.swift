import Foundation

/// Evidence and progress text for the diaries, formatted without a locale so
/// the server's strings never depend on the host it runs on: comma thousands,
/// a full stop for decimals, trailing zeros trimmed, UK units.
public enum DiaryFormat {

    /// `value` to exactly `decimals` places, with thousands separators.
    /// Total: a non-finite `value` returns "0", and an absurdly large finite
    /// one clamps rather than trapping the `Int64` conversion — one wild
    /// Hevy number must never crash a read of the whole account's diaries
    /// (it-diaries, 2026-09-23; F6).
    public static func number(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "0" }
        let places = max(0, min(decimals, 6))
        var factor: Int64 = 1
        for _ in 0..<places { factor *= 10 }
        let magnitude = (abs(value) * Double(factor)).rounded()
        let scaled = magnitude.isFinite && magnitude < Double(Int64.max) ? Int64(magnitude) : Int64.max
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

    /// `value` to the nearest `step` its text is printed in, for a goal that
    /// is still open: one that rounds to the goal itself would read as having
    /// met it, so it stays a step on its own side. What is left has a goal of 0.
    public static func unmet(_ value: Double, goal: Double, step: Double = 1) -> Double {
        let steps = value / step, nearest = steps.rounded()
        guard nearest == (goal / step).rounded() else { return nearest * step }
        return steps.rounded(value < goal ? .down : .up) * step
    }

    public static func count(_ value: Double) -> String { trimmed(value, maximumDecimals: 0) }

    public static func kilograms(_ value: Double) -> String { trimmed(value, maximumDecimals: 1) + " kg" }

    public static func ratio(_ value: Double) -> String { trimmed(value, maximumDecimals: 2) }

    public static func metres(_ value: Double) -> String { trimmed(value, maximumDecimals: 0) + " m" }

    /// Under a kilometre in metres, otherwise kilometres to two places.
    public static func distance(metres value: Double) -> String {
        value < 1_000 ? metres(value) : trimmed(value / 1_000, maximumDecimals: 2) + " km"
    }

    /// "24:31" under an hour, "1:45:30" from an hour. Total: see `number`.
    public static func clock(seconds value: Double) -> String {
        let rounded = value.isFinite ? value.rounded() : 0
        let total = rounded.isFinite && rounded > 0 && rounded < Double(Int.max) ? Int(rounded) : 0
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        let paddedSeconds = seconds < 10 ? "0\(seconds)" : "\(seconds)"
        guard hours > 0 else { return "\(minutes):\(paddedSeconds)" }
        let paddedMinutes = minutes < 10 ? "0\(minutes)" : "\(minutes)"
        return "\(hours):\(paddedMinutes):\(paddedSeconds)"
    }

    /// Whole minutes, never rounded up: 9:40 is 9 minutes, so a task that
    /// asks for ten and is still open never reads as met.
    public static func minutes(seconds value: Double) -> String { count((value / 60).rounded(.down)) }

    public static func hours(seconds value: Double) -> String { trimmed(value / 3_600, maximumDecimals: 1) }

    /// "1 repetition", "5 repetitions".
    public static func repetitions(_ value: Double) -> String {
        pluralised(count(value), singular: "repetition", plural: "repetitions")
    }

    /// "1 second", "31 seconds". Beside `repetitions`, for a stored
    /// evidence summary or progress line that names a seconds count
    /// (it-diaries, 2026-09-23; F7 — "Dead Hang, 1 seconds" was stored
    /// permanently before this).
    public static func seconds(_ value: Double) -> String {
        pluralised(count(value), singular: "second", plural: "seconds")
    }

    /// "1 minute", "45 minutes", from a seconds value (F7).
    public static func minutesWord(seconds value: Double) -> String {
        pluralised(minutes(seconds: value), singular: "minute", plural: "minutes")
    }

    /// "1 hour", "7.5 hours", from a seconds value (F7).
    public static func hoursWord(seconds value: Double) -> String {
        pluralised(hours(seconds: value), singular: "hour", plural: "hours")
    }

    /// `text` (already formatted, e.g. by `count` or `minutes`) with its
    /// unit word, singular only when `text` is exactly "1".
    private static func pluralised(_ text: String, singular: String, plural: String) -> String {
        text == "1" ? "1 \(singular)" : "\(text) \(plural)"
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
