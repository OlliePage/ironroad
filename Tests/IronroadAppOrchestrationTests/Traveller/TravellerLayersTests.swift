import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The lining of a cuirass came out through the iron of anybody who had
/// trained, and bare skin showed between a cuirass and trousers. These measure
/// both on every body there can be, whatever is worn on it.
@Suite("What is worn lies on what is beneath it")
struct TravellerLayersTests {
    private static let stages = [1, 20, 40, 60, 80, 99]
    private static let upper: Set<Skill> = [.chest, .back, .shoulders, .biceps, .triceps, .forearms, .core]
    private static let legs: Set<Skill> = [.quads, .hamstrings, .glutes, .calves]

    private static func channels(_ above: Int, _ below: Int) -> AvatarChannels {
        let levels = Skill.allCases.map { skill -> (Skill, Int) in
            (skill, upper.contains(skill) ? above : legs.contains(skill) ? below : 50)
        }
        return AvatarChannels(levels: Dictionary(uniqueKeysWithValues: levels))
    }

    /// A corner of something soft, and the corner that rests over it.
    private struct Pair {
        let under: Int
        let corner: Int
        let over: Int
        let above: Int
    }

    /// Found by asking every corner of the garment as it was made.
    private static func pairs(_ pieces: [TravellerModel.Piece]) -> [Pair] {
        var pairs: [Pair] = []
        for (under, piece) in pieces.enumerated() where !TravellerLayers.isHard(piece) {
            let normals = TravellerWardrobe.normals(piece.positions, piece.triangles)
            for (over, other) in pieces.enumerated() where over > under || TravellerLayers.isHard(other) {
                for (corner, place) in piece.positions.enumerated() {
                    var nearest = 0
                    var least = Float.infinity
                    for (above, there) in other.positions.enumerated() {
                        let gap: SIMD3<Float> = there - place
                        let far: Float = gap.x * gap.x + gap.y * gap.y + gap.z * gap.z
                        if far < least {
                            least = far
                            nearest = above
                        }
                    }
                    let gap: SIMD3<Float> = other.positions[nearest] - place
                    let out: Float = (gap * normals[corner]).sum()
                    let side: Float = (least - out * out).magnitude.squareRoot()
                    guard side < 0.010, out > -0.005, out < 0.040 else { continue }
                    pairs.append(Pair(under: under, corner: corner, over: over, above: nearest))
                }
            }
        }
        return pairs
    }

    /// How many soft corners stand outside what is over them, as somebody looking at it would see.
    private static func outside(_ pairs: [Pair], _ places: [[SIMD3<Float>]], _ pieces: [TravellerModel.Piece]) -> Int {
        let normals = zip(places, pieces).map { TravellerWardrobe.normals($0, $1.triangles) }
        return pairs.count(where: { pair in
            let gap: SIMD3<Float> = places[pair.over][pair.above] - places[pair.under][pair.corner]
            return (gap * normals[pair.over][pair.above]).sum() < 0
        })
    }

    @Test("No lining comes through iron or a strap, at any stage of the body or the legs, standing or fighting",
          arguments: TravellerModels.garments)
    func lining(_ garment: String) throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let pieces = try TravellerModel(TravellerModels.data(garment)).pieces
        let pairs = Self.pairs(pieces)
        // The rim along the top of the shoulders faces sideways and is not
        // told apart: one corner in forty at most. It was one in three.
        let most = pairs.count / 40
        for above in Self.stages {
            for below in Self.stages {
                let dress = TravellerDress(channels: Self.channels(above, below), worn: ["body": garment])
                let laid = try #require(wardrobe.laid(dress).worn["body"])
                let still = Self.outside(pairs, laid.map(\.positions), pieces)
                #expect(still <= most, "\(garment), upper body \(above), legs \(below): \(still) of \(pairs.count)")
                guard above != 20, above != 60, below == 60 else { continue }
                for posture in [FightPosture.guarding, .drawn, .struck, .kneeling] {
                    let bearing = FightMoment.Bearing(from: posture, to: posture, part: 1)
                    let stance = wardrobe.rig.stance(try wardrobe.rig.holding(bearing, at: 0, build: dress.build))
                    let posed = laid.map { layer -> [SIMD3<Float>] in
                        layer.positions.indices.map { corner in
                            SIMD3<Float>(stance.carry(
                                layer.positions[corner], joints: layer.joints[corner], weights: layer.weights[corner]))
                        }
                    }
                    let moving = Self.outside(pairs, posed, pieces)
                    #expect(moving <= most, "\(garment), upper body \(above), \(posture): \(moving) of \(pairs.count)")
                }
            }
        }
    }

    @Test("Training still shows through iron: the chest is broader at every stage, and never by a hand's breadth at once",
          arguments: ["cuirass_iron", "brigandine_leather"])
    func growth(_ garment: String) throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let widths = try Self.stages.map { stage -> Float in
            let dress = TravellerDress(channels: Self.channels(stage, stage), worn: ["body": garment])
            let laid = try #require(wardrobe.laid(dress).worn["body"])
            let across = laid.flatMap(\.positions).filter { $0.y > 1.2 && $0.y < 1.35 && abs($0.x) < 0.3 }.map(\.x)
            return (across.max() ?? 0) - (across.min() ?? 0)
        }
        for (before, after) in zip(widths, widths.dropFirst()) {
            #expect(after > before + 0.005 && after < before + 0.06, "\(garment): \(widths)")
        }
    }

    @Test("No bare skin between what is worn on the body and what is worn about the hips", arguments: TravellerModels.garments)
    func waist(_ garment: String) throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let hips: [[TravellerZone: TravellerStuff]] = [[.loins: .linen], [.loins: .linen, .legs: .leather]]
        for painted in hips {
            for stage in [1, 99] {
                let dress = TravellerDress(channels: Self.channels(stage, stage), worn: ["body": garment], painted: painted)
                let skin = try wardrobe.figure(dress).soft.filter { $0.material.name.hasPrefix("skin") }.flatMap(\.positions)
                let bare = skin.filter { $0.y > 1.0 && $0.y < 1.11 && abs($0.x) < 0.25 }
                #expect(bare.isEmpty, "\(garment), level \(stage), \(painted.count) worn below: \(bare.count) corners")
            }
        }
        // With nothing on the body, trousers end where they did.
        let zones: [TravellerZone] = [.legs, .loins]
        #expect(TravellerZone.at(SIMD3(0, 1.07, 0), among: zones) == .legs)
        #expect(TravellerZone.at(SIMD3(0, 1.09, 0), among: zones) == nil)
        #expect(TravellerZone.at(SIMD3(0, 1.09, 0), among: zones, beneath: 1.116) == .legs)
    }
}
