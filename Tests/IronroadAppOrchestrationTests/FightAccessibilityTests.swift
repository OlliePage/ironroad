import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Fight accessibility")
struct FightAccessibilityTests {
    static func session(prayerLevel: Int = 35) throws -> FightSession {
        try FightSession(
            ticket: FightSessionTests.ticket(
                level: 40, bag: [ItemStack(itemID: "stew", quantity: 2)], prayerLevel: prayerLevel
            ),
            revealState: .undiscovered
        )
    }

    /// The open fight, then after each play, so plates and cards are read at
    /// full, spent and lit states.
    static func sessions() throws -> [FightSession] {
        var session = try session()
        var all = [session]
        try session.setPrayer(PrayerRegistry.all[0].id, lit: true)
        all.append(session)
        try session.play(.block)
        all.append(session)
        try session.play(.attack(0))
        all.append(session)
        return all
    }

    static let prayer = PrayerRegistry.all[0]
    static let sealStates: [(name: String, entry: FightSession.PrayerEntry)] = [
        ("locked", .init(prayer: prayer, isUnlocked: false, isLit: false, canLight: false)),
        ("unlit", .init(prayer: prayer, isUnlocked: true, isLit: false, canLight: true)),
        ("cannot light", .init(prayer: prayer, isUnlocked: true, isLit: false, canLight: false)),
        ("lit", .init(prayer: prayer, isUnlocked: true, isLit: true, canLight: true))
    ]

    static let enemySplashes: [(name: String, events: [FightEvent])] = [
        ("miss", [.attacked(actor: .character, move: "Punch", hit: false, damage: 0, critical: false, effectiveness: nil)]),
        ("hit", [.attacked(actor: .character, move: "Punch", hit: true, damage: 9, critical: false, effectiveness: .neutral)]),
        ("critical", [.attacked(actor: .character, move: "Punch", hit: true, damage: 9, critical: true, effectiveness: .neutral)]),
        ("critical, super effective", [.attacked(actor: .character, move: "Punch", hit: true, damage: 9, critical: true, effectiveness: .superEffective)]),
        ("not very effective", [.attacked(actor: .character, move: "Punch", hit: true, damage: 2, critical: false, effectiveness: .notVeryEffective)])
    ]

    static let characterSplashes: [(name: String, events: [FightEvent])] = [
        ("miss", [.attacked(actor: .enemy, move: "Cosh", hit: false, damage: 0, critical: false, effectiveness: nil)]),
        ("hit", [.attacked(actor: .enemy, move: "Cosh", hit: true, damage: 5, critical: false, effectiveness: nil)]),
        // The engine logs the strike, then what Block absorbed from it (FightState).
        ("blocked", [.attacked(actor: .enemy, move: "Cosh", hit: true, damage: 0, critical: false, effectiveness: nil), .blocked(absorbed: 4)]),
        ("blocked, some through", [.attacked(actor: .enemy, move: "Cosh", hit: true, damage: 2, critical: false, effectiveness: nil), .blocked(absorbed: 4)])
    ]

    static func intentPanels() -> [(name: String, panel: FightSession.IntentPanel)] {
        [("staggered", .staggered)] + FightSession.AttackKind.allCases.flatMap { kind in
            [("\(kind) unknown", FightSession.IntentPanel.unknown(kind: kind, tell: nil)),
             ("\(kind) revealed", .revealed(kind: kind, move: "Hammerfall", gloss: FightCopy.gloss(for: kind), tell: nil))]
        }
    }

    @Test("Plates, figures, cards, seals, splashes and Flee are spoken in the fight's own words")
    func everyStateIsSpoken() throws {
        var spoken: [String] = []
        var lockLabels: [String] = []
        for session in try Self.sessions() {
            spoken += [FightAccessibility.yourPlate(session), FightAccessibility.enemyPlate(session),
                       FightAccessibility.enemyFigure(session)]
            spoken += (session.hand + session.bagCards).map(FightAccessibility.card)
            for entry in session.prayers {
                if entry.isUnlocked { spoken.append(FightAccessibility.sealLabel(entry)) }
                else { lockLabels.append(FightAccessibility.sealLabel(entry)) }
                spoken.append(FightAccessibility.sealValue(entry))
            }
        }
        for perk in [FightSession.ProtectItemPerk(level: 43, isEarned: true), .init(level: 43, isEarned: false)] {
            if perk.isEarned { spoken.append(FightAccessibility.protectItemLabel(perk)) }
            else { lockLabels.append(FightAccessibility.protectItemLabel(perk)) }
        }
        spoken.append(FightAccessibility.fleeLabel(locked: false, level: 30))
        lockLabels.append(FightAccessibility.fleeLabel(locked: true, level: 30))
        spoken += (Self.enemySplashes.compactMap { FightAccessibility.enemySplash($0.events) }
            + Self.characterSplashes.compactMap { FightAccessibility.characterSplash($0.events) }).map(\.spoken)

        for text in spoken {
            #expect(!text.isEmpty)
            #expect(FightSurfaceStyle.violations(in: text).isEmpty, "\(text)")
        }
        for text in lockLabels {
            #expect(!text.isEmpty)
            #expect(FightSurfaceStyle.violations(lockLabel: text).isEmpty, "\(text)")
        }
    }

