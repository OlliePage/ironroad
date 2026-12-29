import Foundation
import Testing

@testable import IronroadCore

/// The regions `wd-region-tiers` makes. That Swift makes them as the reference
/// does is `WorldGeneratorParityTests`' to say: its sweep has these very roads.
@Suite("What a beaten boss opens")
struct WorldRegionOpeningTests {
    @Test("A region made in turns with everybody else's requests is the one made in one go", arguments: ["player-0", "player-3"])
    func madeInTurns(player: String) async throws {
        let user = try UserID(player), levels: [Skill: Int] = [.chest: 99, .back: 40]
        let inTurns = try await WorldRegionOpening.regionInTurns(index: 1, for: user, levels: levels)
        #expect(try inTurns == WorldRegionOpening.region(index: 1, for: user, levels: levels))
    }

    @Test("Eight players' regions at every price build, by either way of every fork, with a last campfire three stops from the boss",
          arguments: [(1, 2), (2, 4), (3, 7), (4, 10), (5, 10), (11, 10)])
    func everyPriceBuilds(index: Int, price: Int) throws {
        var shortcuts = 0, forked = 0
        for player in 0..<8 {
            let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { offset, skill in
                (skill, 1 + (offset * 13 + player * 7) % 99)
            })
            let region = try WorldRegionOpening.region(index: index, for: try UserID("player-\(player)"), levels: levels)
            let road = region.legs.filter { $0.kind == "road" }
            #expect(road.allSatisfy { $0.costMP == price && (108...132).contains($0.lengthM) })

            let opened = try OpenedRegion(document: WorldJSON.parse(region.document.committedText))
            let forks = opened.payload.forks ?? []
            #expect(forks.count <= 2 && road.count == region.nodes.count - 1 + forks.count)
            if !forks.isEmpty { forked += 1 }
            #expect(opened.id == region.id && opened.payload.index == index && opened.movePointsPerLeg == price)
            let stops = opened.payload.stops
            let lastCamp = try #require(stops.lastIndex { $0.kind == "campfire" })
            #expect(lastCamp <= stops.count - 1 - 3)
            #expect(stops.last?.speciesID == region.boss?.id)

            // Two ways, as long as each other, one plainly harder, that meet
            // short of the boss.
            for fork in forks {
                #expect(fork.ways.count == 2 && fork.ways.count(where: \.isHarder) == 1)
                #expect(fork.ways.allSatisfy { $0.stops.count == fork.toLeg - fork.fromLeg - 1 && $0.stops.contains { $0.kind != "waypoint" } })
                #expect(fork.fromLeg >= 3 && fork.toLeg < stops.count - 1)
                let odds = fork.ways.sorted { $0.spoils < $1.spoils }.map(\.encounterPerMille)
                let dens = fork.ways.sorted { $0.spoils < $1.spoils }.map { $0.stops.count { $0.kind == "den" } }
                #expect(odds[1] > odds[0] || dens[1] > dens[0])
            }

            // Cheaper than the road, round nothing the player would miss, and
            // shut until somebody's own level opens it.
            #expect(opened.payload.shortcuts?.count ?? 0 == region.legs.count - road.count)
            for shortcut in opened.payload.shortcuts ?? [] {
                #expect(shortcut.cost < (shortcut.toLeg - shortcut.fromLeg) * price && !shortcut.isOpen)
                #expect(stops[shortcut.fromLeg + 1..<shortcut.toLeg].allSatisfy { $0.kind == "waypoint" })
                #expect(shortcut.toLeg < stops.count - 1)
            }

            if opened.payload.shortcuts != nil { shortcuts += 1 }

            for side in 0...1 {
                let walked = try #require(opened.taking(forks.map { $0.ways[side].id }, to: stops.count - 1))
                let stops = walked.payload.stops
                // What the server will walk: a kind for every stop, a table
                // for every gathering place, a creature the registry knows for
                // every den, and a boss.
                let constants = walked.constants(from: .default)
                try constants.validate()
                #expect(constants.regionLegCount(for: region.id) == stops.count && constants.regionLegCount(for: "lowlands") == nil)
                #expect(stops.allSatisfy { ($0.kind == "den") == ($0.speciesID != nil) || $0.kind == "boss" })
                #expect(stops.indices.allSatisfy { stops[$0].speciesID == constants.resident(regionID: region.id, leg: $0)?.rawValue })
                let formerSelf = try #require(constants.formerSelfLeg(for: region.id))
                #expect(!(opened.payload.shortcuts ?? []).contains { $0.skippedLegs.contains(formerSelf) })
                #expect(!forks.contains { $0.fromLeg < formerSelf && formerSelf < $0.toLeg })

                // Each leg rolls for what lives in the country it crosses.
                let wilds = try #require(constants.regionWilds[region.id])
                #expect(wilds.seed == UInt64(region.seed, radix: 16) && wilds.tier == min(3, 1 + index / 3))
                for leg in stops.indices.dropFirst() {
                    let drawn = road.first { $0.from == stops[leg - 1].id && $0.to == stops[leg].id }
                    #expect(wilds.legIDs[leg] == drawn?.id && drawn != nil)
                    #expect(wilds.country(onLeg: leg).biome == region.biome(atDepth: leg - 1).id)
                }
            }
        }
        #expect(forked == 8 && shortcuts >= 4, "every road divides, and nearly every one has a short cut")
    }

    @Test("The bosses follow the contract's order, and nobody is given another player's region")
    func bossesAndPlayers() throws {
        let owner = UserID.owner, friend = try UserID("friend")
        let bosses = try (1...4).map { try WorldRegionOpening.region(index: $0, for: owner, levels: [:]).boss?.id }
        #expect(bosses == ["moss_witch", "warden", "quarry_king", "ash_king"])
        #expect(try WorldRegionOpening.region(index: 1, for: owner, levels: [:]).id
            != WorldRegionOpening.region(index: 1, for: friend, levels: [:]).id)
    }

    @Test("A journey from a server that knows of no regions still decodes")
    func olderJourneyDecodes() throws {
        let body = Data(#"{"balance":3,"position":2,"regionID":"lowlands","spendable":3}"#.utf8)
        #expect(try APIJSONCoding.decode(JourneyStatePayload.self, from: body).region == nil)
    }
}
