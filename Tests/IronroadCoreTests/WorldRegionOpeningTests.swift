import Foundation
import Testing

@testable import IronroadCore

/// The regions `wd-region-tiers` makes. That Swift makes them as the reference
/// does is `WorldGeneratorParityTests`' to say: its sweep has these very roads.
@Suite("What a beaten boss opens")
struct WorldRegionOpeningTests {
    @Test("Eight players' regions at every price build, on one road at one price, with a last campfire three stops from the boss",
          arguments: [(1, 2), (2, 4), (3, 7), (4, 10), (5, 10), (11, 10)])
    func everyPriceBuilds(index: Int, price: Int) throws {
        var shortcuts = 0
        for player in 0..<8 {
            let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { offset, skill in
                (skill, 1 + (offset * 13 + player * 7) % 99)
            })
            let region = try WorldRegionOpening.region(index: index, for: try UserID("player-\(player)"), levels: levels)
            let road = region.legs.filter { $0.kind == "road" }
            #expect(road.allSatisfy { $0.costMP == price && (108...132).contains($0.lengthM) })
            #expect(road.count == region.nodes.count - 1)

            let opened = try OpenedRegion(document: WorldJSON.parse(region.document.committedText))
            #expect(opened.id == region.id && opened.payload.index == index && opened.movePointsPerLeg == price)
            let stops = opened.payload.stops
            let lastCamp = try #require(stops.lastIndex { $0.kind == "campfire" })
            #expect(lastCamp <= stops.count - 1 - 3)
            #expect(stops.last?.speciesID == region.boss?.id)

            // What the server will walk: a kind for every stop, a table for
            // every gathering place and a boss the registry knows.
            let constants = opened.constants(from: .default)
            try constants.validate()
            #expect(constants.regionLegCount(for: region.id) == stops.count && constants.regionLegCount(for: "lowlands") == nil)
            #expect(stops.allSatisfy { ($0.kind == "den") == ($0.speciesID != nil) || $0.kind == "boss" })
            // Whoever the map shows at a den or at the end is who can be fought there.
            for (leg, stop) in stops.enumerated() {
                #expect(constants.resident(regionID: region.id, leg: leg)?.rawValue == stop.speciesID)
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
            let formerSelf = try #require(constants.formerSelfLeg(for: region.id))
            #expect(!(opened.payload.shortcuts ?? []).contains { $0.skippedLegs.contains(formerSelf) })

            // Each leg rolls for what lives in the country it crosses.
            let wilds = try #require(constants.regionWilds[region.id])
            #expect(wilds.seed == UInt64(region.seed, radix: 16) && wilds.tier == min(3, 1 + index / 3))
            let depths = Dictionary(uniqueKeysWithValues: region.nodes.map { ($0.id, $0.depth) })
            for drawn in road {
                let leg = try #require(depths[drawn.to])
                #expect(wilds.legIDs[leg] == drawn.id)
                #expect(wilds.country(onLeg: leg).biome == region.biome(atDepth: leg - 1).id)
            }
        }
        #expect(shortcuts >= 6, "nearly every road should have one")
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
