import Foundation
import IronroadCore

/// The regions a player has finished, as the page behind the chart lists them:
/// up the road, so the last one beaten is at the top.
public struct FinishedRegionsPresentation: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// "The Anvil was beaten on 29 December 2026."
        public let ended: String
        /// "11 legs"
        public let legs: String
        public let lossTitle: String
        public let lost: [ItemStack]
    }

    public static let title = "Finished regions"
    public static let open = "Finished"
    public static let close = "Chart"
    static let nothingLost = "Nothing was lost there."
    static let lostForGood = "Lost there for good:"

    public let rows: [Row]

    public init(archive: [JourneyArchivedRegionPayload], timeZone: TimeZone = .current) {
        var day = Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: timeZone)
        day = day.day().month(.wide).year()
        rows = archive.sorted { $0.index > $1.index }.map { region in
            let boss = SpeciesRegistry.species(SpeciesID(rawValue: region.bossSpeciesID))?.name ?? "Its boss"
            return Row(
                id: region.regionID, name: region.name ?? WorldMapRegion.lowlands.name,
                ended: "\(boss) was beaten on \(region.endedAt.formatted(day)).",
                legs: "\(region.legs) \(region.legs == 1 ? "leg" : "legs")",
                lossTitle: region.lost.isEmpty ? Self.nothingLost : Self.lostForGood,
                lost: region.lost
            )
        }
    }
}
