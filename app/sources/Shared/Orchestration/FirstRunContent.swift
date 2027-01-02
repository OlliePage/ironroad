import Foundation
import IronroadCore

/// The bench-press screen: each tap presses the bar once, which is a set, and three
/// sets take Chest from level 1 to 17, which is what a real first session does.
public struct FirstRunLift: Sendable, Equatable {
    public static let sets = 3
    public private(set) var setsDone = 0
    /// Presses that were tapped for and are not finished. A quick thumb is ahead of the bar.
    public private(set) var waiting = 0

    /// One press: how far down the bar is, as a drawing from 0 at the top to 5 on the chest, and for how many
    /// milliseconds. It goes down slowly, rests on the chest, and goes up faster.
    public static let press: [(drawing: Int, milliseconds: Int)] =
        [(1, 70), (2, 70), (3, 70), (4, 75), (5, 190), (4, 55), (3, 50), (2, 50), (1, 55)]

    public init() {}

    public var level: Int { [1, 9, 13, 17][setsDone] }
    /// How far through the level, for the green bar.
    public var progress: Double { [0.04, 0.55, 0.95, 0.07][setsDone] }
    public var isDone: Bool { setsDone == Self.sets }
    public var hint: String {
        switch setsDone {
        case 0: FirstRunCopy.liftFirst
        case Self.sets: FirstRunCopy.liftDone
        default: FirstRunCopy.liftAgain
        }
    }

    /// A tap after the last set starts over.
    public mutating func tap() {
        if isDone { self = .init() } else { waiting = min(waiting + 1, Self.sets - setsDone) }
    }

    /// The bar is at the top again, and the set counts.
    public mutating func finishPress() {
        guard waiting > 0 else { return }
        waiting -= 1
        setsDone += 1
    }
}

/// The weight a new player gives. The buttons reach every weight the server
/// takes; the slider covers the usual ones, so a thumb can hit half a kilo.
public struct FirstRunWeight: Sendable, Equatable {
    public static let step = 0.5
    public static let sliderRange: ClosedRange<Double> = 40...160
    public static let range = BodyMass.minimumKilograms...BodyMass.maximumKilograms

    public private(set) var kilograms: Double

    public init(kilograms: Double = 78) {
        self.kilograms = Self.settled(kilograms)
    }

    public var figure: String { String(format: "%.1f", kilograms) }
    public var canGoLighter: Bool { kilograms > Self.range.lowerBound }
    public var canGoHeavier: Bool { kilograms < Self.range.upperBound }

    public mutating func lighter() { set(kilograms - Self.step) }
    public mutating func heavier() { set(kilograms + Self.step) }
    public mutating func set(_ value: Double) { kilograms = Self.settled(value) }

    private static func settled(_ value: Double) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(range.upperBound, max(range.lowerBound, (value / step).rounded() * step))
    }
}

/// The player's newest scored session, as the last screen shows it.
public struct FirstRunSession: Sendable, Equatable {
    public struct SkillGain: Sendable, Equatable, Identifiable {
        public let skill: Skill
        public let from: Int
        public let to: Int
        public let progress: Double
        public var id: Skill { skill }

        public init(skill: Skill, from: Int, to: Int, progress: Double) {
            self.skill = skill
            self.from = from
            self.to = to
            self.progress = progress
        }
    }

    /// Two columns of four fit above the button on every iPhone.
    public static let mostTiles = 8

    public let title: String
    public let endedAt: Date
    public let xp: Int
    public let gains: [SkillGain]

    public init(title: String, endedAt: Date, xp: Int, gains: [SkillGain]) {
        self.title = title
        self.endedAt = endedAt
        self.xp = xp
        self.gains = Array(gains.sorted {
            $0.to == $1.to ? $0.skill.displayName < $1.skill.displayName : $0.to > $1.to
        }.prefix(Self.mostTiles))
    }

    /// Nil when the workout raised no level, because the screen would have
    /// nothing to show.
    public init?(outcome: WorkoutOutcomePayload) {
        let gains = outcome.skillAwards.filter { $0.levelAfter > $0.levelBefore }.map {
            SkillGain(skill: $0.skill, from: $0.levelBefore, to: $0.levelAfter,
                      progress: LevelCurve.progressThroughLevel(fromXP: Int($0.totalXPAfter)))
        }
        guard !gains.isEmpty else { return nil }
        self.init(title: outcome.workoutTitle, endedAt: outcome.occurredAt,
                  xp: Int(outcome.totalXP.rounded()), gains: gains)
    }

    public func headline(now: Date, calendar: Calendar = .current) -> String {
        "\(day(now: now, calendar: calendar)) session counts"
    }

