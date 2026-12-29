import Foundation

/// The world map's one derived number (Move Points) and the pure folds over
/// the append-only logs that turn it, plus every spend, campfire rest and
/// knock-out, into a balance and a position.
///
/// Dependency-free, following `RecoveryEnergy`'s precedent: both server and
/// app can evaluate this without a database, and nothing here ever touches
/// `xp_event`, `xp_award` or `workout_set_xp` — deleting the feature leaves
/// every skill level exactly where it was.
public enum Journey {
    /// The leg every region starts from: its entrance.
    public static let entranceLeg = 0

    /// Every calibrated number the movement mechanic depends on, named so a
    /// reviewer can find each one here and nowhere else.
    public struct Constants: Sendable, Equatable {
        /// `movePoints = round(baseSessionXP × energyMultiplier / xpPerMovePoint)`.
        /// The product document's own open calibration decision; 1,000 is the
        /// divisor its worked table was written against.
        public var xpPerMovePoint: Double
        /// Move Points spent per leg advanced. The product document leaves
        /// this open; 1 is the identity the acceptance table's numbers were
        /// written against.
        public var movePointsPerLeg: Int
        /// Leg count per authored region, keyed by region identifier: the
        /// number of legs, so the last reachable leg index is one less.
        /// `WorldMapRegion.lowlands.legCount` lives in the orchestration
        /// target this server does not import, so this is the server's own
        /// small mirror of it — one entry until a second region is authored.
        /// `WorldMapRegionTests.journeyMirrorsTheLegCount` pins the two.
        public var regionLegCounts: [String: Int]
        /// The node kind at each authored leg, keyed by region then leg
        /// index: the server's own mirror of `WorldMapRegion.lowlands.nodes`
        /// (Decision 1 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`),
        /// for the same reason `regionLegCounts` mirrors `legCount` — the
        /// orchestration target this server does not import.
        /// `WorldMapRegionTests.journeyMirrorsTheNodeKinds` pins the two
        /// together, beside `journeyMirrorsTheLegCount`.
        public var regionNodeKinds: [String: [Int: JourneyNodeKind]]
        /// The gather table id at each gather leg, keyed by region then leg
        /// index — the server's own mirror of `WorldMapRegion.lowlands`'s
        /// `gatherTableID`s, for the same reason `regionNodeKinds` mirrors
        /// the node kinds. `WorldMapRegionTests.journeyMirrorsTheGatherTables`
        /// pins the two together. A leg absent here that is not a `.gather`
        /// leg is fine; every `.gather` leg must have an entry, checked by
        /// `validate()`.
        public var regionGatherTables: [String: [Int: String]]
        /// The boss at the end of each region's road, keyed by region: the
        /// server's own mirror of the boss node's `speciesID` in
        /// `WorldMapRegion.lowlands`, for the same reason `regionNodeKinds`
        /// mirrors the node kinds. `WorldMapRegionTests.journeyMirrorsTheBoss`
        /// pins the two together. A region with a `.boss` leg must have an
        /// entry, checked by `validate()`.
        public var regionBosses: [String: SpeciesID]
        /// The creature at each den, keyed by region then leg: the server's own
        /// mirror of the den nodes' `speciesID`, pinned by
        /// `WorldMapRegionTests.journeyMirrorsTheDens`. Every `.den` leg must
        /// have an entry, checked by `validate()`: without one its creature
        /// could never be fought.
        public var regionDens: [String: [Int: SpeciesID]]
        /// What can step onto each region's road, keyed by region. A region
        /// absent here has a quiet road.
        /// `WorldMapRegionTests.journeyMirrorsTheRoad` pins the leg ids to the
        /// authored nodes.
        public var regionWilds: [String: Wilds]
        /// The stops not everybody comes to, keyed by region: those a short cut
        /// goes round (`wd-shortcuts`), and those on one way of a fork.
        public var regionLegsGoneRound: [String: Set<Int>] = [:]
        /// How many times over what is beaten on a leg pays, keyed by region:
        /// the legs of a fork's harder way. Once, on any leg not here.
        public var regionSpoils: [String: [Int: Int]] = [:]

