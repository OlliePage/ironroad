import Foundation

/// What the pages of a race by heart rate say (`HeartRace`). It is told in seconds and in beats, and never in metres.
public enum HeartWords {
    public static let hardest = "Your hardest", noHeart = "No heart rate", listening = "Finding your heart rate"
    public static let yourAverage = "Your average", itsAverage = "Its average"
    public static let noRides = "No rides to race yet. This one will be here next time."
    /// On the finish of a race that nobody can judge.
    public static let tooLittle = "No race. Too little of your heart rate was heard.", tooShort = "No race. It takes 5 minutes."
    /// Under "Nobody".
    public static let alone = "Just the ride"
    /// Before START, where only a Watch or a strap can say.
    public static let wear = "Wear your Watch to race."

    /// "Your heart rate moves you. Win by 0:54."
    public static func how(plannedSeconds: Double?) -> String {
        if let plannedSeconds, plannedSeconds < HeartTrace.leastSeconds { return "Set 5 minutes or more to race by heart rate." }
        return "Your heart rate moves you. Win by \(plannedSeconds.map { RaceWords.time(HeartRace.needs(for: $0)) } ?? "3% of the time")."
    }

    /// "+0:41", "−0:08" or "0:00".
    public static func gap(_ seconds: Double) -> String {
        let whole = seconds.rounded(.towardZero)
        return (whole > 0 ? "+" : whole < 0 ? "−" : "") + RaceWords.time(abs(whole))
    }

    /// Under the gap: "Win at +0:54".
    public static func win(at seconds: Double) -> String { "Win at +\(RaceWords.time(seconds))" }

    /// "28 Dec, 30:00". The year is said once the same day could be meant of another one.
    public static func ride(_ date: Date, seconds: Double, now: Date, calendar: Calendar) -> String {
        let isOld = now.timeIntervalSince(date) > 330 * 86_400
        return "\(RaceWords.shortDay(date, calendar: calendar))\(isOld ? " \(calendar.component(.year, from: date))" : ""), \(RaceWords.time(seconds))"
    }

    public static let all = [hardest, noHeart, listening, yourAverage, itsAverage, noRides, tooLittle, tooShort, alone, wear, how(plannedSeconds: 1_800), how(plannedSeconds: nil), how(plannedSeconds: 60),
                             gap(41), gap(-8), win(at: 54)]
}
