import Foundation
import Testing

@testable import IronroadCore

/// Measures the numbers of rules v7, or finds hit points for them first, in one
/// process after one compile. Runs only when it is asked, with one line of JSON:
///
///     IRONROAD_FIGHT_SWEEP='{}' swift test --filter FightSweepTests
///
/// measures what ships, at every level. With `"fit":true` it first gives the
/// numbers a row at every level where a traveller steps up, read from the item
/// catalogue, and finds each creature's hit points there, how hard a boss's
/// second blow has to be, and a former self's hit points.
/// Shares are always printed for seeds that no number was found on, and each
/// level has seeds of its own. "strength" lays other values over the shipped
/// `CreatureStrength`, by its own names.
@Suite("Fight numbers tried")
struct FightSweepTests {
    struct Plan: Decodable {
        var strength: [String: JSONValue]?
        var superEffectivePercent: Int?
        var notVeryEffectivePercent: Int?
        var unguardedHeavyPercent: Int?
        var stoneSkinsPerFight: Int?
        /// Finds the numbers before it measures.
        var fit: Bool?
        var seeds: UInt64?
        /// Everything stops after this many seconds, a search half done too.
        var seconds: Double?

        func rules(with strength: CreatureStrength) -> CombatRules {
            .hard(strength, superEffectivePercent: superEffectivePercent ?? CombatRules.v7.superEffectivePercent,
                  notVeryEffectivePercent: notVeryEffectivePercent ?? CombatRules.v7.notVeryEffectivePercent,
                  unguardedHeavyPercent: unguardedHeavyPercent ?? CombatRules.v7.unguardedHeavyPercent,
                  stoneSkinsPerFight: stoneSkinsPerFight ?? CombatRules.v7.stoneSkinsPerFight ?? 1)
        }