        public init(
            xpPerMovePoint: Double = 1_000,
            movePointsPerLeg: Int = 1,
            regionLegCounts: [String: Int] = ["lowlands": 12],
            regionNodeKinds: [String: [Int: JourneyNodeKind]] = [
                "lowlands": [
                    0: .waypoint, 1: .waypoint, 2: .campfire, 3: .merchant,
                    4: .gather, 5: .treasure, 6: .event, 7: .waypoint,
                    8: .den, 9: .campfire, 10: .gather, 11: .boss
                ]
            ],
            regionGatherTables: [String: [Int: String]] = [
                "lowlands": [4: "orchard", 10: "spring"]
            ],
            regionBosses: [String: SpeciesID] = ["lowlands": "anvil"],
            regionDens: [String: [Int: SpeciesID]] = ["lowlands": [8: "moor_bandit"]],
            regionWilds: [String: Wilds] = ["lowlands": .lowlands]
        ) {
            self.xpPerMovePoint = xpPerMovePoint
            self.movePointsPerLeg = movePointsPerLeg
            self.regionLegCounts = regionLegCounts
            self.regionNodeKinds = regionNodeKinds
            self.regionGatherTables = regionGatherTables
            self.regionBosses = regionBosses
            self.regionDens = regionDens
            self.regionWilds = regionWilds
        }

        public static let `default` = Constants()

        public func regionLegCount(for regionID: String) -> Int? {
            regionLegCounts[regionID]
        }

        /// The node kind at one leg of one region, or nil for a region or leg
        /// this mirror does not carry.
        public func nodeKind(regionID: String, leg: Int) -> JourneyNodeKind? {
            regionNodeKinds[regionID]?[leg]
        }

        /// The gather table id at one leg of one region, or nil for a
        /// region, leg, or non-gather leg this mirror does not carry.
        public func gatherTableID(regionID: String, leg: Int) -> String? {
            regionGatherTables[regionID]?[leg]
        }

        /// The leg a former self stands on for a traveller setting off from
        /// `leg` in one region. It can stand on any whose road ends at neither
        /// a den nor a boss and that everybody comes to, and waits on the
        /// last of them, so that it is the last thing met before the region's
        /// own boss. One that has been
        /// walked past, or that won, stands on the very next instead
        /// (`isOwed`). Nil when there is none ahead.
        public func formerSelfLeg(for regionID: String, after leg: Int = Journey.entranceLeg, isOwed: Bool = false) -> Int? {
            let goneRound = regionLegsGoneRound[regionID] ?? []
            let kinds = regionNodeKinds[regionID] ?? [:]
            let legs = kinds.filter { $0.key > Journey.entranceLeg && $0.value != .den && $0.value != .boss }
                .keys.filter { !goneRound.contains($0) }
            return isOwed ? legs.filter { $0 > leg }.min() : legs.max().flatMap { $0 > leg ? $0 : nil }
        }

        /// The boss at the end of one region's road, or nil for a region this
        /// mirror does not carry.
        public func regionBoss(for regionID: String) -> SpeciesID? {
            regionBosses[regionID]
        }

        /// How many times over what is beaten on one leg of one region pays.
        public func spoils(regionID: String, leg: Int) -> Int {
            regionSpoils[regionID]?[leg] ?? 1
        }

        /// What waits at the end of one leg's road: a den's creature or the
        /// region's boss, beaten or not.
        public func resident(regionID: String, leg: Int) -> SpeciesID? {
            switch nodeKind(regionID: regionID, leg: leg) {
            case .den: regionDens[regionID]?[leg]
            case .boss: regionBoss(for: regionID)
            default: nil
            }
        }

        public enum ValidationError: Error, Sendable, Equatable {
            /// `regionLegCounts` and `regionNodeKinds` do not name the same
            /// set of regions — a region with a leg count but no node-kind
            /// mirror (or the reverse) rather than the two drifting apart
            /// silently.
            case mismatchedRegions
            /// A region names a leg count but is missing a node kind for one
            /// of its legs — every leg `0..<legCount` must resolve to a kind
            /// or a spend that walks through it has nothing to run.
            case missingNodeKind(regionID: String, leg: Int)
            /// A `.gather` leg names no entry in `regionGatherTables` — a
            /// gather node with nothing to roll.
            case missingGatherTable(regionID: String, leg: Int)
            /// A `.gather` leg's table id does not resolve in
            /// `GatherTables.all` — a gather node whose roll can never
            /// succeed.
            case unknownGatherTable(regionID: String, leg: Int, tableID: String)
            /// A `.den` leg names no creature, or one the registry does not know.
            case missingDen(regionID: String, leg: Int)
            /// A region with a `.boss` leg names no entry in `regionBosses` —
            /// a boss whose defeat could never be told.
            case missingBoss(regionID: String)
            /// A region's boss is not one of `SpeciesRegistry.bosses`.
            case unknownBoss(regionID: String, speciesID: SpeciesID)
            /// A region's `Wilds` leaves a leg unnamed or names one twice, or
            /// holds a rate no roll can have or country that does not exist.
            case invalidWilds(regionID: String)
        }

