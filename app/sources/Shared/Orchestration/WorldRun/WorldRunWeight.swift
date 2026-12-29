import IronroadCore

/// The fullest scene of a road, and what fills it up to what a phone is asked for.
struct WorldRunWeight: Sendable, Equatable {
    let load: VistaLoad
    /// With everything it asks for in view at once.
    let cost: VistaCost
    let modelsAsked: Int
    let modelsReady: Int
    let lastStop: Int
}

extension VistaWorld {
    /// Weighs the scene at every stop. It takes a few seconds, so it is done before anything is timed.
    func weighed(_ register: VistaMeshRegister) throws -> WorldRunWeight {
        var asked: Set<String> = []
        var fullest: (plain: VistaCost, full: VistaCost, picture: Picture)?
        for stop in 0...route.lastStop {
            let picture = try self.picture(
                alongMM: route.alongMM(stop: stop), time: WorldRunPlan.Light.noon.hour(in: composer.region), viewport: .approved,
                stops: VistaStops(reached: stop), without: [])
            let (things, tiles) = (picture.scene.things, picture.ground.map(\.tile))
            asked.formUnion(things.map { register.asset(for: $0) })
            asked.formUnion(tiles.flatMap(\.scatter).map(\.asset))
            let full = VistaCost.of(things: things, tiles: tiles, register: register, load: VistaLoad(share: 1))
            guard full.triangles > fullest?.full.triangles ?? 0 else { continue }
            fullest = (VistaCost.of(things: things, tiles: tiles, register: register), full, picture)
        }
        guard let fullest else { throw Fault.noRoad }
        let load = VistaLoad.filling(plain: fullest.plain, full: fullest.full)
        return WorldRunWeight(
            load: load,
            cost: VistaCost.of(
                things: fullest.picture.scene.things, tiles: fullest.picture.ground.map(\.tile), register: register, load: load),
            modelsAsked: asked.count, modelsReady: asked.count(where: { register.entry(for: $0) != nil }), lastStop: route.lastStop)
    }
}

extension WorldRunPlan.Light {
    /// A clear day, or a night of rain, by the region's own weather.
    func hour(in region: WorldRegion) -> VistaHour {
        let (weather, hour) = self == .noon ? ("clear", 12) : ("rain", 22)
        return VistaHour(day: (20_800..<21_800).first { region.weather(onDay: $0) == weather } ?? 20_800, hour: hour)
    }
}

extension TravellerWardrobe {
    /// Something in every slot: of the set where there is one, and what can be
    /// drawn before what cannot.
    func fullKit(_ set: String) -> [ItemDefinition] {
        WornSlot.allCases.compactMap { slot in
            let items = ItemCatalog.all.filter { $0.slot == slot }
            let drawn = items.filter { standIn(for: $0) != .missing }
            return drawn.first { $0.setID == set } ?? drawn.first ?? items.first { $0.setID == set } ?? items.first
        }
    }

    /// The slots of a kit that nothing is drawn for yet.
    func notDrawn(_ kit: [ItemDefinition]) -> [String] {
        kit.filter { standIn(for: $0) == .missing }.compactMap { $0.slot?.rawValue }
    }
}
