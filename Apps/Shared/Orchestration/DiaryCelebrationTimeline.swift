import Foundation

/// When the page on show began, kept with the page it belongs to: one that
/// has not started yet stands at its first moment, never at its last.
public struct DiaryCelebrationStart: Sendable, Equatable {
    /// Past every beat of every page.
    public static let settledMS = 100_000.0

    public let pageID: String
    public let date: Date

    public init(pageID: String, date: Date) {
        self.pageID = pageID
        self.date = date
    }

    public static func elapsedMS(_ start: DiaryCelebrationStart?, on pageID: String, at now: Date) -> Double {
        guard let start, start.pageID == pageID else { return 0 }
        return min(settledMS, max(0, now.timeIntervalSince(start.date) * 1_000))
    }
}

/// When each beat of a celebration lands, in milliseconds from the moment
/// the dim starts (DESIGN.md §3). One table read by the view, the fireworks
/// and the haptics, so a burst, its tap and the text around it can never
/// drift apart.
///
/// Paced for reading (Ollie, 28 Sep 2026, after trying it live: "It's very
/// fast. Everything happens all at once… slowed down a tad so the human can
/// process it"). The heroes run about 1.6 times the prototype's pace and
/// their blocks no longer overlap: the coin, bar and first burst; the
/// remaining bursts; the headline alone; the chat typing; the last task;
/// the reward chest; the buttons. Task cards, small moments, run about 1.3
/// times the prototype's pace.
public struct DiaryCelebrationHeroTimeline: Sendable, Equatable {
    /// The Elite or whole-diary variant: more bursts and the gold-rain
    /// finale, which plays before any text appears.
    public let isBig: Bool
    /// Characters in the chat's first and (whole diary only) second line;
    /// the beats after the chat wait for the typing to finish.
    public let chatCharacters: Int
    public let secondLineCharacters: Int

    public init(isBig: Bool, chatCharacters: Int, secondLineCharacters: Int = 0) {
        self.isBig = isBig
        self.chatCharacters = chatCharacters
        self.secondLineCharacters = secondLineCharacters
    }

    /// Typing speed: 13 ms a letter, about 30% slower than the prototype's 10.
    public static let msPerCharacter = 13

    public var kicker: Int { 190 }
    public var crest: Int { 290 }
    public var crestDuration: Int { 540 }
    /// The coin lands: the thud.
    public var crestLands: Int { crest + crestDuration }
    public var bar: Int { 670 }
    public var grow: Int { 1_000 }
    public var growDuration: Int { 600 }
    /// The segment turns green and the first burst opens on the coin.
    public var complete: Int { 1_600 }
    public var glow: Int { isBig ? 1_700 : 1_620 }
    /// Whole diary: every segment flashes in turn from here, 150 ms apart.
    public var sweep: Int { 1_800 }
    public var sweepStep: Int { 150 }
    public var goldRim: Int { 2_400 }
    /// When each burst opens; the first is the coin burst at `complete`.
    public var bursts: [Int] {
        isBig ? [1_600, 1_850, 2_000, 2_150, 2_300, 2_450, 2_600, 2_750]
              : [1_600, 1_800, 1_950, 2_100, 2_250, 2_400]
    }
    /// The Elite/diary finale: gold rain, a huge double ring, three crackles.
    public var finale: Int { 3_000 }
    public var headline: Int { isBig ? 3_200 : 2_600 }
    public var chat: Int { isBig ? 3_450 : 3_000 }
    public var typing: Int { chat + 100 }
    public var secondLine: Int { typing + chatCharacters * Self.msPerCharacter + 80 }
    public var chatEnds: Int {
        secondLineCharacters > 0 ? secondLine + secondLineCharacters * Self.msPerCharacter
                                 : typing + chatCharacters * Self.msPerCharacter
    }
    /// "Last task: …", once the chat has finished typing.
    public var detail: Int { chatEnds + 150 }
    /// The closed reward chest rises in.
    public var reward: Int { detail + 350 }
    public var actions: Int { reward + 450 }
    public var settled: Int { actions + 250 }
}

/// A task card's beats (DESIGN.md §3, "Task card"), about 1.3 times the
/// prototype's pace. A session's later pages run 195 ms earlier and keep
/// the card, checklist, kicker and bar on screen.
public struct DiaryCelebrationTaskTimeline: Sendable, Equatable {
    public let isLaterPage: Bool

    public init(isLaterPage: Bool) { self.isLaterPage = isLaterPage }

    public static let msPerCharacter = 13
    private var offset: Int { isLaterPage ? -195 : 0 }

    public var card: Int { 130 }
    public var list: Int { 180 }
    public var coin: Int { isLaterPage ? 80 : 260 }
    public var grow: Int { 490 + offset }
    public var growDuration: Int { 490 }
    public var chat: Int { 550 + offset }
    public var tick: Int { 910 + offset }
    /// The pop from the ticked row's box, and its haptic flutter.
    public var pop: Int { 960 + offset }
    public var progress: Int { 1_170 + offset }
    public var summary: Int { 1_400 + offset }
    public var actions: Int { 1_625 + offset }
}
