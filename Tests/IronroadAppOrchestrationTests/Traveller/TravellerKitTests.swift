import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What the traveller is drawn in")
struct TravellerKitTests {
    private let channels = AvatarChannels(massUpper: 400, massLower: 300, lean: 300, bearing: 500, weathering: 300, prayer: 0)

    private func item(_ id: ItemID) throws -> ItemDefinition { try #require(ItemCatalog.item(id)) }

    @Test("They wear what is equipped and nothing else, over a loincloth")
    func bare() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let dress = wardrobe.dress(channels: channels, equipped: [])
        #expect(dress.worn.isEmpty)
        #expect(dress.painted == [.loins: .linen])
        let parts = try wardrobe.figure(dress).soft
        #expect(Set(parts.map(\.material.name)) == ["skin", "skin_marked", "linen"])
        // The cloth goes round the hips and no further.
        let cloth = parts.filter { $0.material.name == "linen" }.flatMap(\.positions)
        #expect(cloth.allSatisfy { $0.y > 0.75 && $0.y < 1.1 && abs($0.x) < 0.3 })
        #expect(cloth.count > 100)
    }

    @Test("An item with no model of its own takes the nearest look of its own kind")
    func standIns() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        #expect(try wardrobe.standIn(for: item("leather_jerkin")) == .model("brigandine_leather"))
        #expect(try wardrobe.standIn(for: item("plate_cuirass")) == .model("cuirass_iron"))
        #expect(try wardrobe.standIn(for: item("chain_hauberk")) == .model("cuirass_iron"))
        #expect(try wardrobe.standIn(for: item("knurled_tabard")) == .model("tunic_linen"))
        #expect(try wardrobe.standIn(for: item("plate_greaves")) == .painted(.legs, .iron))
        #expect(try wardrobe.standIn(for: item("wayfarer_boots")) == .painted(.feet, .leather))
        #expect(try wardrobe.standIn(for: item("ash_spear")) == .model("spear_ash"))
        #expect(try wardrobe.standIn(for: item("ironbound_barbell")) == .missing)

        let dress = try wardrobe.dress(
            channels: channels, equipped: [item("plate_cuirass"), item("leather_leggings"), item("plate_sabatons"), item("chain_coif")])
        let parts = try wardrobe.figure(dress).soft
        let body = parts.filter { $0.name == "body" }
        #expect(Set(body.map(\.material.name)) == ["skin", "skin_marked", "leather", "iron"])
        // Boots over leggings: iron at the ground, leather at the knee.
        let boots = body.filter { $0.material.name == "iron" }.flatMap(\.positions)
        #expect(boots.allSatisfy { $0.y < 0.33 } && !boots.isEmpty)
        #expect(!(try wardrobe.figure(dress).showsHalo))
    }

    @Test("Every painted patch is one piece of the body: together they are all of it")
    func whole() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let zones = Dictionary(uniqueKeysWithValues: TravellerZone.allCases.map { ($0, TravellerStuff.leather) })
        let painted = try wardrobe.figure(TravellerDress(channels: channels, painted: zones)).soft
        let plain = try wardrobe.figure(TravellerDress(channels: channels)).soft
        func corners(_ parts: [TravellerFigureMesh.Part]) -> Int { parts.map(\.triangles.count).reduce(0, +) }
        #expect(corners(painted) == corners(plain))
        #expect(painted.flatMap(\.grain).allSatisfy { (0...1).contains($0) })
        // Grain enough to see.
        let grain = plain.flatMap(\.grain).sorted()
        #expect(grain[grain.count * 9 / 10] - grain[grain.count / 10] > 0.2)
    }

    /// `ch-garments` works down this list. It is the whole truth about what the
    /// 3D traveller cannot yet wear: a model that arrives takes its line away.
    @Test("The list of models still to be made is up to date")
    func gaps() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let expected = ItemCatalog.all.filter { $0.slot != nil }.compactMap { item -> String? in
            let look: String
            switch wardrobe.standIn(for: item) {
            case .itself: return nil
            case .model(let model): look = "drawn as \(model)"
            case .painted(let zone, let stuff): look = "\(stuff) painted on the \(zone)"
            case .missing: look = "not drawn"
            }
            return "\(item.slot?.rawValue ?? "")\t\(item.id.rawValue)\t\(look)"
        }
        let path = "Tests/Allowlists/traveller-model-gaps.txt"
        let listed = try String(contentsOf: TravellerModels.root.appendingPathComponent(path), encoding: .utf8)
            .split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") }
        #expect(listed == expected.sorted(), "\(path) should hold:\n\(expected.sorted().joined(separator: "\n"))")
    }
}