        /// The shipped numbers with this plan's laid over them.
        func base() throws -> CreatureStrength {
            var whole = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(CreatureStrength.v7))
            for (key, value) in strength ?? [:] {
                try #require(whole[key] != nil, "\(key) is not one of CreatureStrength's numbers")
                whole[key] = value
            }
            return try JSONDecoder().decode(CreatureStrength.self, from: JSONEncoder().encode(whole))
        }
    }

    enum JSONValue: Codable, Equatable {
        case number(Int), numbers([Int]), table([String: Int]), rows([String: [Int]])
        init(from decoder: any Decoder) throws {
            let one = try decoder.singleValueContainer()
            if let value = try? one.decode(Int.self) {
                self = .number(value)
            } else if let value = try? one.decode([Int].self) {
                self = .numbers(value)
            } else if let value = try? one.decode([String: Int].self) {
                self = .table(value)
            } else {
                self = .rows(try one.decode([String: [Int]].self))
            }
        }
        func encode(to encoder: any Encoder) throws {
            var one = encoder.singleValueContainer()
            switch self {
            case .number(let value): try one.encode(value)
            case .numbers(let value): try one.encode(value)
            case .table(let value): try one.encode(value)
            case .rows(let value): try one.encode(value)
            }
        }
    }

    typealias Tally = FightPlayer.Tally

    /// One creature at one level.
    struct Cell: Sendable {
        let species: Species
        let level: Int
        var name: String { "\(species.id.rawValue) L\(level)" }
    }

    struct OutOfTime: Error {}

    static let asked = ProcessInfo.processInfo.environment["IRONROAD_FIGHT_SWEEP"]

    /// `seeds`, but another set at each level. With one set for all, a run of
    /// twenty levels is a single throw of the dice: neighbouring levels differed by
    /// 4 points in 100 where independent fights would by 9, and the unlucky run
    /// from 38 to 59 looked like a wall.
    static func dice(_ seeds: ClosedRange<UInt64>, at level: Int) -> ClosedRange<UInt64> {
        let from = UInt64(level) * 100_000
        return (seeds.lowerBound + from)...(seeds.upperBound + from)
    }

    static func cells(_ strength: CreatureStrength, at levels: [Int]) -> [Cell] {
        SpeciesRegistry.all.flatMap { species in
            levels.filter { $0 >= strength.ownLevel(of: species) }.map { Cell(species: species, level: $0) }
        }
    }

    /// `work` for everything in `items` at once, answers in the items' order.
    /// Past `end` it stops with `OutOfTime`; one piece is a few hundred fights.
    static func together<Item: Sendable, Answer: Sendable>(
        _ items: [Item], until end: Date, _ work: @escaping @Sendable (Item) throws -> Answer
    ) async throws -> [Answer] {
        try await withThrowingTaskGroup(of: (Int, Answer).self) { group in
            for (index, item) in items.enumerated() {
                group.addTask {
                    guard Date.now < end else { throw OutOfTime() }
                    return (index, try work(item))
                }
            }
            var answers = [Answer?](repeating: nil, count: items.count)
            for try await (index, answer) in group { answers[index] = answer }
            return answers.compactMap(\.self)
        }
    }

    @Test("Numbers tried", .enabled(if: FightSweepTests.asked != nil), .timeLimit(.minutes(10)))
    func sweep() async throws {
        let plan = try JSONDecoder().decode(Plan.self, from: Data(try #require(Self.asked).utf8))
        let begun = Date.now
        let end = begun.addingTimeInterval(plan.seconds ?? 480)
        func after() -> String { "after \(Int(Date.now.timeIntervalSince(begun))) s" }
        var strength = try plan.base()
        let steps = FightPlayer.steps(rules: .v7)
        for (level, new) in steps.sorted(by: { $0.key < $1.key }) { print("STEP L\(level): \(new.joined(separator: ", "))") }
        let everyLevel = Array(LevelCurve.minimumLevel...LevelCurve.maximumLevel)
        do {
            if plan.fit == true {
                strength = Self.rowed(strength, at: FightPlayer.rowLevels(for: strength, rules: .v7))
                strength = try await Self.fitted(strength, plan, until: end)
                let creatures = try Self.written(strength)
                print("NUMBERS \(after()): \(creatures)")
                strength.secondBlowPercent = try await Self.secondBlow(strength, plan, until: end)
                print("SECOND BLOW \(after()): \(strength.secondBlowPercent)")
                strength.formerSelfHitPointsPercent = try await Self.formerSelf(strength, plan, until: end)
                let everything = try Self.written(strength)
                print("NUMBERS \(after()), the former self's too: \(everything)")
            }
            print("KITS " + strength.rowLevels.map {
                "\($0): \(FightPlayer.shopKit(at: $0, rules: .v7))"
            }.joined(separator: ", "))
            let seeds = 1...max(1, plan.seeds ?? 100)
            try await Self.report(strength, at: everyLevel, steps: steps.keys.sorted(), plan, seeds: seeds, until: end)
            print("  \(after())")
            try await Self.reportFormerSelf(strength, at: everyLevel, plan, seeds: seeds, until: end)
            print("  \(after())")
            try await Self.reportKits(strength, plan, seeds: seeds, until: end)
            print("  \(after())")
        } catch is OutOfTime {
            print("STOPPED \(after()): out of time")
        }
    }

    static func written(_ strength: CreatureStrength) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(strength), as: UTF8.self)
    }

    // MARK: Looking

    /// The share of wins aimed at for a creature whose blows are known.
    static func aim(_ species: Species) -> Double { species.isBoss ? 0.5 : 0.75 }

    /// The number between `low` and `high` at which `share`, which falls as the
    /// number rises, comes to `aim`. Looked for in logarithms: as many times too
    /// few as too many.
    static func number(
        from low: Double, to high: Double, steps: Int, aim: Double, until end: Date, share: (Int) throws -> Double
    ) throws -> Double {
        var (low, high) = (log(low), log(high))
        for _ in 0..<steps {
            guard Date.now < end else { throw OutOfTime() }
            let middle = (low + high) / 2
            if try share(max(1, Int(exp(middle).rounded()))) > aim { low = middle } else { high = middle }
        }
        return exp((low + high) / 2)
    }

    /// `strength` with its rows given at other levels, and the same between them.
    static func rowed(_ strength: CreatureStrength, at levels: [Int]) -> CreatureStrength {
        var rowed = strength
        func given(_ values: [Int]) -> [Int] { levels.map { strength.row(values, at: $0) } }
        rowed.rowLevels = levels
        rowed.heaviestBlow = given(strength.heaviestBlow)
        rowed.secondBlowPercent = given(strength.secondBlowPercent)
        rowed.hitPoints = strength.hitPoints.mapValues(given)
        rowed.formerSelfHitPointsPercent = given(strength.formerSelfHitPointsPercent)
        return rowed
    }

    /// Hit points for each creature at each of its levels, looked for around
    /// the ones it has.
    static func fitted(_ start: CreatureStrength, _ plan: Plan, until end: Date) async throws -> CreatureStrength {
        let levels = start.rowLevels
        let cells = Self.cells(start, at: levels)
        let near = cells.map { cell -> Double in
            Double(start.row(start.hitPoints[cell.species.id.rawValue] ?? [], at: cell.level))
        }
        let found: [Double] = try await together(Array(cells.indices), until: end) { index in
            let cell = cells[index]
            var alone = start
            return try Self.number(
                from: near[index] / 1.6, to: near[index] * 1.6, steps: 6, aim: aim(cell.species), until: end
            ) { hitPoints in
                alone.hitPoints[cell.species.id.rawValue] = levels.map { _ in hitPoints }
                return try FightPlayer.tenth.meets(
                    .creature(cell.species), level: cell.level, seeds: Self.dice(10_001...10_120, at: cell.level),
                    rules: plan.rules(with: alone)).share
            }
        }
        var strength = start
        for species in SpeciesRegistry.all {
            let own = cells.indices.filter { cells[$0].species.id == species.id }
            guard let first = own.first else { continue }
            // What never falls is how many blows it takes: its hit points, and what
            // its defence takes off each.
            let lasting = own.map { Double(100 + start.meeting(species, against: cells[$0].level).defence) / 100 }
            let rising = zip(Self.rising(zip(own, lasting).map { found[$0] * $1 }), lasting)
                .map { max(1, Int(($0 / $1).rounded())) }
            let below = levels.filter { $0 < cells[first].level }.map { _ in rising[0] }
            strength.hitPoints[species.id.rawValue] = below + rising
            // What the arithmetic had wrong, or could not find within its reach.
            var moved: [String] = []
            for (place, index) in own.enumerated() {
                let ratio = found[index] / near[index]
                let edge = ratio > 1.55 || ratio < 1 / 1.55 ? " AT THE EDGE" : ""
                guard ratio > 1.1 || ratio < 0.9 else { continue }
                let level = cells[index].level
                moved.append("L\(level) \(Int(near[index])) to \(Int(found[index])), set \(rising[place])\(edge)")
            }
            if !moved.isEmpty { print("MOVED \(species.id.rawValue): \(moved.joined(separator: "; "))") }
        }
        return strength
    }

    /// What a boss's second blow does to somebody with no Block up, so that
    /// whoever meets a boss of a level for the first time wins about one time in
    /// nine. One number for all of them: it changes nothing for whoever knows it.
    static func secondBlow(_ start: CreatureStrength, _ plan: Plan, until end: Date) async throws -> [Int] {
        let levels = start.rowLevels
        let found: [Double?] = try await together(levels, until: end) { level in
            let met = SpeciesRegistry.all.filter { $0.isBoss && start.ownLevel(of: $0) <= level }
            guard !met.isEmpty else { return nil }
            let seeds = Self.dice(10_001...(10_000 + UInt64(320 / met.count)), at: level)
            var alone = start
            func won(_ percent: Int) throws -> Double {
                alone.secondBlowPercent = levels.map { _ in percent }
                let rules = plan.rules(with: alone)
                var all = Tally()
                for species in met {
                    let its = try FightPlayer.first.meets(.creature(species), level: level, seeds: seeds, rules: rules)
                    all = all + its
                }
                return all.share
            }
            // Where the opening one is enough there is no second.
            if try won(100) <= 0.11 { return 100 }
            return try Self.number(from: 150, to: 500, steps: 6, aim: 0.11, until: end, share: won)
        }
        // Whoever comes below a boss's own level meets what somebody at it would.
        let first = found.compactMap(\.self).first ?? 100
        return found.map { Int(($0 ?? first).rounded()) }
    }

    /// The nearest row to `values` that never falls: where one does, it and
    /// those before it share their mean, so neither end pays for the other.
    static func rising(_ values: [Double]) -> [Double] {
        var runs: [(sum: Double, count: Int)] = []
        for value in values {
            runs.append((sum: log(value), count: 1))
            while runs.count > 1 {
                let last = runs[runs.count - 1]
                let before = runs[runs.count - 2]
                guard before.sum / Double(before.count) > last.sum / Double(last.count) else { break }
                runs.removeLast(2)
                runs.append((sum: before.sum + last.sum, count: before.count + last.count))
            }
        }
        return runs.flatMap { run in [Double](repeating: exp(run.sum / Double(run.count)), count: run.count) }
    }

    /// What a former self needs of its own hit points at each level for an even
    /// fight with somebody exactly as strong who knows it.
    static func formerSelf(_ start: CreatureStrength, _ plan: Plan, until end: Date) async throws -> [Int] {
        let levels = start.rowLevels
        let found: [Double] = try await together(levels, until: end) { level in
            var alone = start
            return try Self.number(from: 40, to: 700, steps: 8, aim: 0.5, until: end) { percent in
                alone.formerSelfHitPointsPercent = levels.map { _ in percent }
                return try FightPlayer.tenth.meets(
                    .formerSelf(ahead: 0), level: level, seeds: Self.dice(10_001...10_200, at: level),
                    rules: plan.rules(with: alone)).share
            }
        }
        return found.map { Int($0.rounded()) }
    }

    // MARK: Telling

    static func told(_ tally: Tally) -> String {
        tally.fights == 0 ? "-"
            : "\((tally.share * 1_000).rounded() / 10)%/\((tally.averageTurns * 10).rounded() / 10)t"
    }

    static func reportFormerSelf(
        _ strength: CreatureStrength, at every: [Int], _ plan: Plan, seeds: ClosedRange<UInt64>, until end: Date
    ) async throws {
        let rules = plan.rules(with: strength)
        for ahead in [0, -10, -3, 1, FightDifficultyTests.softness, 10] {
            let reach = LevelCurve.minimumLevel...LevelCurve.maximumLevel
            let levels = (ahead == 0 ? every : strength.rowLevels).filter { reach.contains($0 + ahead) }
            let rows: [[Tally]] = try await together(levels, until: end) { level in
                try FightPlayer.allCases.map {
                    try $0.meets(.formerSelf(ahead: ahead), level: level, seeds: Self.dice(seeds, at: level), rules: rules)
                }
            }
            let all: [Tally] = FightPlayer.allCases.indices.map { player in
                rows.map { $0[player] }.reduce(Tally(), +)
            }
            let longest = rows.map { $0[FightPlayer.allCases.count - 1].averageTurns }.max() ?? 0
            let each = zip(levels, rows).map { level, row in "L\(level) \(row.map(told).joined(separator: " "))" }
            print("FORMER SELF \(ahead) ahead (careless, first, known): \(all.map(told).joined(separator: " ")), "
                  + "longest \(longest) turns | \(each.joined(separator: " | "))")
        }
    }

    static func reportKits(
        _ strength: CreatureStrength, _ plan: Plan, seeds: ClosedRange<UInt64>, until end: Date
    ) async throws {
        let cells = Self.cells(strength, at: strength.rowLevels)
        let rules = plan.rules(with: strength)
        let shares: [[Tally]] = try await together(cells, until: end) { cell in
            try [FightPlayer.Kit.best, .brokenArmour, .broken].map {
                try FightPlayer.tenth.meets(
                    .creature(cell.species), level: cell.level, seeds: Self.dice(seeds, at: cell.level), rules: rules, kit: $0)
            }
        }
        print("KNOWN in the best gear, in broken armour, with everything broken")
        for isBoss in [true, false] {
            let rows = cells.indices.filter { cells[$0].species.isBoss == isBoss }
            let columns: [String] = [0, 1, 2].map { column in
                let tallies: [Tally] = rows.map { shares[$0][column] }
                return told(tallies.reduce(Tally(), +))
            }
            print("  \(isBoss ? "bosses" : "the rest"): \(columns.joined(separator: " "))")
        }
    }

    static func report(
        _ strength: CreatureStrength, at levels: [Int], steps: [Int], _ plan: Plan, seeds: ClosedRange<UInt64>,
        until end: Date
    ) async throws {
        let cells = Self.cells(strength, at: levels)
        let rules = plan.rules(with: strength)
        let names = ["careless", "careless in the best gear", "first", "known"]
        let shares: [[Tally]] = try await together(cells, until: end) { cell in
            func meets(_ player: FightPlayer, _ kit: FightPlayer.Kit = .shop) throws -> Tally {
                try player.meets(
                    .creature(cell.species), level: cell.level, seeds: Self.dice(seeds, at: cell.level), rules: rules, kit: kit)
            }
            return [try meets(.careless), try meets(.careless, .best), try meets(.first), try meets(.tenth)]
        }
        func pooled(_ indices: [Int]) -> String {
            let columns: [String] = names.indices.map { column in
                let tallies: [Tally] = indices.map { shares[$0][column] }
                return told(tallies.reduce(Tally(), +))
            }
            return columns.joined(separator: " ")
        }
        print("SHARES at every level: \(names.joined(separator: ", "))")
        for isBoss in [true, false] {
            let rows = cells.indices.filter { cells[$0].species.isBoss == isBoss }
            print("  \(isBoss ? "bosses" : "the rest") in all: \(pooled(rows))")
            for level in levels { print("    L\(level): \(pooled(rows.filter { cells[$0].level == level }))") }
            for species in SpeciesRegistry.all where species.isBoss == isBoss {
                let its = rows.filter { cells[$0].species.id == species.id }
                print("    \(species.id.rawValue): \(pooled(its)) | " + its.map {
                    "L\(cells[$0].level) \(shares[$0].prefix(4).map(told).joined(separator: " "))"
                }.joined(separator: " | "))
            }
        }
        // Whoever stands just below a step has to be in the same game.
        for step in steps {
            let sides: [String] = [step - 1, step].map { level in
                let here = cells.indices.filter { cells[$0].level == level }
                let bosses = pooled(here.filter { cells[$0].species.isBoss })
                let rest = pooled(here.filter { !cells[$0].species.isBoss })
                return "L\(level) bosses \(bosses), the rest \(rest)"
            }
            print("ACROSS \(sides.joined(separator: " | "))")
        }
        let inside = cells.indices.filter { index in
            let isBoss = cells[index].species.isBoss
            return (isBoss ? 0.35...0.65 : 0.6...0.9).contains(shares[index][3].share)
        }
        print("INSIDE \(inside.count) of \(cells.count) pairs")
        // One line for each pair outside its limit, with what explains it.
        for (cell, share) in zip(cells, shares) {
            let isBoss = cell.species.isBoss
            var over: [String] = []
            if share[0].share > 0.01 { over.append("careless wins \(told(share[0]))") }
            if share[1].share > 0.01 { over.append("careless in the best gear wins \(told(share[1]))") }
            if isBoss, share[2].share > 0.3 { over.append("a first meeting is won \(told(share[2]))") }
            if share[2].share > share[3].share + 0.05 { over.append("first \(told(share[2])) beats known \(told(share[3]))") }
            if !(isBoss ? 0.35...0.65 : 0.6...0.9).contains(share[3].share) { over.append("known wins \(told(share[3]))") }
            if !(4...12).contains(share[3].averageTurns) { over.append("known takes \(share[3].averageTurns) turns") }
            guard !over.isEmpty else { continue }
            let met = strength.meeting(cell.species, against: cell.level)
            func brought(_ player: FightPlayer, _ kit: FightPlayer.Kit) -> String {
                let input = player.input(against: .creature(cell.species), level: cell.level, rules: rules, kit: kit)
                let block = (try? FightState(input: input, rules: rules))?.blockValue ?? 0
                let weapon = input.weapon?.rawValue ?? "bare hands"
                let body = input.character
                return "\(weapon) armour \(input.armourDefence) stamina \(body.stamina)+\(body.staminaRegen) "
                    + "hit points \(body.hitPoints) block \(block)"
            }
            let blows = met.moves.map(\.power)
            let weak = met.weakness?.rawValue ?? "-"
            let resists = met.resistances.map(\.rawValue)
            let parts: [String] = [
                "LIMIT \(cell.name): \(over.joined(separator: "; "))",
                "it has \(met.hitPoints) hit points, defence \(met.defence), blows \(blows), weak \(weak), resists \(resists)",
                "careless \(brought(.careless, .shop))",
                "best \(brought(.careless, .best))",
                "known \(brought(.tenth, .shop))"
            ]
            print(parts.joined(separator: " | "))
        }
    }
}
