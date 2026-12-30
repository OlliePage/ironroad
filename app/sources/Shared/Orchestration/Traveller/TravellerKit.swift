import IronroadCore

/// What a surface is, by how it answers the light.
enum TravellerStuff: String, Sendable, CaseIterable {
    case flesh, linen, leather, iron, wood

    /// By the names the models give their materials.
    init(material name: String) {
        self = switch name {
        case "skin", "skin_marked": .flesh
        case "leather", "leather_strap": .leather
        case "iron", "iron_head": .iron
        case "ash_wood": .wood
        default: .linen
        }
    }

    /// What an item is made of: by its set, which is its own kind, or by what
    /// is usual where it is worn.
    init(_ item: ItemDefinition) {
        self = switch (item.setID, item.slot) {
        case (_, .body?) where SmithArmour.piece(item.id) != nil: .iron
        case ("chain"?, _), ("plate"?, _), ("blackiron"?, _): .iron
        case ("leather"?, _), ("ironbound"?, _), (_, .hands?), (_, .feet?): .leather
        default: .linen
        }
    }

    /// The finished garments' own colours, for skin that stands in for one.
    var paint: TravellerModel.Material {
        switch self {
        case .iron: .init(name: rawValue, colour: SIMD3(0.55, 0.56, 0.58), metallic: 1, roughness: 0.35, picture: nil)
        case .leather: .init(name: rawValue, colour: SIMD3(0.40, 0.26, 0.16), metallic: 0, roughness: 0.85, picture: nil)
        default: .init(name: rawValue, colour: SIMD3(0.62, 0.58, 0.46), metallic: 0, roughness: 0.95, picture: nil)
        }
    }
}

/// A part of the body that can be drawn in something other than skin.
enum TravellerZone: String, Sendable, CaseIterable {
    case loins, legs, feet, hands

    /// The one a point of the resting body is in. The arms rest held out to the
    /// sides, so where a point rests is enough to say (§2.5).
    /// - Parameter hem: How low what is worn on the body comes. What is worn
    ///   about the hips reaches up beneath it, so that no skin shows between.
    static func at(
        _ point: SIMD3<Double>, among zones: some Collection<TravellerZone>, beneath hem: Double? = nil
    ) -> TravellerZone? {
        let aside = abs(point.x)
        let isLeg = aside < 0.25
        let waist = (hem ?? 0) + 0.02
        let found: [(TravellerZone, Bool)] = [
            (.hands, aside > 0.5), (.feet, isLeg && point.y < 0.27), (.legs, isLeg && point.y < max(1.08, waist)),
            (.loins, isLeg && point.y < max(1.03, waist) && point.y > 0.8 + 0.6 * aside),
        ]
        return found.first { $0.1 && zones.contains($0.0) }?.0
    }
}

/// How an item is drawn, until every one has a model of its own.
enum TravellerStandIn: Sendable, Equatable {
    case itself
    /// The nearest finished model of its own kind.
    case model(String)
    /// Nothing is finished for this part of the body yet, so the skin there
    /// takes the look of what the item is made of.
    case painted(TravellerZone, TravellerStuff)
    /// Nothing finished is anything like it. It is left out.
    case missing
}

extension TravellerWardrobe {
    /// The models that stand in for what has none, and every item there is. One
    /// of these with a file of its own is worn as itself, with no change here.
    static let names = Set(["tunic_linen", "brigandine_leather", "cuirass_iron", "spear_ash"])
        .union(ItemCatalog.all.filter { $0.slot != nil }.map(\.id.rawValue))

    func standIn(for item: ItemDefinition) -> TravellerStandIn {
        if has(item.id.rawValue) { return .itself }
        let stuff = TravellerStuff(item)
        return switch item.slot {
        case .body: .model(stuff == .iron ? "cuirass_iron" : stuff == .leather ? "brigandine_leather" : "tunic_linen")
        case .legs: .painted(.legs, stuff)
        case .feet: .painted(.feet, stuff)
        case .hands: .painted(.hands, stuff)
        case .weapon where item.id.rawValue.hasSuffix("spear"): .model("spear_ash")
        default: .missing
        }
    }

    /// The traveller in what a player has equipped, and nothing else, over a
    /// plain loincloth (Ollie, 4 October 2026).
    func dress(channels: AvatarChannels, equipped items: [ItemDefinition]) -> TravellerDress {
        var worn: [String: String] = [:]
        var painted: [TravellerZone: TravellerStuff] = [.loins: .linen]
        for item in items {
            guard let slot = item.slot?.rawValue else { continue }
            // Even what cannot be drawn is worn: a hood still hides the halo.
            worn[slot] = item.id.rawValue
            switch standIn(for: item) {
            case .itself, .missing: break
            case .model(let model): worn[slot] = model
            case .painted(let zone, let stuff): painted[zone] = stuff
            }
        }
        return TravellerDress(channels: channels, worn: worn, painted: painted)
    }
}
