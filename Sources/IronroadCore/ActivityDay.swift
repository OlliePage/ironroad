import Foundation

/// The day that flexibility is paid by (`ActivityScoring`), for what is done
/// and for what is planned.
public enum ActivityDay {
    /// [ASSUMPTION] The flexibility day curve resets at local midnight in
    /// this zone for every source until a per-user zone is decided.
    public static let timeZoneIdentifier = "Europe/London"

    public static func bounds(containing date: Date) -> (start: Date, end: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        let start = calendar.startOfDay(for: date)
        return (start, calendar.date(byAdding: .day, value: 1, to: start)!)
    }
}
