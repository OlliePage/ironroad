import Foundation
import IronroadCore

/// The marks' shapes, until there are approved models for them. Onward is +Z,
/// and each reaches a hand's breadth into the ground, so that no edge of it
/// floats on a slope. The fourth colour number is how much it glows.
extension VistaMeshData {
    static func mark(_ mark: VistaMark) -> VistaMeshData {
        let stone = tint(82, 70, 56, glow: 0), bronze = tint(158, 118, 64, glow: 0)
        let gold = tint(232, 190, 98, glow: 0.35), light = tint(255, 230, 168, glow: 0.7)
        let pale = tint(202, 188, 158, glow: 0.08)
        let top = Float(VistaMark.heightMM) / 1000
        var mesh = VistaMeshData()
        switch mark {
        case .travelled:
            mesh.prism(circle(0.34, sides: 20), top: top * 0.6, stone)
            mesh.prism(circle(0.13, sides: 12), top: top, bronze)
        case .underfoot:
            mesh.ring(from: 0.54, to: 0.6, sides: 32, top: top * 0.4, gold)
        case .affordable:
            mesh.ring(from: 0.27, to: 0.36, sides: 20, top: top, gold)
            mesh.prism(circle(0.18, sides: 14), top: top, light)
        case .beyond:
            mesh.ring(from: 0.3, to: 0.35, sides: 24, top: top * 0.5, pale) { $0 % 4 < 2 }
        case .pending:
            mesh.ring(from: 0.3, to: 0.36, sides: 20, top: top, gold)
            let arm: [SIMD2<Float>] = [SIMD2(0, 0.2), SIMD2(0.18, 0.0), SIMD2(0.18, -0.11), SIMD2(0, 0.09)]
            mesh.prism(arm, top: top, light)
            mesh.prism(arm.reversed().map { SIMD2(-$0.x, $0.y) }, top: top, light)
        }
        return mesh
    }

    private static let depth: Float = -0.1

    private static func tint(_ red: Int, _ green: Int, _ blue: Int, glow: Float) -> SIMD4<Float> {
        SIMD4(WorldTint(red, green, blue).linear, glow)
    }

    /// Anticlockwise from above, as every outline here is. `x` is to the left
    /// of onward, `y` onward.
    private static func circle(_ radius: Float, sides: Int) -> [SIMD2<Float>] {
        (0..<sides).map { side in
            let turn = 2 * Float.pi * Float(side) / Float(sides)
            return SIMD2(sin(turn), cos(turn)) * radius
        }
    }

    /// An upright shape with a flat top and no hollows in its outline.
    private mutating func prism(_ outline: [SIMD2<Float>], top: Float, _ colour: SIMD4<Float>) {
        func at(_ point: SIMD2<Float>, _ height: Float) -> SIMD3<Float> { SIMD3(point.x, height, point.y) }
        face(outline.map { at($0, top) }, colour)
        for (index, point) in outline.enumerated() {
            let next = outline[(index + 1) % outline.count]
            face([at(point, top), at(point, Self.depth), at(next, Self.depth), at(next, top)], colour)
        }
    }

    private mutating func ring(
        from inner: Float, to outer: Float, sides: Int, top: Float, _ colour: SIMD4<Float>,
        keeping isKept: (Int) -> Bool = { _ in true }
    ) {
        let (inside, outside) = (Self.circle(inner, sides: sides), Self.circle(outer, sides: sides))
        for side in 0..<sides where isKept(side) {
            let next = (side + 1) % sides
            prism([outside[side], outside[next], inside[next], inside[side]], top: top, colour)
        }
    }

    /// A flat face with corners of its own, so that its edges stay sharp.
    private mutating func face(_ corners: [SIMD3<Float>], _ colour: SIMD4<Float>) {
        let (a, b) = (corners[1] - corners[0], corners[2] - corners[0])
        let across = SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        let normal = across / (across.x * across.x + across.y * across.y + across.z * across.z).squareRoot()
        let first = UInt32(vertices.count)
        vertices += corners.map { Vertex(position: $0, normal: normal, colour: colour) }
        for corner in 1..<UInt32(corners.count - 1) { indices += [first, first + corner, first + corner + 1] }
    }
}
