import Foundation

/// What is said about whoever you race, the same on every screen.
public enum RaceWords {
    public static let lastTime = "Last time", usual = "Your usual", setPace = "Set a pace", nobody = "Nobody", justAhead = "Just ahead"
    public static let history = "History"
    /// On a Watch that helps, until the iPhone has told it of the race.
    public static let finding = "Finding your race"
    public static let inFront = "You are past it", behind = "Your ghost is past you", withYou = "With you", stepsOfPace = "5 seconds at a time"
    /// How far one press takes "Set a pace".
    public static func steps(of unit: PaceUnit) -> String {
        switch unit {
        case .perKilometre: stepsOfPace
        case .per500Metres, .per100Metres: "1 second at a time"
        case .kilometresPerHour: "Half a km/h at a time"
        }
    }
    /// Over whoever can be raced.
    public static func with(_ activity: ActivityType) -> String {
        switch activity {
        case .walking: "Walk with"
        case .rowing: "Row with"
        case .cycling: "Ride with"
        default: "Run with"
        }
    }
    /// Under it, before the first ride of its kind.
    public static let noRides = "No rides to race yet. This one will be here next time."
    /// Under "Nobody": what is left with nobody to race. A row and a swim have no road.
    public static func alone(_ activity: ActivityType) -> String { "Just the \(way(activity))" }
    /// Over the medals that can run along.
    public static func alsoOnTheWay(_ activity: ActivityType) -> String { "Also on the \(way(activity))" }
    /// In the place of a medal that nobody holds yet.
    public static let toWin = "To win"
    private static func way(_ activity: ActivityType) -> String { activity == .rowing || activity == .swimming ? "water" : "road" }
    /// The four choices while paused, which share one row.
    public static let usualShort = "Usual", bestShort = "Best"
    public static let slower = "Slower", faster = "Faster"
    /// The orders of History.
    public static let newest = "Newest", fastest = "Fastest"
    public static func nearest(_ metres: Double, _ activity: ActivityType = .running) -> String { "Nearest \(distance(metres, activity))" }

    /// Every sentence there is, for the check on what the app says.
    public static let all = [finding, lastTime, usual, setPace, nobody, justAhead, history, with(.running), with(.walking), with(.rowing), with(.cycling), alone(.running), alone(.rowing), inFront, behind,
                             withYou, stepsOfPace, steps(of: .kilometresPerHour), noRides, count(3, activity: .cycling),
                             alsoOnTheWay(.running), alsoOnTheWay(.rowing), toWin,
                             usualShort, bestShort, slower, faster, newest, fastest, nearest(6_000), nearest(5_000, .rowing), steps(of: .per500Metres),
                             finish(pace: 274, metres: 5_000, .rowing), reach(pace: 274, seconds: 900, .rowing), gap(14), gap(-9), kilometre(4),
                             finish(pace: 330, metres: 6_000), reach(pace: 330, seconds: 900), count(47, activity: .running), last(10, activity: .walking), best(6_000, kind: .running),
                             caption(ghost: nil, average: 341, unit: .perKilometre), caption(ghost: nil, average: 120, unit: .kilometresPerHour)]

    public static func best(_ metres: Double, kind: MedalKind) -> String { "Your best \(MedalWords.distance(metres, kind: kind))" }

    /// "+14 m", or "−9 m" when they are in front.
    public static func gap(_ metres: Double) -> String {
        let whole = metres.rounded()
        return (whole > 0 ? "+" : whole < 0 ? "−" : "") + DiaryFormat.count(abs(whole)) + " m"
    }

    /// "6 km in 33:48".
    public static func run(_ item: RunHistoryItem, _ activity: ActivityType = .running) -> String {
        "\(distance(item.distanceMetres, activity)) in \(time(item.raceSeconds))"
    }

    /// "6 km". A row is told in metres, "5,000 m".
    public static func distance(_ metres: Double, _ activity: ActivityType) -> String {
        JourneyKit.kit(for: activity).pace == .per500Metres ? DiaryFormat.count(metres.rounded()) + " m" : kilometres(metres)
    }
    public static func kilometres(_ metres: Double) -> String { DiaryFormat.trimmed(metres / 1_000, maximumDecimals: 1) + " km" }
    public static func time(_ seconds: Double) -> String { DiaryFormat.clock(seconds: seconds.rounded()) }