        /// Every region `regionLegCounts` names must have a
        /// `regionNodeKinds` entry naming a kind for each of its
        /// `0..<legCount` legs, and vice versa — L7 of the node-behaviours
        /// fixer pass: the two mirrors of `WorldMapRegion` must never be
        /// allowed to name different regions or leave a leg unmirrored,
        /// which `WorldMapRegionTests.journeyMirrorsTheNodeKinds` pins for
        /// the shipped `.default` but this is the general shape check any
        /// future constants value must also satisfy.
        public func validate() throws(ValidationError) {
            guard Set(regionLegCounts.keys) == Set(regionNodeKinds.keys) else {
                throw .mismatchedRegions
            }
            for (regionID, legCount) in regionLegCounts {
                for leg in 0..<legCount {
                    guard let kind = nodeKind(regionID: regionID, leg: leg) else {
                        throw .missingNodeKind(regionID: regionID, leg: leg)
                    }
                    if kind == .den {
                        guard let creature = resident(regionID: regionID, leg: leg),
                              SpeciesRegistry.species(creature) != nil
                        else { throw .missingDen(regionID: regionID, leg: leg) }
                    }
                    guard kind == .gather else { continue }
                    guard let tableID = gatherTableID(regionID: regionID, leg: leg) else {
                        throw .missingGatherTable(regionID: regionID, leg: leg)
                    }
                    guard GatherTables.table(tableID) != nil else {
                        throw .unknownGatherTable(regionID: regionID, leg: leg, tableID: tableID)
                    }
                }
                if let wilds = regionWilds[regionID] {
                    guard Set(wilds.legIDs.keys) == Set(1..<max(1, legCount)),
                          Set(wilds.legIDs.values).count == wilds.legIDs.count,
                          (1..<max(1, legCount)).map(wilds.country(onLeg:)).allSatisfy({ country in
                              (0...SeededStream.perMilleDenominator).contains(country.encounterPerMille)
                                  && WorldRegistry.biomes.contains { $0.id == country.biome }
                          })
                    else { throw .invalidWilds(regionID: regionID) }
                }
                guard regionNodeKinds[regionID]?.values.contains(.boss) == true else { continue }
                guard let boss = regionBoss(for: regionID) else {
                    throw .missingBoss(regionID: regionID)
                }
                guard SpeciesRegistry.species(boss)?.isBoss == true else {
                    throw .unknownBoss(regionID: regionID, speciesID: boss)
                }
            }
        }
    }

    /// What one region's road is made of, as far as a wild encounter goes.
    ///
    /// An encounter is never stored: it is worked out again from this and the
    /// spend log whenever it is asked for. So for a region somebody has walked
    /// in, changing any of these changes what they are said to have met.
    public struct Wilds: Sendable, Equatable {
        /// The region's seed: the generator's for a generated region, and one
        /// of its own for a hand-made one (`docs/world/world-contract.md`, 3).
        /// It is the region's and not the player's, so two players on the same
        /// walk meet the same thing.
        public var seed: UInt64
        public var biome: String
        public var tier: Int
        /// The chance, in a thousand, that a leg's roll lands. Kept here and
        /// not read from `WorldRegistry.biomeRates`, so that a region keeps the
        /// rate it was made with when the registry's moves (the contract, 4.10).
        public var encounterPerMille: Int
        /// The id of the leg that ends at each stop, `<from>_<to>` in the
        /// contract's form (9.2).
        public var legIDs: [Int: String]
        /// Legs through other country than `biome`. A generated region has two
        /// to four bands of it (the contract, 4.3).
        public var legCountry: [Int: Country]

        /// Some country has nothing in it at tier 1, and its legs are quiet.
        public struct Country: Sendable, Equatable {
            public var biome: String
            public var encounterPerMille: Int

            public init(biome: String, encounterPerMille: Int) {
                self.biome = biome
                self.encounterPerMille = encounterPerMille
            }
        }

        public init(
            seed: UInt64, biome: String, tier: Int, encounterPerMille: Int, legIDs: [Int: String],
            legCountry: [Int: Country] = [:]
        ) {
            self.seed = seed
            self.biome = biome
            self.tier = tier
            self.encounterPerMille = encounterPerMille
            self.legIDs = legIDs
            self.legCountry = legCountry
        }

        public func country(onLeg leg: Int) -> Country {
            legCountry[leg] ?? Country(biome: biome, encounterPerMille: encounterPerMille)
        }

