import Foundation
import IronroadCore

extension GearPacing {
    // MARK: - Play styles

    private static let bench = "79D0BB3A", inclineDumbbell = "07B38369", overheadPress = "7B8D84E8", dip = "6FCD7755"
    private static let lateralRaise = "422B08F1", pushdown = "93A552C6", deadlift = "C6272009", row = "55E6546F"
    private static let pullUp = "1B2B1E7C", pulldown = "6A6C31A5", facePull = "BE640BA0", curl = "37FCC2BB"
    private static let squat = "D04AC939", romanianDeadlift = "2B4B7310", legPress = "C7973E0E", legCurl = "B8127AD1"
    private static let calfRaise = "E05C2C38", legRaise = "F8356514", gobletSquat = "3D0C7C75"

    private static let fullBody: [[Lift]] = [
        [Lift(squat, sets: 4, strength: 1.7, barbell: true), Lift(bench, sets: 4, strength: 1.25, barbell: true),
         Lift(row, sets: 4, strength: 1.1, barbell: true), Lift(lateralRaise, sets: 3, strength: 0.25),
         Lift(curl, sets: 3, strength: 0.45)],
        [Lift(deadlift, sets: 3, strength: 2, barbell: true), Lift(overheadPress, sets: 4, strength: 0.75, barbell: true),
         Lift(pulldown, sets: 4, strength: 1), Lift(legPress, sets: 4, strength: 3), Lift(pushdown, sets: 3, strength: 0.5)]
    ]

    /// EP11's "solid hour-plus workout": 23 working sets.
    public static let hard = PlayStyle(title: "Hard hour-plus, most days", sessions: [
        [Lift(bench, sets: 4, strength: 1.25, barbell: true), Lift(inclineDumbbell, sets: 4, strength: 0.9),
         Lift(overheadPress, sets: 4, strength: 0.75, barbell: true), Lift(dip, sets: 3, strength: 1.5),
         Lift(lateralRaise, sets: 4, strength: 0.25), Lift(pushdown, sets: 4, strength: 0.5)],
        [Lift(deadlift, sets: 3, strength: 2, barbell: true), Lift(row, sets: 4, strength: 1.1, barbell: true),
         Lift(pullUp, sets: 4, strength: 1.35), Lift(pulldown, sets: 4, strength: 1),
         Lift(facePull, sets: 4, strength: 0.4), Lift(curl, sets: 4, strength: 0.45)],
        [Lift(squat, sets: 4, strength: 1.7, barbell: true), Lift(romanianDeadlift, sets: 4, strength: 1.5, barbell: true),
         Lift(legPress, sets: 4, strength: 3), Lift(legCurl, sets: 4, strength: 0.6),
         Lift(calfRaise, sets: 4, strength: 1.5), Lift(legRaise, sets: 3, strength: 0.6)]
    ], daysBetween: 7.0 / 6)

    public static let regular = PlayStyle(title: "An hour, three times a week",
                                          sessions: fullBody, daysBetween: 7.0 / 3)

    public static let short = PlayStyle(title: "Half an hour, four times a week", sessions: [
        [Lift(bench, sets: 3, strength: 1.25, barbell: true), Lift(row, sets: 3, strength: 1.1, barbell: true),
         Lift(gobletSquat, sets: 3, strength: 0.7)],
        [Lift(overheadPress, sets: 3, strength: 0.75, barbell: true), Lift(pulldown, sets: 3, strength: 1),
         Lift(romanianDeadlift, sets: 3, strength: 1.5, barbell: true)]
    ], daysBetween: 7.0 / 4)

    public static let specialist = PlayStyle(title: "Bench press specialist", sessions: [
        [Lift(bench, sets: 8, strength: 1.5, barbell: true), Lift(dip, sets: 4, strength: 1.6), Lift(pushdown, sets: 4, strength: 0.55)]
    ], daysBetween: 7.0 / 4)

    public static let styles = [hard, regular, short, specialist]

    // MARK: - Approved gear

