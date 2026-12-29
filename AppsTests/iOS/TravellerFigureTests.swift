import IronroadCore
import RealityKit
import simd
import XCTest
@testable import Ironroad

/// The live traveller as RealityKit makes them, from the models inside the app.
/// Their shape is held to the bake's by `TravellerMeshTests`, in the package.
@MainActor
final class TravellerFigureTests: XCTestCase {
    private func channels(_ level: Int) -> AvatarChannels {
        AvatarChannels(levels: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }))
    }

    private func dress(_ level: Int, _ worn: [String: String]) -> TravellerDress {
        TravellerDress(channels: channels(level), worn: worn)
    }

    func testTheAppCarriesATravellerThatBendsAtEveryJoint() async throws {
        let figure = try TravellerFigure(await TravellerFigure.wardrobe())
        let rig = figure.wardrobe.rig
        try await figure.wear(dress(50, ["body": "cuirass_iron", "weapon": "spear_ash"]))

        let body = try XCTUnwrap(figure.body)
        let mesh = try XCTUnwrap(body.model).mesh
        XCTAssertEqual(mesh.contents.skeletons.count, 1)
        XCTAssertEqual(body.jointTransforms.count, 26)
        XCTAssertEqual(body.model?.materials.count, mesh.contents.models["traveller"]?.parts.count)
        // About the height of a person, standing on the ground and not in it.
        let bounds = entityBounds(figure)
        XCTAssertEqual(bounds.min.y, 0, accuracy: 0.03)
        XCTAssertEqual(bounds.max.y, 1.8, accuracy: 0.15)

        // RealityKit turns each joint as it is told, and the spear goes with the hand.
        let build = dress(50, [:]).build
        let pose = try rig.pose("walk", frame: 11, loops: true, build: build)
        figure.hold(pose)
        let stance = rig.stance(pose)
        var worlds: [String: simd_float4x4] = [:]
        for (name, transform) in zip(body.jointNames, body.jointTransforms) {
            let joint = String(try XCTUnwrap(name.split(separator: "/").last))
            let number = try XCTUnwrap(rig.number(of: joint))
            let above = rig.joints[number].parent.map { rig.joints[$0].name }.flatMap { worlds[$0] } ?? matrix_identity_float4x4
            let world = above * transform.matrix
            worlds[joint] = world
            let place = SIMD3<Float>(stance.places[number])
            XCTAssertLessThan(simd_distance(SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z), place), 0.001, joint)
        }
        let spear = try XCTUnwrap(figure.carried["weapon"])
        let grip = SIMD3<Float>(try XCTUnwrap(rig.sockets["socket_weapon"]).rest)
        let held = SIMD3<Float>(try XCTUnwrap(rig.place(of: "socket_weapon", in: stance)))
        XCTAssertLessThan(simd_distance(spear.convert(position: grip, to: figure.entity), held), 0.001)
    }

    func testANewLookTakesThePlaceOfTheOldAndKeepsWhatWasShown() async throws {
        let figure = try TravellerFigure(await TravellerFigure.wardrobe())
        figure.show(["pack_worn", "weapon"])
        try await figure.wear(dress(1, ["body": "tunic_linen", "weapon": "spear_ash"]))
        let first = try XCTUnwrap(figure.body)
        XCTAssertEqual(Set(figure.carried.filter { $0.value.isEnabled }.keys), ["pack_worn", "weapon"])

        try await figure.wear(dress(99, ["body": "brigandine_leather"]))
        let second = try XCTUnwrap(figure.body)
        XCTAssertNil(first.parent)
        XCTAssertTrue(second.parent === figure.entity)
        XCTAssertNil(figure.carried["weapon"])
        XCTAssertEqual(Set(figure.carried.filter { $0.value.isEnabled }.keys), ["pack_worn"])
        XCTAssertEqual(figure.entity.children.count, 1 + figure.carried.count)
    }

    func testOnTheRoadTheyWalkGetWetAndMakeCamp() async throws {
        let figure = try TravellerFigure(await TravellerFigure.wardrobe())
        let equipped = try ["plate_cuirass", "leather_leggings", "ash_spear"].map { try XCTUnwrap(ItemCatalog.item(ItemID(rawValue: $0))) }
        try await figure.wear(figure.wardrobe.dress(channels: channels(40), equipped: equipped))
        XCTAssertNotNil(figure.carried["weapon"])

        var moment = TravellerMotion.Moment(seconds: 1.0 / 60, stepped: 0.3, speed: 1.2)
        try figure.advance(moment)
        let before = try XCTUnwrap(figure.body).jointTransforms
        moment.stepped = 0.6
        try figure.advance(moment)
        XCTAssertNotEqual(try XCTUnwrap(figure.body).jointTransforms, before)
        XCTAssertTrue(figure.isUp)

        // Every surface is drawn by the world's shader and hears of the rain and the days.
        func said() throws -> Set<SIMD2<Float>> {
            let drawn = [try XCTUnwrap(figure.body)] + Array(figure.carried.values)
            return Set(try drawn.flatMap { try XCTUnwrap($0.model).materials }.map {
                let value = try XCTUnwrap($0 as? CustomMaterial).custom.value
                return SIMD2(value.y, value.w)
            })
        }
        XCTAssertEqual(try said(), [SIMD2(0, 0)])
        figure.treatment = .world(wet: 0.75, dust: 0.5)
        XCTAssertEqual(try said(), [SIMD2(0.75, 0.5)])

        moment.speed = 0
        moment.camp = .camped
        for _ in 0..<(20 * 60) { try figure.advance(moment) }
        XCTAssertFalse(figure.isUp)
        XCTAssertEqual(Set(figure.carried.filter { $0.value.isEnabled }.keys), ["pack_ground", "fire", "bedroll"])

        // A wind from behind the way they face, whichever way that is.
        figure.entity.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        let felt = figure.feels(SIMD3(3, 0, 0))
        XCTAssertEqual(felt.x, 0, accuracy: 0.001)
        XCTAssertEqual(felt.y, 3, accuracy: 0.001)
    }

    func testAFightDrawsTheSameShapeWithALineAroundIt() async throws {
        let figure = try TravellerFigure(await TravellerFigure.wardrobe())
        try await figure.wear(dress(70, ["body": "cuirass_iron", "weapon": "spear_ash"]))
        let body = try XCTUnwrap(figure.body)
        let mesh = try XCTUnwrap(body.model).mesh
        XCTAssertTrue(body.children.isEmpty)

        figure.treatment = .fight(rim: SIMD3(1, 0.45, 0.12))
        try figure.stayOnGuard(at: 0)
        XCTAssertTrue(figure.body === body)
        XCTAssertTrue(body.model?.mesh === mesh)
        for material in try XCTUnwrap(body.model).materials {
            XCTAssertEqual(try XCTUnwrap(material as? CustomMaterial).lightingModel, .unlit)
        }
        // The line is the very same shape, and moves with it.
        let line = try XCTUnwrap(body.children.first as? ModelEntity)
        XCTAssertTrue(line.model?.mesh === mesh)
        try figure.stayOnGuard(at: 1.3)
        XCTAssertEqual(line.jointTransforms, body.jointTransforms)
        XCTAssertEqual(try XCTUnwrap(figure.carried["weapon"]).children.count, 1)
        XCTAssertEqual(Set(figure.carried.filter { $0.value.isEnabled }.keys), ["weapon"])

        // The road has no lines.
        figure.treatment = .world(wet: 0)
        XCTAssertFalse(line.isEnabled)
        XCTAssertEqual(figure.entity.children.count, 1 + figure.carried.count)
    }

    func testTheFightShowsTheirOwnTraveller() async throws {
        let stage = FightTravellerStage()
        await stage.show(TravellerLooks(channels: channels(40), equipped: ["ash_spear", "leather_jerkin"]), rim: SIMD3(1, 0.45, 0.12))
        XCTAssertTrue(stage.isReady)
        let figure = try XCTUnwrap(stage.figure)
        XCTAssertNotNil(figure.carried["weapon"])
        let before = try XCTUnwrap(figure.body).jointTransforms
        for _ in 0..<30 { stage.tick(1.0 / 60) }
        XCTAssertNotEqual(try XCTUnwrap(figure.body).jointTransforms, before)
        XCTAssertEqual(Set(figure.carried.filter { $0.value.isEnabled }.keys), ["weapon"])
        // Beaten, they lie where they fell, however long nobody touches anything.
        var fight = FightSession.preview()
        for _ in 0..<100 where !fight.isOver { try fight.endTurn() }
        XCTAssertEqual(fight.outcome, .knockedOut)
        stage.reel = FightReel(opening: fight, at: .now)
        stage.tick(1.0 / 60, at: .now.addingTimeInterval(60))
        let body = try XCTUnwrap(figure.body)
        let hips = try XCTUnwrap(body.jointNames.firstIndex { $0.hasSuffix("hips") })
        XCTAssertGreaterThan(abs(body.jointTransforms[hips].rotation.imag.x), 0.5)
        stage.reel = nil
        stage.tick(1.0 / 60)
        XCTAssertLessThan(abs(body.jointTransforms[hips].rotation.imag.x), 0.2)
        // The same figure in new kit, not another one.
        await stage.show(TravellerLooks(channels: channels(41), equipped: []), rim: SIMD3(1, 0.45, 0.12))
        XCTAssertTrue(stage.figure === figure)
        XCTAssertNil(figure.carried["weapon"])
    }

    func testAFormerSelfIsTheTravellerOfThatDayTurnedToFaceThem() async throws {
        var fight = FightSession.previewFormerSelf()
        let former = try XCTUnwrap(fight.formerSelf)
        let looks = try XCTUnwrap(TravellerLooks(former))
        XCTAssertEqual(looks.channels, former.body)
        // One met before that was kept has none, and stays a silhouette.
        XCTAssertNil(TravellerLooks(FormerSelf(
            character: former.character, weapon: former.weapon, armourDefence: 0, totalLevel: 1, totalLevelNow: 1)))

        let stage = FightTravellerStage(.enemy)
        await stage.show(looks, rim: Species.travellerRim)
        XCTAssertTrue(stage.isReady)
        let figure = try XCTUnwrap(stage.figure)
        XCTAssertNotNil(figure.carried["weapon"])
        // The skin is in shadow for as long as the body has no face, and no longer.
        XCTAssertEqual(figure.treatment, .opposite(rim: Species.travellerRim, inShadow: !figure.wardrobe.hasFace))
        // They look towards the camera, and to the left of it: at the traveller.
        let faces = figure.entity.orientation.act(SIMD3<Float>(0, 0, 1))
        XCTAssertGreaterThan(simd_dot(faces, simd_normalize(SIMD3(-2.2, 0, -4))), 0.5)
        XCTAssertLessThan(simd_dot(faces, simd_normalize(SIMD3(-4, 0, 2.2))), -0.5)
        // The light stays where it was, on them and on the line around them.
        let body = try XCTUnwrap(figure.body)
        let line = try XCTUnwrap(body.children.first as? ModelEntity)
        for material in try XCTUnwrap(body.model).materials + XCTUnwrap(line.model).materials {
            XCTAssertEqual(try XCTUnwrap(material as? CustomMaterial).custom.value.w, TravellerTreatment.turn)
        }

        // Each does their own part of one fight: the traveller lies there, and it stands over them.
        let traveller = FightTravellerStage()
        await traveller.show(TravellerLooks(channels: channels(40), equipped: []), rim: Species.travellerRim)
        for _ in 0..<100 where !fight.isOver { try fight.endTurn() }
        XCTAssertEqual(fight.outcome, .knockedOut)
        func isLying(_ stage: FightTravellerStage) throws -> Bool {
            let body = try XCTUnwrap(stage.figure?.body)
            let hips = try XCTUnwrap(body.jointNames.firstIndex { $0.hasSuffix("hips") })
            return abs(body.jointTransforms[hips].rotation.imag.x) > 0.5
        }
        for one in [stage, traveller] {
            one.reel = FightReel(opening: fight, at: .now)
            one.tick(1.0 / 60, at: .now.addingTimeInterval(60))
        }
        XCTAssertTrue(try isLying(traveller))
        XCTAssertFalse(try isLying(stage))

        // On a page they hold what they are told to, and take a moment to get there.
        stage.reel = nil
        stage.take(.down)
        stage.tick(1.0 / 60)
        XCTAssertFalse(try isLying(stage))
        for _ in 0..<30 { stage.tick(1.0 / 60) }
        XCTAssertTrue(try isLying(stage))
    }

    private func entityBounds(_ figure: TravellerFigure) -> BoundingBox {
        figure.show([])
        return figure.body?.visualBounds(relativeTo: figure.entity) ?? BoundingBox()
    }
}