        /// The country between a stop and the one walked to next. A road leg
        /// crosses the band of the stop it leaves, and so does a short cut: what
        /// it goes round is not walked through.
        public func country(from stop: Int) -> Country { country(onLeg: stop + 1) }

        /// Lowland moor at tier 1 (D13). The seed is the FNV-1a 64 of
        /// "lowlands", written out because nothing may ever recompute it.
        public static let lowlands = Wilds(
            seed: 0x9E2C_4A99_C3E0_BA09, biome: "lowland_moor", tier: 1, encounterPerMille: 100,
            legIDs: [
                1: "gate_banner", 2: "banner_hearth", 3: "hearth_pedlar", 4: "pedlar_crossing",
                5: "crossing_cache", 6: "cache_cairn", 7: "cairn_scarp", 8: "scarp_moor",
                9: "moor_shallows", 10: "shallows_causeway", 11: "causeway_anvil"
            ]
        )
    }

    /// One workout's contribution to the Move Point balance.
    ///
    /// Never persisted as its own row: the store recomputes this live from
    /// the immutable set trace and the workout's current Energy outcome, so
    /// a late-finalised or reprocessed workout replays into the correct
    /// figure without a second finalisation protocol, and a workout whose
    /// outcome is still pending simply never produces one of these — that
    /// omission is how "a pending outcome contributes nothing" is enforced.
    public struct Award: Sendable, Equatable {
        public let workoutID: String
        public let movePoints: Int

        public init(workoutID: String, movePoints: Int) {
            self.workoutID = workoutID
            self.movePoints = movePoints
        }
    }

    /// One row of the append-only spend log, in the folds' terms: a walk that
    /// ended on `toLeg` of `regionID`.
    ///
    /// `toLeg` is where the walk put the traveller, not how many legs it
    /// crossed, so it means the same whatever happened before it. The ordinals
    /// and the balance `cost` came out of are the account's, not the region's.
    public struct Spend: Sendable, Equatable {
        public let ordinal: Int64
        public let regionID: String
        public let toLeg: Int
        public let cost: Int
        public let spentAt: Date

        public init(ordinal: Int64, regionID: String, toLeg: Int, cost: Int, spentAt: Date) {
            self.ordinal = ordinal
            self.regionID = regionID
            self.toLeg = toLeg
            self.cost = cost
            self.spentAt = spentAt
        }
    }

    /// One rest at a campfire, on the walk `spendOrdinal` names.
    public struct Rest: Sendable, Equatable {
        public let spendOrdinal: Int64
        public let regionID: String
        public let leg: Int

        public init(spendOrdinal: Int64, regionID: String, leg: Int) {
            self.spendOrdinal = spendOrdinal
            self.regionID = regionID
            self.leg = leg
        }
    }

    /// One fight lost in `regionID`.
    public struct KnockOut: Sendable, Equatable {
        public let regionID: String
        public let occurredAt: Date

        public init(regionID: String, occurredAt: Date) {
            self.regionID = regionID
            self.occurredAt = occurredAt
        }
    }

    /// Where the traveller stands in one region, and the campfire a knock-out
    /// there would wake them at: nil, before any rest, for the entrance.
    public struct Standing: Sendable, Equatable {
        public let position: Int
        public let respawnLeg: Int?

        public init(position: Int, respawnLeg: Int?) {
            self.position = position
            self.respawnLeg = respawnLeg
        }
    }

    /// `round(baseSessionXP × multiplier / xpPerMovePoint)`.
    ///
    /// `baseSessionXP` is a session's XP **before** the level multiplier `P`
    /// — read from the explicit pre-P base award, including recorded gear
    /// and the versioned strength term. Set XP is progression and can
    /// already include P. `multiplier` is the workout's *terminal*
    /// Energy multiplier: a workout whose outcome is still pending must
    /// never reach this function in the first place, because there is no
    /// terminal multiplier yet to pass it.
    ///
    /// Never negative or non-finite, regardless of its inputs.
    public static func movePoints(
        baseSessionXP: Double,
        multiplier: Double,
        constants: Constants = .default
    ) -> Int {
        guard baseSessionXP.isFinite, baseSessionXP >= 0,
              multiplier.isFinite, multiplier >= 0,
              constants.xpPerMovePoint.isFinite, constants.xpPerMovePoint > 0
        else { return 0 }
        let raw = (baseSessionXP * multiplier / constants.xpPerMovePoint).rounded()
        guard raw.isFinite, raw >= 0 else { return 0 }
        return raw >= Double(Int.max) ? Int.max : Int(raw)
    }