    /// Every approved or live item that raises lifting XP: the 14 October
    /// starting values in `design/items/approved/armoury-v1/balance-draft`,
    /// at the odds `gear_drop` already uses for each rarity.
    ///
    /// The armour and grips ask for Endurance or Flexibility. `meetsArmourNeeds`
    /// is a lifter who keeps those level with their best lift; without it they
    /// can never be worn, so they are left out.
    public static func approvedPieces(meetsArmourNeeds: Bool) -> [Piece] {
        let weapons = [
            Piece(id: "ironbound_barbell", slot: .weapon, grade: .early, level: 1, needs: .chest, multiplier: 1.05,
                  skills: [.chest], barbellOnly: true),
            Piece(id: "blued_steel_barbell", slot: .weapon, grade: .mid, level: 25, needs: .chest, multiplier: 1.10,
                  skills: [.chest, .quads], barbellOnly: true, oneIn: 400)
        ]
        guard meetsArmourNeeds else { return weapons }
        return weapons + [
            Piece(id: "leather_palm_guards", slot: .hands, grade: .early, level: 5, multiplier: 1.05, skills: [.forearms], oneIn: 150),
            Piece(id: "ironbound_headguard", slot: .head, grade: .mid, level: 20, multiplier: 1.04, oneIn: 400, outfit: "ironbound"),
            Piece(id: "strongmans_harness", slot: .body, grade: .mid, level: 35, multiplier: 1.04, oneIn: 400, outfit: "ironbound"),
            Piece(id: "quilted_knee_wraps", slot: .legs, grade: .mid, level: 25, multiplier: 1.04, oneIn: 400, outfit: "ironbound"),
            Piece(id: "knurled_gauntlets", slot: .hands, grade: .mid, level: 30, multiplier: 1.04, oneIn: 1_000, outfit: "ironbound"),
            Piece(id: "wooden_heeled_boots", slot: .feet, grade: .mid, level: 40, multiplier: 1.04, oneIn: 1_000, outfit: "ironbound"),
            Piece(id: "blackiron_helm", slot: .head, grade: .end, level: 75, multiplier: 1.12, oneIn: 400, outfit: "blackiron"),
            Piece(id: "blackiron_cuirass", slot: .body, grade: .end, level: 80, multiplier: 1.12, oneIn: 400, outfit: "blackiron"),
            Piece(id: "blackiron_greaves", slot: .legs, grade: .end, level: 85, multiplier: 1.12, oneIn: 400, outfit: "blackiron"),
            Piece(id: "blackiron_gauntlets", slot: .hands, grade: .end, level: 75, multiplier: 1.12, oneIn: 400, outfit: "blackiron"),
            Piece(id: "blackiron_sabatons", slot: .feet, grade: .end, level: 80, multiplier: 1.12, oneIn: 400, outfit: "blackiron")
        ]
    }

    public static let approvedOutfits = [Outfit(id: "ironbound", fullBonus: 1.05), Outfit(id: "blackiron", fullBonus: 1.10)]

    // MARK: - A complete ladder

    /// Levels by slot (head, body, legs, hands, feet) for the four grades, from
    /// the approved Abbey, Ironbound, Tidewalker and Blackiron outfits.
    private static let ladderLevels = [[5, 10, 10, 5, 1], [20, 35, 25, 30, 40], [50, 60, 55, 50, 55], [75, 80, 85, 75, 80]]

    /// Four lifting outfits, one a grade, whose full sets multiply XP by
    /// `totals`. Five equal pieces carry it all: a set bonus would only move
    /// when the gain arrives. Each piece asks for the player's best lifting level.
    public static func ladder(totals: [Double]) -> [Piece] {
        zip(Grade.allCases, totals).flatMap { grade, total in
            zip([Slot.head, .body, .legs, .hands, .feet], ladderLevels[grade.rawValue]).map { slot, level in
                Piece(id: "\(grade)-\(slot)", slot: slot, grade: grade, level: level, multiplier: pow(total, 0.2))
            }
        }
    }

    // MARK: - The options

    /// One package of dials for Ollie to choose between.
    public struct Option: Sendable {
        public let id: String
        public let title: String
        public let xpRate: Double
        public let bonusAt99: Double
        /// What a full outfit of each grade multiplies XP by.
        public let outfits: [Double]

        public func rules(barbellOdds: Double = 1) -> Rules {
            Rules(xpRate: xpRate, bonusAt99: bonusAt99, pieces: ladder(totals: outfits),
                  drops: .oneRoll(barbellOdds: barbellOdds))
        }

        public var withoutGear: Rules { Rules(xpRate: xpRate, bonusAt99: bonusAt99) }
    }

    public static let today = Rules(xpRate: 1, bonusAt99: 10)

    /// Tuned so the hard style first reaches 99 in 260 to 365 workouts (EP11).
    /// A keeps the strengths already approved on 14 October: Ironbound's and
    /// Blackiron's full sets, with Abbey's and Tidewalker's lent to lifting for
    /// the early and late grades it has no outfit for.
    public static let options = [
        Option(id: "A", title: "Levels lead", xpRate: 0.40, bonusAt99: 10, outfits: [1.18, 1.28, 1.60, 1.94]),
        Option(id: "B", title: "Shared", xpRate: 0.25, bonusAt99: 5, outfits: [1.5, 2.5, 4.5, 7]),
        Option(id: "C", title: "Gear leads", xpRate: 0.25, bonusAt99: 1, outfits: [2, 5, 12, 30])
    ]
}