    /// "Today's", "Yesterday's" or "Monday's"; anything a week old or more is
    /// "Your last", since a bare weekday would name the wrong one.
    func day(now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: endedAt),
                                           to: calendar.startOfDay(for: now)).day ?? 7
        switch days {
        case ...0: return "Today's"
        case 1: return "Yesterday's"
        case 2...6: return "\(calendar.weekdaySymbols[calendar.component(.weekday, from: endedAt) - 1])'s"
        default: return "Your last"
        }
    }
}

/// The welcome and setup screens on iPhone and iPad.
public enum FirstRunCopy {
    public static let next = "NEXT"
    public static let goOn = "CONTINUE"
    public static let notNow = "Not now"

    public static let gateTitle = "IRONROAD"
    public static let gateLine = "Your gym is the controller."
    public static let gateAction = "BEGIN"
    /// Why the gate is shut, in Ollie's words of 2 January 2027. Both go the day it opens.
    public static let gateShutTitle = "THE ROAD BEYOND IS BEING BUILT."
    public static let gateShutLine = "Every level you earn now comes with you."

    public static let liftTitle = "Lift. Level up."
    public static let liftFirst = "Tap the bar"
    public static let liftAgain = "And again"
    public static let liftDone = "That was one session"
    public static let congratulations = "Congratulations!"
    public static func levelNow(_ skill: String, _ level: Int) -> String { "Your \(skill) level is now \(level)." }

    public static let lootTitle = "Training drops loot."
    public static let lootLamp = "XP lamp"
    public static let lootPotion = "Potion"
    public static let lootFragment = "Fragment"

    public static let restTitle = "Rest refills you."
    public static let restWorn = "Worn out"
    public static let restReady = "Ready for the gym"
    public static let restSleep = "Sleep"
    public static let restAgain = "Again"

    public static let signInTitle = "Save your progress"
    /// Neither is asked of Apple. The name comes from the player, on `name`.
    public static let signInLine = "Apple never tells us your name or email."
    public static let privacy = "Privacy policy"
    public static let help = "Help signing in"
    public static let helpLine = "New here? Sign in with Apple to start. If you already play, use the same Apple Account to get your progress back."
    public static let review = "App Review on the test server"

    public static let waitingTitle = "Tell Ollie these words"
    public static let waitingSend = "SEND TO OLLIE"
    public static let waitingLine = "The gate opens when Ollie lets you in."
    /// Apple's note is good once, so asking again means Apple's sheet again.
    public static let waitingRetry = "Ollie let me in"
    public static func waitingMessage(_ words: [String]) -> String {
        "Let me into Ironroad: \(words.joined(separator: " "))"
    }

    /// Over the first page after signing in, whichever it is.
    public static let welcomeIn = "You're in!"
    public static let nameLine = "What should we call you?"
    /// What `FriendsCopy.whoSees` says, for the welcome.
    static let nameWhy = FriendsCopy.whoSees
    static let nameLater = FriendsCopy.notNow

    public static let weightLine = "What do you weigh?"
    public static let weightWhy = "Your lifts are scored against it."
    /// Under the weight and under the name.
    public static let thatsMe = "THAT'S ME"

    public static let hevyTitle = "Connect Hevy"
    public static let hevyLine = "Import lifts with Hevy Pro."
    public static let hevyOpen = "Open your key page in Hevy"
    public static let hevyMake = "Make a key and copy it"
    public static let hevyPaste = "Come back and paste it"
    public static let hevyConnected = "Hevy connected"
    public static let hevyNoPro = "Log lifts in Ironroad"
    public static let hevyRefusedLink = "Hevy refused my key"

    public static let refusedTitle = "That key didn't work"
    public static let refusedLine = "Copy the whole key from Hevy, then paste it again."
    public static let refusedAction = "TRY AGAIN"

    public static let noProTitle = hevyNoPro
    public static let noProLine = "Open Train after setup to log your lifts. Apple Health is optional."
    public static let noProCounts = "Count now"
    public static let noProAction = goOn
    public static let noProBack = "Connect Hevy instead"

    public static let healthTitle = "What else counts?"
    public static let healthLine = "Pick from Apple Health."
    public static let healthSkip = "NOT NOW"
    public static func healthName(_ source: FirstRunHealthSource) -> String {
        switch source {
        case .activity: "Runs and rides"
        case .mindful: "Mindful minutes"
        case .sleep: "Sleep"
        case .weighIns: "Weigh-ins"
        }
    }
    public static func healthGives(_ source: FirstRunHealthSource) -> String {
        switch source {
        case .activity: "Endurance XP"
        case .mindful: "Prayer XP"
        case .sleep: "Refills Energy"
        case .weighIns: "Updates your weight"
        }
    }

    public static let alertsTitle = "Hear it before you leave the gym"
    public static let alertsAction = "TURN ON ALERTS"

    public static let sessionAction = "ENTER IRONROAD"
}
