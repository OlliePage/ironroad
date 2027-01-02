import Foundation
import IronroadCore
import Observation

/// The workouts of one kind on a gym machine whose heart can be raced, and the one that is chosen: those this iPhone kept, and
/// for a gym bike older ones from Apple Health.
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

    /// What they all are. A run and a walk each race their own.
    let activity: ActivityType
    /// The newest first.
    private(set) var items: [Item] = []
    private(set) var chosen: Row = .lastTime
    private(set) var picked: Item?
    @ObservationIgnored private let services: Services
    /// When the ride to be raced again began. It may only be in Apple Health, which answers later.
    @ObservationIgnored private var wanted: Date?

    init(_ services: Services, activity: ActivityType = .cycling) {
        self.services = services
        self.activity = activity
        items = services.kept()
    }

    /// RACE IT AGAIN: the same ride, whatever it is called by now.
    func raceAgain(_ rider: HeartRider) {
        wanted = rider.startedAt
        findWanted()
    }

    private func findWanted() {
        guard let wanted, let item = items.first(where: { Self.isOne($0.startedAt, wanted) }) else { return }
        self.wanted = nil
        if item == items.first { chosen = .lastTime } else if item == hardest { chosen = .hardest } else { (picked, chosen) = (item, .picked) }
    }

    /// One ride is often both here and in Apple Health.
    private static func isOne(_ date: Date, _ other: Date) -> Bool { abs(date.timeIntervalSince(other)) < 120 }

    func refresh() async {
        items = services.kept()
        let older = await services.older()
        // This iPhone's has every reading.
        items = (items + older.filter { old in !items.contains { Self.isOne($0.startedAt, old.startedAt) } })
            .sorted { $0.startedAt > $1.startedAt }
        findWanted()
        // The hardest can prove to be the last, and then has no row of its own.
        if !offers.isEmpty, !offers.contains(where: { $0.row == chosen }) { chosen = .lastTime }
    }

    private var hardest: Item? { items.max { $0.beats < $1.beats } }

    var offers: [Offer] {
        guard let last = items.first, let hardest else { return [] }
        var offers = [Offer(row: .lastTime, name: RaceWords.lastTime, item: last)]
        if hardest != last { offers.append(.init(row: .hardest, name: HeartWords.hardest, item: hardest)) }
        if items.count > 2 || picked != nil { offers.append(.init(row: .picked, name: RaceWords.history, item: picked)) }
        return offers + [.init(row: .nobody, name: RaceWords.nobody, item: nil)]
    }

    func choose(_ row: Row) { (chosen, wanted) = (row, nil) }
    func pick(_ item: Item) { (picked, chosen, wanted) = (item, .picked, nil) }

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

extension HeartsToRace {
    /// Those of whoever is signed in. Nil where this device keeps no heart rate, and until the player's highest is known.
    convenience init?(_ run: LiveRun, _ kind: WorkoutRecordingKind) {
        guard kind.racesHeart, run.movesByHeart, let files = run.heartRides else { return nil }
        self.init(.init(kept: {
            files.rides(scope: run.player).filter { $0.kind == kind && $0.canBeRaced }
                .map { .init(place: .kept($0.runID), startedAt: $0.startedAt, seconds: $0.raceSeconds, beats: $0.averageBeats) }
        }, trace: { files.trace(ofRun: $0, scope: run.player) }, older: {
            // Health is read for gym bikes alone, as the privacy policy says.
            guard kind.activity == .cycling else { return [] }
            return await run.olderRides().compactMap { ride in
                ride.trace.averageBeats.map {
                    .init(place: .health(ride.id), startedAt: ride.startedAt, seconds: ride.trace.raceSeconds, beats: $0, trace: ride.trace)
                }
            }
        }), activity: kind.activity)
    }
}
