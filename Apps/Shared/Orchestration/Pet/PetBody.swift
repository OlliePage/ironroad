import Foundation

/// A pet as its own file has it: its joints, and its surfaces ready to be drawn.
struct PetBody: Sendable {
    let rig: PetRig
    let parts: [TravellerFigureMesh.Part]

    init(_ data: Data, manner: PetManner = PetManner()) throws {
        let model = try TravellerModel(data)
        rig = try PetRig(model, manner: manner)
        // Which way each corner faces is taken over the whole coat, or a line
        // would show wherever one colour or one side of the picture meets another.
        var facing: [SIMD3<Float>: SIMD3<Float>] = [:]
        let faces = model.pieces.map { TravellerWardrobe.normals($0.positions, $0.triangles) }
        for (piece, normals) in zip(model.pieces, faces) {
            for (corner, normal) in zip(piece.positions, normals) { facing[corner, default: .zero] += normal }
        }
        parts = zip(model.pieces, faces).map { piece, own -> TravellerFigureMesh.Part in
            let normals = zip(piece.positions, own).map { corner, normal -> SIMD3<Float> in
                let sum = facing[corner] ?? normal
                let long = (sum * sum).sum().squareRoot()
                return long > 0.001 ? sum / long : normal
            }
            return TravellerWardrobe.part(
                piece, owner: "pet", model.materials[piece.material], positions: piece.positions, normals: normals,
                triangles: piece.triangles)
        }
    }
}