    @Test("The words the plates and splashes say")
    func words() throws {
        let session = try Self.session()
        #expect(FightAccessibility.yourPlate(session) == "You: \(session.hitPoints.current) of \(session.hitPoints.maximum) hit points, "
            + "Stamina \(session.stamina.current) of \(session.stamina.maximum), Chi \(session.chi.current) of \(session.chi.maximum)")
        #expect(FightAccessibility.enemyPlate(session)
            == "Moor Bandit, tier \(session.species.tier), \(session.enemyHitPoints.maximum) of \(session.enemyHitPoints.maximum) hit points, "
            + "\(session.traitLine.lean.lowercased()), weakness unknown")
        #expect(FightAccessibility.enemySplash(Self.enemySplashes[3].events)?.spoken == "9 damage, critical, super effective")
        #expect(FightAccessibility.enemySplash(Self.enemySplashes[0].events)?.spoken == "Miss")
        #expect(FightAccessibility.characterSplash(Self.characterSplashes[3].events)?.spoken == "Blocked 4, 2 damage")
        #expect(FightAccessibility.characterSplash(Self.characterSplashes[2].events)?.spoken == "Blocked 4")
        #expect(FightAccessibility.enemySplash([.turnStarted(turn: 2)]) == nil)
    }

    @Test("VoiceOver never hears a number for the enemy's coming move, for any species")
    func intentCarriesNoNumber() {
        for species in SpeciesRegistry.all {
            for index in species.moves.indices {
                let kind = FightSession.AttackKind(moveIndex: index, of: species)
                let move = species.moves[index]
                for panel in [FightSession.IntentPanel.unknown(kind: kind, tell: move.tell),
                              .revealed(kind: kind, move: move.name, gloss: FightCopy.gloss(for: kind), tell: move.tell)] {
                    let label = FightCopy.intentText(for: panel).accessibilityLabel
                    #expect(label.rangeOfCharacter(from: .decimalDigits) == nil, "\(species.name): \(label)")
                    #expect(FightAccessibility.intentSymbol(panel).text == nil)
                }
            }
        }
    }

    @Test("Every colour-coded fight mark is told apart without its colour")
    func colourIndependent() throws {
        let playable = try Self.session().hand[0]
        let unaffordable = FightSession.HandEntry(card: playable.card, isAffordable: false, isAvailable: true)
        let elements: [(String, [(name: String, cue: StateCue)])] = [
            ("stamina pip", [("full", FightAccessibility.staminaPip(isFull: true)),
                             ("spent", FightAccessibility.staminaPip(isFull: false))]),
            ("card cost", [("affordable", FightAccessibility.cost(playable)),
                           ("unaffordable", FightAccessibility.cost(unaffordable))]),
            ("prayer seal", Self.sealStates.map { ($0.name, FightAccessibility.seal($0.entry)) }),
            ("Protect Item", [("earned", FightAccessibility.protectItem(.init(level: 43, isEarned: true))),
                              ("locked", FightAccessibility.protectItem(.init(level: 43, isEarned: false)))]),
            ("intent symbol", Self.intentPanels().map { ($0.name, FightAccessibility.intentSymbol($0.panel)) }),
            ("enemy splash", Self.enemySplashes.map { ($0.name, FightAccessibility.enemySplash($0.events)!.cue) }),
            ("your splash", Self.characterSplashes.map { ($0.name, FightAccessibility.characterSplash($0.events)!.cue) }),
            ("Flee", [("open", FightAccessibility.flee(locked: false, level: 30)),
                      ("locked", FightAccessibility.flee(locked: true, level: 30))])
        ]
        for (element, states) in elements {
            let violations = ColourIndependence.violations(element: element, states: states)
            #expect(violations.isEmpty, "\(violations)")
        }
        #expect(FightAccessibility.cost(unaffordable).pattern == .struckThrough)
        #expect(FightAccessibility.seal(Self.sealStates[3].entry).pattern == .solidOutline)
        #expect(FightAccessibility.seal(Self.sealStates[1].entry).pattern == .dashedOutline)
        #expect(FightAccessibility.staminaPip(isFull: false).pattern == .hollow)
    }
}
