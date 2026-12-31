import Foundation

/// These are permanent collection entries. None needs an equipment slot.
public enum RookKeepsake: String, CaseIterable, Codable, Sendable {
    case plumKnot = "rook_plum_knot"
    case missingPage = "rook_missing_page"
    case lastLaugh = "rook_last_laugh"

    public var itemID: ItemID { ItemID(rawValue: rawValue) }

    public var benefit: String {
        switch self {
        case .plumKnot: "Win to take the Knot. Each consecutive win earns 5% extra workout XP. A draw breaks the streak."
        case .missingPage: "Open your scorebook in Friends under your rival’s Season."
        case .lastLaugh: "Each new rival visit has a 5% chance to offer a lamp one grade higher, up to Radiant."
        }
    }

    public var unlock: String {
        switch self {
        case .plumKnot: "Win your first rival visit."
        case .missingPage: "Win your second rival visit."
        case .lastLaugh: "A 15% chance on your third and fourth visitor wins. Yours by the fifth."
        }
    }

    /// Only a completed visitor challenge advances this count. The cloak
    /// roll is independent of its later effect on the next visit's lamp.
    public static func reward(win: Int, roll: Int) -> Self? {
        switch win {
        case 1: .plumKnot
        case 2: .missingPage
        case 3, 4: (0..<15).contains(roll) ? .lastLaugh : nil
        case 5...: .lastLaugh
        default: nil
        }
    }

    public static func lamp(_ base: RandomEventLampGrade, ownsCloak: Bool, roll: Int) -> RandomEventLampGrade {
        ownsCloak && (0..<5).contains(roll) ? base.next : base
    }
}

/// Only confirmed results are recorded. No account, workout or opponent
/// identifiers travel in the scorebook.
public struct RookScorebookEntry: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        case practice, gear, kinetics, yard, inn, walk, run, ride, row

        public var title: String {
            switch self {
            case .practice: "Practice"
            case .gear: "Gear wager"
            case .kinetics: "Kinetics wager"
            case .yard: "Arm-wrestle"
            case .inn: "Inn rematch"
            case .walk: "Walk"
            case .run: "Run"
            case .ride: "Ride"
            case .row: "Row"
            }
        }

        public var timed: Bool { self == .walk || self == .run || self == .ride }
        public var usesXP: Bool { !timed && self != .yard && self != .row }
    }

    public enum Outcome: String, Codable, Sendable { case won, lost, draw }
    public let mode: Mode
    public let playedAt: Date
    public let player, rival: Int
    public let outcome: Outcome
    public let metres, target: Int?

    public init(mode: Mode, playedAt: Date, player: Int, rival: Int, outcome: Outcome,
                metres: Int? = nil, target: Int? = nil) {
        self.mode = mode
        self.playedAt = playedAt
        self.player = player
        self.rival = rival
        self.outcome = outcome
        self.metres = metres
        self.target = target
    }

    public var result: String {
        switch outcome {
        case .won: "Won"
        case .lost: "Lost"
        case .draw: "Draw"
        }
    }

    private func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    public var line: String {
        if mode == .row { return "Row · \(result)" }
        if mode.timed {
            let distance = metres.map { " \($0) m" } ?? ""
            return "\(mode.title)\(distance) · \(clock(player)) vs \(clock(rival))"
        }
        if mode == .yard { return "Arm-wrestle · \(player)–\(rival)" }
        return "\(mode.title) · \(player) vs \(rival) XP"
    }

    /// The recorded bar to clear, never a prediction of a new draw.
    public var targetLine: String? {
        if mode == .row { return nil }
        if mode.timed { return "Under \(clock(rival))" }
        if mode == .yard { return "Win two sets out of three" }
        return "\(target ?? (rival + 1)) match XP"
    }
}

/// The collection remembers discovery even when the rival has the ribbon.
public enum PlumKnotState: String, Codable, Sendable {
    case active, resting, rival

    public func message(rival: String) -> String {
        switch self {
        case .active: "You wear the Plum Knot. Win again for 5% extra workout XP."
        case .resting: "You kept the Knot in a draw. Win to restart your streak."
        case .rival: "\(rival) wears the Plum Knot. Win it back to start a streak."
        }
    }
}

public struct RookCollection: Codable, Equatable, Sendable {
    public let owned: [RookKeepsake]
    public let plumKnot: PlumKnotState?
    public let visitorWins: Int
    /// Newest first. Nil until the book is earned.
    public let scores: [RookScorebookEntry]?

    public init(owned: [RookKeepsake], visitorWins: Int, scores: [RookScorebookEntry]?, plumKnot: PlumKnotState? = nil) {
        self.owned = owned
        self.plumKnot = owned.contains(.plumKnot) ? plumKnot : nil
        self.visitorWins = visitorWins
        self.scores = owned.contains(.missingPage) ? scores : nil
    }

    public var record: String? {
        guard let scores, !scores.isEmpty else { return nil }
        let wins = scores.filter { $0.outcome == .won }.count
        let draws = scores.filter { $0.outcome == .draw }.count
        let rate = (wins * 100 + scores.count / 2) / scores.count
        return "\(rate)% wins · \(wins) won, \(scores.count - wins - draws) lost, \(draws) drawn"
    }

    public var bestXP: Int? { scores?.filter(\.mode.usesXP).map(\.player).max() }

    /// Compare like units. A second on the road is not a point in the yard.
    public func closestDefeat(timed: Bool) -> RookScorebookEntry? {
        scores?.filter { $0.outcome == .lost && (timed ? $0.mode.timed : $0.mode.usesXP) }
            .min { gap($0) < gap($1) }
    }

    private func gap(_ score: RookScorebookEntry) -> Int {
        score.mode.timed ? score.player - score.rival : (score.target ?? (score.rival + 1)) - score.player
    }
}
