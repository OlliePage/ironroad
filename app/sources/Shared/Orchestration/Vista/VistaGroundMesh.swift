import Foundation
import IronroadCore

/// A mesh as plain lists, ready to be copied into whatever draws it.
struct VistaMeshData: Sendable, Equatable {
    struct Vertex: Sendable, Equatable {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        /// Linear light, not sRGB. The fourth number means something different
        /// for each kind of mesh: see `ground` and `water`.
        var colour: SIMD4<Float>
        /// For land, the earth's colour in linear light, and how many metres
        /// the road's middle is to one side; nought for anything else.
        var road = SIMD4<Float>.zero
    }

    var vertices: [Vertex] = []
    var indices: [UInt32] = []

    var triangles: Int { indices.count / 3 }

    /// The box around it.
    var bounds: (low: SIMD3<Float>, high: SIMD3<Float>)? {
        guard let first = vertices.first?.position else { return nil }
        return vertices.reduce((first, first)) { (pointwiseMin($0.0, $1.position), pointwiseMax($0.1, $1.position)) }
    }
}

extension WorldTint {
    /// As light adds up, which is how a renderer mixes colours.
    var linear: SIMD3<Float> {
        func channel(_ value: Int) -> Float {
            let c = Float(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return SIMD3(channel(red), channel(green), channel(blue))
    }
}

extension VistaMeshData {
    /// The land of one tile, road and all, measured from the tile's own corner
    /// so that no number in it is large. The colour is what grows there, and
    /// its fourth number how much of the road shows: `vista_land` mixes the two
    /// itself, because an edge drawn from corner to corner is a soft band. The
    /// shade under trees and round boulders is already in both colours.
    static func ground(_ tile: WorldGroundTile) -> VistaMeshData {
        let corner = tile.origin
        return VistaMeshData(
            vertices: tile.grid.map { point in
                let open = 1 - Float(point.shadePerMille) / 1000
                return Vertex(
                    position: point.position.metres - corner, normal: point.normal,
                    colour: SIMD4(point.ground.linear * open, Float(point.roadPerMille) / 1000),
                    road: SIMD4(point.earth.linear * open, Float(point.acrossMM) / 1000))
            },
            indices: WorldGroundTile.triangles)
    }

    /// The water over one tile, or nothing where it is dry. The fourth colour
    /// number is how deep the water is, 0 at the shore and 1 at a metre.
    static func water(_ tile: WorldGroundTile) -> VistaMeshData? {
        guard tile.isWet else { return nil }
        let side = WorldGroundTile.corners
        let corner = tile.origin
        // Deep and dull: what shines on it is the sky, which changes.
        let tint = WorldTint(44, 66, 70).linear
        var mesh = VistaMeshData()
        var made: [Int: UInt32] = [:]

        for cell in 0..<(side - 1) * (side - 1) {
            let near = cell / (side - 1) * side + cell % (side - 1)
            let four = [near, near + side, near + 1, near + side + 1]
            guard let level = four.compactMap({ tile.grid[$0].waterMM }).max() else { continue }
            let numbers = four.map { index -> UInt32 in
                if let number = made[index] { return number }
                let point = tile.grid[index]
                // A dry corner of a wet cell is given the water's level, so the
                // surface runs on into the bank and the bank makes the shore.
                let height = point.waterMM ?? level
                let number = UInt32(mesh.vertices.count)
                let depth = min(1, max(0, Float(height - point.position.y) / 1000))
                mesh.vertices.append(Vertex(
                    position: WorldPoint(point.position.x, height, point.position.z).metres - corner,
                    normal: SIMD3(0, 1, 0), colour: SIMD4(tint.x, tint.y, tint.z, depth)))
                made[index] = number
                return number
            }
            mesh.indices += [numbers[0], numbers[1], numbers[2], numbers[2], numbers[1], numbers[3]]
        }
        return mesh
    }

    /// A plain box standing on the origin, for a thing with no model yet.
    /// A little narrower at the top, so that its lit and shaded sides differ.
    static func block(halfWidth: Float, height: Float, colour: WorldTint) -> VistaMeshData {
        let (low, high) = (max(halfWidth, 0.01), max(halfWidth, 0.01) * 0.8)
        let tint = colour.linear
        func point(_ x: Float, _ z: Float, top: Bool) -> SIMD3<Float> {
            top ? SIMD3(x * high, height, z * high) : SIMD3(x * low, 0, z * low)
        }
        let round: [(Float, Float)] = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
        var mesh = VistaMeshData()
        func face(_ corners: [SIMD3<Float>]) {
            let (a, b) = (corners[1] - corners[0], corners[2] - corners[0])
            let across = SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
            let normal = across / (across * across).sum().squareRoot()
            let first = UInt32(mesh.vertices.count)
            mesh.vertices += corners.map { Vertex(position: $0, normal: normal, colour: SIMD4(tint.x, tint.y, tint.z, 0)) }
            mesh.indices += [first, first + 1, first + 2, first, first + 2, first + 3]
        }
        for side in 0..<4 {
            let (a, b) = (round[side], round[(side + 1) % 4])
            face([point(a.0, a.1, top: false), point(b.0, b.1, top: false), point(b.0, b.1, top: true), point(a.0, a.1, top: true)])
        }
        // Nothing looks up from below, so there is no underside.
        face(round.map { point($0.0, $0.1, top: true) })
        return mesh
    }

    /// The same shape in more pieces, every one halved before any is halved again.
    func cut(into wanted: Int) -> VistaMeshData {
        guard triangles > 0 else { return self }
        var mesh = self
        var (next, whole) = (0, triangles)
        while mesh.triangles < wanted {
            let at = next * 3
            let corners = (0..<3).map { mesh.indices[at + $0] }
            func length(_ side: Int) -> Float {
                let way = mesh.vertices[Int(corners[(side + 1) % 3])].position - mesh.vertices[Int(corners[side])].position
                return (way * way).sum()
            }
            let side = (0..<3).max { length($0) < length($1) } ?? 0
            let (a, b, c) = (corners[side], corners[(side + 1) % 3], corners[(side + 2) % 3])
            var middle = mesh.vertices[Int(a)]
            middle.position = (middle.position + mesh.vertices[Int(b)].position) / 2
            let made = UInt32(mesh.vertices.count)
            mesh.vertices.append(middle)
            mesh.indices.replaceSubrange(at..<(at + 3), with: [a, made, c])
            mesh.indices += [made, b, c]
            next += 1
            if next == whole { (next, whole) = (0, mesh.triangles) }
        }
        return mesh
    }
}

extension WorldGroundTile {
    /// The tile's own corner in the world, in metres, at height nought.
    var origin: SIMD3<Float> { SIMD3(Float(id.x), 0, Float(id.z)) * (Float(Self.sideMM) / 1000) }
}
