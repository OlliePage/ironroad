import Foundation
import IronroadCore

/// The day and hour a scene is lit for, by the player's own calendar.
struct VistaHour: Sendable, Equatable {
    /// Civil days since 1 January 1970, as the world counts them (§4.6).
    let day: Int
    let hour: Int

    init(day: Int, hour: Int) {
        self.day = day
        self.hour = hour
    }

    init(_ date: Date, in calendar: Calendar = .current) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let midnight = utc.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) ?? date
        day = Int((midnight.timeIntervalSince1970 / 86_400).rounded(.down))
        hour = parts.hour ?? 12
    }
}

/// A region being described, away from the screen: laying it out and working
/// out its ground take longer than a frame.
actor VistaWorld {
    /// For the view's own use between two pictures: the traveller and the
    /// camera are quick enough to ask for every frame.
    nonisolated let composer: WorldSceneComposer
    /// By the main road: whoever has taken another way has a route of their own
    /// (`route(by:)`), which everything here can be asked for along.
    nonisolated let route: VistaRoute

    enum Fault: Error { case noRoad }

    init(region: WorldRegion) throws {
        guard let route = VistaRoute(region: region) else { throw Fault.noRoad }
        self.route = route
        composer = try WorldSceneComposer(region: region)
    }

    nonisolated func route(by ways: Set<String>) -> VistaRoute {
        VistaRoute(region: composer.region, by: ways) ?? route
    }

    struct Ground: Sendable {
        let tile: WorldGroundTile
        let land: VistaMeshData
        let water: VistaMeshData?
    }

    /// One scene, and the ground it needs that was not already drawn.
    struct Picture: Sendable {
        let alongMM: Int
        let route: VistaRoute
        let time: VistaHour
        let stops: VistaStops
        let scene: WorldScene
        let look: VistaLook
        let ground: [Ground]
    }

    func picture(
        alongMM: Int, on route: VistaRoute? = nil, time: VistaHour, viewport: WorldViewport, stops: VistaStops,
        without drawn: Set<WorldGroundTile.ID>
    ) throws -> Picture {
        let route = route ?? self.route
        let place = route.place(alongMM: alongMM)
        let scene = try composer.scene(
            leg: place.leg, sMM: place.sMM, day: time.day, hour: time.hour, stops: route.states(stops),
            gates: stops.gates, onward: place.onward, viewport: viewport)
        let ground = scene.tiles.filter { !drawn.contains($0) }.map { id -> Ground in
            let tile = composer.tile(id)
            return Ground(tile: tile, land: .ground(tile), water: .water(tile))
        }
        return Picture(
            alongMM: alongMM, route: route, time: time, stops: stops, scene: scene,
            look: VistaLook(light: scene.light, air: scene.air), ground: ground)
    }
}
