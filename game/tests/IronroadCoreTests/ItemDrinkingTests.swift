import Foundation
import Testing
@testable import IronroadCore

@Suite("Drinking a shake or a potion")
struct ItemDrinkingTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - The rule

    @Test("Only the two creatine shakes, a tenth each, and the Bonus XP Potion, which doubles, do anything")
    func whatADrinkDoes() {
        #expect(ItemDrinking.boostMultiplier == 1.1 && ItemDrinking.potionMultiplier == 2)
        #expect(["creatine_shake", "fortified_creatine_shake", "bonus_xp_potion", "whey_shake", "preservation_potion"]
            .map { ItemDrinking.multiplier(for: $0) } == [1.1, 1.1, 2, nil, nil])
        #expect(ItemDrinking.message(for: "bonus_xp_potion") == "You drink the bonus XP potion. Your next lifting XP is doubled.")
        #expect(ItemDrinking.message(for: "creatine_shake")
            == "You drink the creatine shake. Your next lifting XP is 10% higher.")
        #expect(ItemDrinking.message(for: "fortified_creatine_shake")
            == "You drink the thick creatine shake. Your next lifting XP is 10% higher.")
        #expect(Set(ItemCatalog.all.map(\.id).filter { ItemDrinking.message(for: $0) != nil })
            == ["creatine_shake", "fortified_creatine_shake", "bonus_xp_potion"])
    }

    @Test("Every line about the boost calls it lifting XP, and the copy scan reads them all")
    func boostLinesAreScanned() {
        let scanned = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "drinks" }.map(\.text)
        #expect(Set(scanned) == ([
            "You drink the creatine shake. Your next lifting XP is 10% higher.",
            "You drink the thick creatine shake. Your next lifting XP is 10% higher.",
            "Your next lifting XP is already 10% higher, so this one stays in your bag.",
            "Drink",
            "Your next lifting XP is 10% higher.",
            "Couldn't confirm the drink. Trying again is safe: the same one is never drunk twice.",
            "Your earlier drink had landed.",
            "It has been used, and nothing was drunk this time.",
            "1.1× lifting XP",
            "Includes your shake, 1.1× lifting XP.",
            "You drink the bonus XP potion. Your next lifting XP is doubled.",
            "Your next lifting XP is already doubled, so this one stays in your bag.",
            "Your next lifting XP is doubled.",
            "2× lifting XP",
            "Includes your potion, 2× lifting XP.",
            "Drink it and your next lifting XP is 10% higher.",
            "Drink it and your next lifting XP is doubled."
        ] as Set).union(ItemDrinking.guide))
    }

    @Test("An item's page says what drinking it does before it is drunk, and the guide says how a drink waits")
    func whatItWouldDo() {
        #expect(["creatine_shake", "fortified_creatine_shake", "bonus_xp_potion", "whey_shake", "lamp_lesser"].map(ItemDrinking.fact) == [
            "Drink it and your next lifting XP is 10% higher.", "Drink it and your next lifting XP is 10% higher.",
            "Drink it and your next lifting XP is doubled.", nil, nil
        ])
        #expect(ItemDrinking.guide == [
            "Choose Drink on a creatine shake and your next lifting XP is 10% higher. A Bonus XP Potion doubles it.",
            "The drink waits until that XP arrives, and only one can wait at a time. A potion also waits out a comeback bonus, so no XP is doubled twice."
        ])
    }

    @Test("A waiting boost is told in the words of the drink that left it, and nothing is promised for anything else")
    func waitingLine() {
        for item in ["creatine_shake", "fortified_creatine_shake"] as [ItemID] {
            #expect(ItemDrinking.waitingMessage(for: [item]) == "Your next lifting XP is 10% higher.")
        }
        #expect(ItemDrinking.waitingMessage(for: ["bonus_xp_potion"]) == "Your next lifting XP is doubled.")
        #expect(ItemDrinking.waitingMessage(for: []) == nil)
        // A newer server may let something else wait; this build cannot say what that does.
        #expect(ItemDrinking.waitingMessage(for: ["whey_shake", "no_such_item"]) == nil)
        #expect(ItemDrinking.waitingMessage(for: ["no_such_item", "creatine_shake"]) == "Your next lifting XP is 10% higher.")
        // The server refuses a second drink by naming what the first one does, one left by a newer server included.
        #expect(ItemDrinking.alreadyWaitingMessage(for: "no_such_item")
            == "Your next lifting XP is already higher, so this one stays in your bag.")
    }

    /// Both together on a bonus weekend with fresh legs would pay 6.6 times.
    /// Decision 2 keeps weekends at 1.5 because, at that figure, skipping
    /// training to earn the comeback bonus pays.
    @Test("No workout is doubled twice: a potion waits for one without the comeback bonus, and a shake need not")
    func aPotionWaitsForAWorkoutNotAlreadyDoubled() {
        let potion = WorkoutDrinkPayload(itemID: "bonus_xp_potion", multiplier: ItemDrinking.potionMultiplier)
        let shake = WorkoutDrinkPayload(itemID: "creatine_shake", multiplier: ItemDrinking.boostMultiplier)
        #expect(potion.isUsed(withComeback: 1) && !potion.isUsed(withComeback: Comeback.multiplier))
        #expect(shake.isUsed(withComeback: 1) && shake.isUsed(withComeback: Comeback.multiplier))
    }

    @Test("The Log names the drink and the factor that workout was paid, not today's")
    func usedLine() throws {
        for (item, multiplier, name, effect) in [("creatine_shake", 1.1, "Creatine Shake", "1.1× lifting XP"),
                                                 ("fortified_creatine_shake", 1.25, "Thick Creatine Shake", "1.25× lifting XP"),
                                                 ("bonus_xp_potion", 2, "Bonus XP Potion", "2× lifting XP"),
                                                 ("creatine_shake", 2, "Creatine Shake", "2× lifting XP")] as [(ItemID, Double, String, String)] {
            let line = try #require(ItemDrinking.usedLine(for: WorkoutDrinkPayload(itemID: item, multiplier: multiplier)))
            #expect(line.name == name && line.effect == effect)
        }
        #expect(ItemDrinking.usedLine(for: WorkoutDrinkPayload(itemID: "no_such_item", multiplier: 1.1)) == nil)
    }

    @Test("The request and the answer keep the names the app sends and reads")
    func wireNames() throws {
        let request = ItemDrinkRequest(requestID: "33333333-3333-4333-8333-333333333333", itemID: "creatine_shake")
        #expect(String(decoding: try APIJSONCoding.encode(request), as: UTF8.self).contains(#""itemID":"creatine_shake""#))
        #expect(try APIJSONCoding.decode(ItemDrinkRequest.self, from: APIJSONCoding.encode(request)) == request)
        let answer = ItemDrinkResponse(bag: BagPayload(stacks: [ItemStack(itemID: "whey_shake", quantity: 1)], worn: [], coins: 0),
                                       itemID: "creatine_shake", message: "Gulp.", duplicate: true)
        let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(answer)) as? [String: Any])
        #expect(Set(object.keys) == ["bag", "itemID", "message", "duplicate"])
        #expect(try APIJSONCoding.decode(ItemDrinkResponse.self, from: APIJSONCoding.encode(answer)) == answer)
    }

    // MARK: - The award it pays into

    /// One workout with some Prayer in it, which a shake must not touch.
    private func entry(_ id: String = "w", drink: Double, weekend: Double = 1, comeback: Double = 1,
                       gear: [String: [Skill: Double]] = [:], energy: Double? = 1) -> ProjectionEntry {
        let sets = [LiftingXP.Set(weightKilograms: 100, repetitions: 5, kind: .normal),
                    LiftingXP.Set(weightKilograms: 90, repetitions: 8, kind: .normal)]
        return .workout(WorkoutEntry(
            id: id, occurredAt: date, scoringVersion: ScoringVersion.v1.id,
            exercises: [
                .init(id: "bench", sets: sets, attribution: [.init(skill: .chest, share: 0.8), .init(skill: .prayer, share: 0.2)]),
                .init(id: "curl", sets: sets, attribution: [.init(skill: .biceps, share: 1)])
            ],
            energyMultiplier: energy, bodyMassKilograms: nil, deleted: false, modifiersByExerciseID: gear,
            trainingMultiplier: weekend, comebackMultiplier: comeback, drinkMultiplier: drink))
    }

    private func replay(_ entries: ProjectionEntry...) throws -> ProjectionState {
        try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: date)
    }

    private func xp(_ state: ProjectionState, _ id: String = "w") -> [Skill: Double] {
        Dictionary(uniqueKeysWithValues: state.xpEvents.filter { $0.workoutID == id }.map { ($0.skill, $0.xp) })
    }

    private func close(_ actual: Double?, _ expected: Double, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs((actual ?? .nan) - expected) < 1e-8, "expected \(expected), got \(String(describing: actual))",
                sourceLocation: sourceLocation)
    }

    @Test("The boost raises every lifting skill in the award and nothing else")
    func onlyLiftingXPIsBoosted() throws {
        let (plain, boosted) = (try replay(entry(drink: 1)), try replay(entry(drink: 1.1)))
        #expect(Set(xp(plain).keys) == [.chest, .biceps, .prayer])
        close(xp(boosted)[.chest], xp(plain)[.chest]! * 1.1)
        close(xp(boosted)[.biceps], xp(plain)[.biceps]! * 1.1)
        #expect(xp(boosted)[.prayer] == xp(plain)[.prayer])
        // The sets still add up to their skill's award.
        for (skill, amount) in xp(boosted) {
            close(boosted.setXP.filter { $0.skill == skill }.reduce(0) { $0 + $1.xp }, amount)
        }
        // Bag loot, Move Points and personal bests are judged on what was done, not on what was drunk.
        let (base, plainBase) = (try #require(boosted.baseAwards.first), try #require(plain.baseAwards.first))
        close(base.baseXPBeforeP, try #require(plainBase.baseXPBeforeP))
        close(base.unmodifiedBaseXP, try #require(plainBase.unmodifiedBaseXP))
        #expect(boosted.movePointAwards == plain.movePointAwards)
        #expect(boosted.rollingBests == plain.rollingBests)
    }

    @Test("The boost multiplies with worn gear, a bonus weekend and a comeback")
    func boostStacks() throws {
        // The approved draft's own check: full Blackiron, the Blued-Steel
        // Barbell on barbell work, and one Creatine Shake.
        let blackiron = 1.938576, barbell = 1.1
        let gear: [String: [Skill: Double]] = ["bench": [.chest: blackiron * barbell], "curl": [.biceps: blackiron]]
        let plain = xp(try replay(entry(drink: 1)))
        let dressed = xp(try replay(entry(drink: 1.1, gear: gear)))
        #expect(abs(dressed[.chest]! / plain[.chest]! - 2.345677) < 1e-6)
        #expect(abs(dressed[.biceps]! / plain[.biceps]! - blackiron * 1.1) < 1e-6)
        let weekend = xp(try replay(entry(drink: 1.1, weekend: BonusWeekend.multiplier)))
        close(weekend[.chest], plain[.chest]! * 1.5 * 1.1)
        close(weekend[.prayer], plain[.prayer]! * 1.5)
        let returning = xp(try replay(entry(drink: 1.1, weekend: BonusWeekend.multiplier, comeback: Comeback.multiplier)))
        close(returning[.chest], plain[.chest]! * 1.5 * 2 * 1.1)
        close(returning[.prayer], plain[.prayer]! * 1.5 * 2)
    }

    @Test("Muscle memory on a lifting skill is part of the award, so it is boosted too")
    func muscleMemoryIsBoosted() throws {
        let peak = ProjectionEntry.derivedAward(DerivedAwardEntry(
            id: "peak", occurredAt: date.addingTimeInterval(-200 * 86_400), scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 40)), .prayer: Double(LevelCurve.xp(forLevel: 40))], source: "health"))
        func bonus(_ drink: Double) throws -> [Skill: Double] {
            let state = try replay(peak, entry(drink: drink))
            return Dictionary(uniqueKeysWithValues: state.muscleMemoryEvents.filter { $0.workoutID == "w" }.map { ($0.skill, $0.xpBonus) })
        }
        let (plain, boosted) = (try bonus(1), try bonus(1.1))
        #expect(plain[.chest]! > 0 && plain[.prayer]! > 0)
        close(boosted[.chest], plain[.chest]! * 1.1)
        #expect(boosted[.prayer] == plain[.prayer])
    }

    @Test("A stored boost that could lower XP, or is not a number, stops the replay", arguments: [0.9, 0, -1.1, .nan, .infinity])
    func badBoostIsRefused(drink: Double) {
        #expect(throws: Projection.Error.invalidEntry) { try replay(entry(drink: drink)) }
    }

    @Test("A forecast that has to assume the Energy result keeps the boost the workout was paid")
    func forecastKeepsThePaidBoost() throws {
        func chest(_ drink: Double) throws -> Double {
            let folded = try XPForecast.fold(stream: [entry(drink: drink, energy: nil)], versions: ScoringVersion.registry, asOf: date,
                                             kineticsWallet: .init(balance: 0, remainderUnits: 0), pendingEnergyMultiplier: 1)
            return try folded.state.accumulator.totals(evaluateDecayThrough: date)[.chest]!.earned
        }
        let plain = try chest(1)
        #expect(plain > 0)
        close(try chest(1.1), plain * 1.1)
    }
}
