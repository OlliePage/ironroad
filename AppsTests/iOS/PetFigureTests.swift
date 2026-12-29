import IronroadCore
import RealityKit
import XCTest
@testable import Ironroad

/// The pets as RealityKit makes them, from the models inside the app. How they
/// move is held to in the package, by `PetMotionTests`.
@MainActor
final class PetFigureTests: XCTestCase {
    func testEveryPetWithAModelIsMadeAndTakesAPoseAndNoOtherIsSeen() async throws {
        XCTAssertFalse(PetModels.approved.isEmpty)
        let ground = try XCTUnwrap(VistaLie(position: .zero, before: SIMD3(0, 0, -1), after: SIMD3(0, 0, 1)))
        for skill in Skill.allCases {
            let made = try await PetFigure.pet(of: skill)
            XCTAssertEqual(made != nil, PetModels.approved[skill] != nil, skill.rawValue)
            guard let figure = made else { continue }

            let body = try XCTUnwrap(figure.entity.children.first as? ModelEntity)
            let rest = body.jointTransforms
            XCTAssertGreaterThan(rest.count, 20, skill.rawValue)
            // On the ground, and smaller than the traveller.
            let bounds = try XCTUnwrap(body.model).mesh.bounds
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.03, skill.rawValue)
            XCTAssertLessThan(bounds.max.y, 1.2, skill.rawValue)

            figure.advance(.init(seconds: 1.0 / 60, place: ground, camp: .camped))
            XCTAssertNotEqual(body.jointTransforms.map(\.rotation), rest.map(\.rotation), skill.rawValue)
            XCTAssertFalse(figure.isUp, skill.rawValue)
        }
    }
}
