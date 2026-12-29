import Foundation

/// How a thing worn lies on the body, and its own pieces on one another.
///
/// Skin, cloth and leather grow corner by corner and bend with every joint. Iron
/// is stretched as a whole and hangs from one joint, so the lining of a cuirass
/// came out through the back of anybody who had trained, by up to 27 mm. Here
/// whatever is worn over something is lifted until it clears it, and what is
/// beneath then moves with what lies on it. Neither changes what cannot be seen
/// to be wrong: iron that clears its lining keeps its shape.
struct TravellerLayers: Sendable {
    /// One surface as it is laid: where its corners are, which way they face and
    /// what they move with.
    struct Layer: Sendable {
        var positions: [SIMD3<Float>]
        var normals: [SIMD3<Float>]
        var joints: [SIMD4<UInt16>]
        var weights: [SIMD4<Float>]

        init(_ piece: TravellerModel.Piece, positions: [SIMD3<Float>], normals: [SIMD3<Float>]) {
            self.positions = positions
            self.normals = normals
            joints = piece.joints
            weights = piece.weights
        }
    }

    /// The one corner that rests next above another: of which layer, and which corner of it.
    struct Cover: Sendable, Equatable {
        let corner: Int
        let layer: Int
        let above: Int
    }

    /// For each layer, the body first and then the garment's pieces as the file has them.
    let covers: [[Cover]]
    /// How low it comes on the body, in metres above the ground.
    let hem: Double?

    /// What is left between two layers, in metres.
    static let clearance: Float = 0.004
    /// Two corners are one above the other when they rest no further apart than
    /// this sideways, and no further than that outwards. A strap fitted a
    /// millimetre under the lining it lies on still counts as over it.
    private static let aside: Float = 0.010
    private static let outwards: ClosedRange<Float> = -0.005...0.040

    init(body: TravellerModel.Piece, garment: [TravellerModel.Piece]) {
        let pieces = [body] + garment
        let hard = pieces.indices.filter { $0 > 0 && Self.isHard(pieces[$0]) }
        let near = pieces.map { Near($0.positions) }
        covers = pieces.indices.map { under -> [Cover] in
            guard !hard.contains(under) else { return [] }
            // Iron goes over everything, and what is soft over what comes before it.
            let over = pieces.indices.filter { hard.contains($0) || $0 > under }
            let normals = TravellerWardrobe.normals(pieces[under].positions, pieces[under].triangles)
            return pieces[under].positions.indices.compactMap { corner -> Cover? in
                let (place, way) = (pieces[under].positions[corner], normals[corner])
                var next: Cover?
                var least = Float.infinity
                for layer in over {
                    guard let above = near[layer].corner(nearest: place) else { continue }
                    let gap: SIMD3<Float> = pieces[layer].positions[above] - place
                    let out: Float = (gap * way).sum()
                    let side: SIMD3<Float> = gap - way * out
                    let far: Float = (gap * gap).sum()
                    guard far < least, Self.outwards.contains(out), (side * side).sum() < Self.aside * Self.aside else { continue }
                    least = far
                    next = Cover(corner: corner, layer: layer, above: above)
                }
                return next
            }
        }
        hem = garment.flatMap(\.positions).map { Double($0.y) }.min()
    }

    /// Whether a piece keeps its own shape and moves with one joint.
    static func isHard(_ piece: TravellerModel.Piece) -> Bool {
        guard let joint = piece.joints.first?.x else { return false }
        return zip(piece.joints, piece.weights).allSatisfy { $0.x == joint && $1.x > 0.999 }
    }

    /// Lays a body that has grown, and the garment over it.
    func lay(_ layers: inout [Layer]) {
        guard layers.count == covers.count else { return }
        // From the skin outwards, so that whatever lifts something is itself in its place.
        for (under, covers) in covers.enumerated() {
            let below = layers[under]
            for cover in covers {
                let way = below.normals[cover.corner]
                let gap: SIMD3<Float> = layers[cover.layer].positions[cover.above] - below.positions[cover.corner]
                let clear: Float = (gap * way).sum()
                if clear < Self.clearance { layers[cover.layer].positions[cover.above] += way * (Self.clearance - clear) }
            }
        }
        // And back inwards: the iron leads, then the straps, the lining and the skin.
        for (under, covers) in covers.enumerated().reversed() {
            for cover in covers {
                layers[under].joints[cover.corner] = layers[cover.layer].joints[cover.above]
                layers[under].weights[cover.corner] = layers[cover.layer].weights[cover.above]
            }
        }
    }
}

/// Corners sorted into boxes, to find the nearest without asking every one.
private struct Near {
    /// Further than two corners one above the other can be (`TravellerLayers`).
    private static let size: Float = 0.042
    private let positions: [SIMD3<Float>]
    private let boxes: [SIMD3<Int32>: [Int]]
    private let low: SIMD3<Float>
    private let high: SIMD3<Float>

    init(_ positions: [SIMD3<Float>]) {
        self.positions = positions
        boxes = Dictionary(grouping: positions.indices) { Self.box(positions[$0]) }
        let first = positions.first ?? .zero
        low = positions.reduce(first) { pointwiseMin($0, $1) } - Self.size
        high = positions.reduce(first) { pointwiseMax($0, $1) } + Self.size
    }

    private static func box(_ place: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((place / size).rounded(.down)) }

    func corner(nearest place: SIMD3<Float>) -> Int? {
        guard all(place .>= low), all(place .<= high) else { return nil }
        let middle = Self.box(place)
        var nearest: Int?
        var least = Self.size * Self.size
        for number in 0..<27 {
            let step = SIMD3<Int32>(Int32(number % 3) - 1, Int32(number / 3 % 3) - 1, Int32(number / 9) - 1)
            for corner in boxes[middle &+ step] ?? [] {
                let gap: SIMD3<Float> = positions[corner] - place
                let far: Float = (gap * gap).sum()
                guard far < least else { continue }
                least = far
                nearest = corner
            }
        }
        return nearest
    }
}
