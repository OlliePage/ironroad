import IronroadCore
import RealityKit
import XCTest
@testable import Ironroad

/// The pets as RealityKit makes them, from the models inside the app. How they
/// move is held to in the package, by `PetMotionTests`.
@MainActor
final class PetFigureTests: XCTestCase {
    func testTheFoxIsMadeWithEveryJointAndTakesAPose() async throws {
        let made = try await PetFigure.pet(of: .endurance)
        let figure = try XCTUnwrap(made)
        let body = try XCTUnwrap(figure.entity.children.first as? ModelEntity)
        let rest = body.jointTransforms
        XCTAssertEqual(rest.count, 27)
        // On the ground, and smaller than the traveller.
        let bounds = try XCTUnwrap(body.model).mesh.bounds
        XCTAssertEqual(bounds.min.y, 0, accuracy: 0.03)
        XCTAssertEqual(bounds.max.y, 0.8, accuracy: 0.1)

        let ground = try XCTUnwrap(VistaLie(position: .zero, before: SIMD3(0, 0, -1), after: SIMD3(0, 0, 1)))
        figure.advance(.init(seconds: 1.0 / 60, place: ground, camp: .camped))
        XCTAssertNotEqual(body.jointTransforms.map(\.rotation), rest.map(\.rotation))
        XCTAssertFalse(figure.isUp)
    }

    func testAPetWithoutAModelIsNotSeen() async throws {
        for skill in Skill.allCases {
            let figure = try await PetFigure.pet(of: skill)
            XCTAssertEqual(figure != nil, PetModels.approved[skill] != nil, skill.rawValue)
        }
    }
}
