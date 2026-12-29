import RealityKit
import UIKit
import XCTest
@testable import Ironroad

@available(iOS 27.0, *)
@MainActor
final class VistaMaterialsTests: XCTestCase {
    func testAModelKeepsItsOwnGlowInTheAir() throws {
        let haze = VistaLook.Haze(colour: SIMD4(0.6, 0.6, 0.7, 0.3), reach: SIMD4(30, 60, 0, 0), wind: .zero, sun: .zero)
        let materials = try VistaMaterials(haze: haze)
        let plain = UIGraphicsImageRendererFormat()
        plain.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4), format: plain).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        var flame = PhysicallyBasedMaterial()
        flame.emissiveColor = .init(texture: .init(try TextureResource(
            image: XCTUnwrap(picture.cgImage), options: .init(semantic: .color))))
        flame.emissiveIntensity = 2
        let lit = try XCTUnwrap(materials.model(from: flame, sways: false) as? CustomMaterial)
        XCTAssertNotNil(lit.emissiveColor.texture)
        XCTAssertEqual(lit.custom.value, SIMD4(2, 1, 0, 0))
        XCTAssertEqual(lit.faceCulling, .back)

        let stone = try XCTUnwrap(materials.model(from: PhysicallyBasedMaterial(), sways: true) as? CustomMaterial)
        XCTAssertNil(stone.emissiveColor.texture)
        XCTAssertEqual(stone.custom.value.y, 0)
        // Nothing of it is cut out. RealityKit may give no threshold back as nought, which cuts nothing either.
        XCTAssertEqual(stone.opacityThreshold ?? 0, 0)

        // A painted card is cut out, and seen from both sides.
        var leaf = PhysicallyBasedMaterial()
        leaf.opacityThreshold = 0.5
        let card = try XCTUnwrap(materials.model(from: leaf, sways: true) as? CustomMaterial)
        XCTAssertEqual(card.opacityThreshold, 0.5)
        XCTAssertEqual(card.faceCulling, .none)
    }
}