    /// "Km 4", under the time it took.
    public static func kilometre(_ number: Int) -> String { "Km \(number)" }

    /// "33:00 for 6 km".
    public static func finish(pace: Double, metres: Double, _ activity: ActivityType = .running) -> String {
        "\(time(pace * metres / 1_000)) for \(distance(metres, activity))"
    }

    /// "2.7 km in 15 min".
    public static func reach(pace: Double, seconds: Double, _ activity: ActivityType = .running) -> String {
        "\(distance(seconds / pace * 1_000, activity)) in \(Int((seconds / 60).rounded())) min"
    }

    public static func count(_ runs: Int, activity: ActivityType) -> String {
        "\(DiaryFormat.count(Double(runs))) \(outing(activity))\(runs == 1 ? "" : "s")"
    }

    /// "Last ten runs".
    public static func last(_ runs: Int, activity: ActivityType) -> String {
        let words = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return "Last \(words[min(max(runs, 2), 10) - 2]) \(outing(activity))s"
    }

    static func outing(_ activity: ActivityType) -> String {
        switch activity {
        case .walking: "walk"
        case .rowing: "row"
        case .cycling: "ride"
        default: "run"
        }
    }

    /// Under the chart: "Last time, 5:38 /km".
    public static func caption(ghost: Ghost?, average: Double?, unit: PaceUnit) -> String {
        // Whoever stays just ahead goes at your pace, so the line is your pace too.
        guard let ghost, ghost.kind != .justAhead else { return average.map { "Your pace, average \(unit.words($0))" } ?? "" }
        return ghost.kind == .setPace ? ghost.name : "\(ghost.name), \(unit.words(ghost.secondsPerKilometre))"
    }

    // MARK: - Days

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "9 December", with its year when that is not this one.
    public static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let plain = "\(calendar.component(.day, from: date)) \(style(calendar).month(.wide).format(date))"
        let year = calendar.component(.year, from: date)
        return year == calendar.component(.year, from: now) ? plain : "\(plain) \(year)"
    }

    /// "23 Jul", where there is only room for that.
    public static func shortDay(_ date: Date, calendar: Calendar) -> String {
        "\(calendar.component(.day, from: date)) \(style(calendar).month(.abbreviated).format(date).prefix(3))"
    }

    /// Which distance the medals are at: "6 km", or "From 12 km" where the one that was set has none.
    public static func medalsAt(_ offer: MedalOffer, kind: MedalKind) -> String {
        let distance = MedalWords.distance(offer.distance, kind: kind)
        guard offer.isElsewhere else { return distance }
        return "From " + (distance.first?.isNumber == true ? distance : distance.lowercased())
    }

    /// How the first medal of all is won: "Run 6 km again", "The faster of the two wins gold".
    public static func firstMedal(_ prompt: MedalOffer.Prompt, activity: ActivityType, kind: MedalKind) -> (first: String, second: String) {
        let (verb, noun) = switch activity {
        case .walking: ("Walk", "walk")
        case .rowing: ("Row", "row")
        case .swimming: ("Swim", "swim")
        case .cycling: ("Ride", "ride")
        default: ("Run", "run")
        }
        return switch prompt {
        case .again(let metres):
            ("\(verb) \(MedalWords.inSentence(metres, kind: kind)) again", "The faster of the two wins gold")
        case .anyTwice: ("\(verb) any distance twice", "Your faster \(noun) wins gold")
        }
    }

    /// "Tuesday" within the last week, or else the day by its date.
    public static func recentDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 99
        return (0..<7).contains(days) ? weekday(date, calendar: calendar) : day(date, now: now, calendar: calendar)
    }

    public static func weekday(_ date: Date, calendar: Calendar) -> String { style(calendar).weekday(.wide).format(date) }

    /// "December", with its year when that is not this one.
    public static func month(_ date: Date, now: Date, calendar: Calendar) -> String {
        let name = style(calendar).month(.wide).format(date), year = calendar.component(.year, from: date)
        return year == calendar.component(.year, from: now) ? name : "\(name) \(year)"
    }
}
