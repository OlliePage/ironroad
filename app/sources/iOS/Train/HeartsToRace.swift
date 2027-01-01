import Foundation
import IronroadCore
import Observation

/// The rides on a gym bike whose heart can be raced, and the one that is chosen: those this iPhone kept, and older ones from Apple Health.
@MainActor @Observable
final class HeartsToRace {
    enum Row: Hashable { case lastTime, hardest, picked, nobody }

    struct Item: Equatable, Identifiable {
        let place: HeartRider.Place
        let startedAt: Date
        let seconds: Double
        /// A minute, over the whole of it.
        let beats: Double
        /// Of one from Apple Health, for as long as the page is open.
        var trace: HeartTrace?

        var id: Date { startedAt }
    }

    struct Offer: Identifiable {
        let row: Row
        let name: String
        let item: Item?
        var id: Row { row }
    }

    struct Services {
        var kept: () -> [Item] = { [] }
        var trace: (UUID) -> HeartTrace? = { _ in nil }
        var older: () async -> [Item] = { [] }
    }

    /// The newest first.
    private(set) var items: [Item] = []
    private(set) var chosen: Row = .lastTime
    private(set) var picked: Item?
    @ObservationIgnored private let services: Services

    init(_ services: Services) {
        self.services = services
        items = services.kept()
    }

    func refresh() async {
        items = services.kept()
        let older = await services.older()
        // One ride is often in both: this iPhone's has every reading.
        items = (items + older.filter { old in !items.contains { abs($0.startedAt.timeIntervalSince(old.startedAt)) < 120 } })
            .sorted { $0.startedAt > $1.startedAt }
    }

    private var hardest: Item? { items.max { $0.beats < $1.beats } }

    var offers: [Offer] {
        guard let last = items.first, let hardest else { return [] }
        var offers = [Offer(row: .lastTime, name: RaceWords.lastTime, item: last)]
        if hardest != last { offers.append(.init(row: .hardest, name: HeartWords.hardest, item: hardest)) }
        if items.count > 2 { offers.append(.init(row: .picked, name: RaceWords.history, item: picked)) }
        return offers + [.init(row: .nobody, name: RaceWords.nobody, item: nil)]
    }

    func choose(_ row: Row) { chosen = row }
    func pick(_ item: Item) { (picked, chosen) = (item, .picked) }

    /// Whoever is chosen, with their heart. Nil for nobody.
    var rival: HeartRival? {
        guard let offer = offers.first(where: { $0.row == chosen }), let item = offer.item else { return nil }
        let kind: GhostKind = switch offer.row {
        case .hardest: .best
        default: .lastTime
        }
        let trace: HeartTrace? = if case .kept(let id) = item.place { services.trace(id) } else { item.trace }
        let name = offer.row == .picked ? RaceWords.shortDay(item.startedAt, calendar: .current) : offer.name
        return trace.map { HeartRival(rider: .init(place: item.place, kind: kind, name: name, startedAt: item.startedAt), trace: $0) }
    }
}