    /// The current Move Point balance: every award, minus every spend's
    /// cost. A plain sum, so replaying the same awards and spends in any
    /// order produces the same total — which is what lets a late or
    /// corrected workout reconcile without a second pass, and what lets a
    /// reprocessed workout leave the balance unchanged rather than double it.
    public static func balance(awards: [Award], spends: [Spend]) -> Int {
        let earned = awards.reduce(0) { $0 + $1.movePoints }
        let spent = spends.reduce(0) { $0 + $1.cost }
        return earned - spent
    }

    /// Where the traveller stands in `regionID`: the world contract's left
    /// fold over walks and knock-outs (`docs/world/world-contract.md`, 8.3),
    /// with every other region's rows left out.
    ///
    /// A walk puts the traveller on its `toLeg`; a knock-out puts them back at
    /// the last campfire rested at, or at the entrance before any. Each sets
    /// the position outright, so only the last walk and whether a knock-out
    /// followed it can still matter, and the fold is written as just that.
    ///
    /// A campfire passed on the last walk counts even if the lost fight was at
    /// a den short of it: the player paid for the whole walk, and 8.3 goes by
    /// time (decided 22 December 2026 by Claude, Ollie may overrule).
    ///
    /// Walks and rests are ordered by their ledger, the spend ordinal (a walk
    /// rests in leg order), never by the clock. Time alone orders a knock-out
    /// against a walk, and at the same instant the knock-out comes second: a
    /// fight is met where a walk ends. The order the rows arrive in never
    /// matters.
    public static func standing(
        in regionID: String, spends: [Spend], rests: [Rest], knockOuts: [KnockOut]
    ) -> Standing {
        let lastWalk = spends.filter { $0.regionID == regionID }.max { $0.ordinal < $1.ordinal }
        let respawnLeg = rests.filter { $0.regionID == regionID }
            .max { ($0.spendOrdinal, $0.leg) < ($1.spendOrdinal, $1.leg) }?.leg
        let knockedOutSince = knockOuts.contains {
            $0.regionID == regionID && $0.occurredAt >= (lastWalk?.spentAt ?? .distantPast)
        }
        return Standing(
            position: (knockedOutSince ? respawnLeg : lastWalk?.toLeg) ?? entranceLeg,
            respawnLeg: respawnLeg
        )
    }

    /// The furthest stop ever reached in `regionID`. A knock-out takes the
    /// traveller back, and never what they have seen.
    public static func furthestLeg(in regionID: String, spends: [Spend]) -> Int {
        spends.filter { $0.regionID == regionID }.map(\.toLeg).max() ?? entranceLeg
    }

    /// Every leg a spend from `position` to `toLeg` walks through, in order:
    /// `position+1 … toLeg` (Decision 2 of
    /// `docs/superpowers/plans/2026-09-06-node-behaviours.md` — arrival is
    /// every node walked through, not only the one landed on, because the
    /// avatar walks the road rather than tunnelling past what is between).
    /// Empty when `toLeg` is not strictly ahead of `position`. Pure: which
    /// legs are walked never depends on what is at them.
    public static func arrivals(from position: Int, to toLeg: Int) -> [Int] {
        guard toLeg > position else { return [] }
        return Array((position + 1)...toLeg)
    }

    /// What steps onto the road on one leg of the walk `ordinal` names, or nil
    /// (`docs/product/2026-09-03-fights-monsters-and-loot.md`, *Wild
    /// encounters*): one roll for each leg walked, on the region's own stream.
    ///
    /// The road to a den or a boss never rolls: something already waits at the
    /// end of it. Every other leg does, the one to a campfire too, because the
    /// roll is the road's and not the stop's. A leg walked again after a
    /// knock-out is walked under a new ordinal, so it rolls afresh.
    ///
    /// `stop` is where the leg was walked from, when that was by a short cut: it
    /// rolls once, for what lives in the country it crosses.
    public static func wildEncounter(
        regionID: String, leg: Int, from stop: Int? = nil, ordinal: Int64, constants: Constants = .default
    ) -> SpeciesID? {
        guard let wilds = constants.regionWilds[regionID], let legID = wilds.legIDs[leg],
              let kind = constants.nodeKind(regionID: regionID, leg: leg), kind != .den, kind != .boss
        else { return nil }
        let country = wilds.country(from: stop ?? leg - 1)
        return WildEncounter.roll(
            regionSeed: wilds.seed, legID: legID, spendOrdinal: ordinal,
            biome: country.biome, regionTier: wilds.tier, ratePerMille: country.encounterPerMille
        )
    }
}
