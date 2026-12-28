import IronroadCore
import RealityKit
import simd
import XCTest
@testable import Ironroad

/// The live traveller as RealityKit makes them, from the models inside the app.
/// Their shape is held to the bake's by `TravellerMeshTests`, in the package.
@MainActor
final class TravellerFigureTests: XCTestCase {
    private func dress(_ level: Int, _ worn: [String: String]) -> TravellerDress {
        TravellerDress(channels: AvatarChannels(levels: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })), worn: worn)
    }

    func testTheAppCarriesATravellerThatBendsAtEveryJoint() async throws {
        let figure = TravellerFigure(try await TravellerFigure.wardrobe())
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
        let figure = TravellerFigure(try await TravellerFigure.wardrobe())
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

    private func entityBounds(_ figure: TravellerFigure) -> BoundingBox {
        figure.show([])
        return figure.body?.visualBounds(relativeTo: figure.entity) ?? BoundingBox()
    }
}
