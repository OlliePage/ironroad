import IronroadCore
import SwiftUI

/// The medal pictures and the colours that go with each metal.
extension Medal {
    /// On its ribbon, 23 by 29 of its own pixels.
    var picture: String { "TrainMedal\(MedalWords.name(self))" }
    /// The coin alone, 17 by 17.
    var coin: String { "TrainCoin\(MedalWords.name(self))" }

    var colour: Color {
        switch self {
        case .gold: Color(hex: 0xFFE93F)
        case .silver: Color(hex: 0xEAF2F8)
        case .bronze: Color(hex: 0xE79A58)
        }
    }

    /// Its line in the chart, where the others' colours would be too bright.
    var line: Color {
        switch self {
        case .gold: Color(hex: 0xF7C93C)
        case .silver: Color(hex: 0xD2DBE2)
        case .bronze: Color(hex: 0xD98A4C)
        }
    }

    /// Turns the player's own figure into a ghost of this metal.
    var tint: ColorMatrix {
        switch self {
        case .gold: .lit(red: 2.5139, green: 1.3425, blue: 0.3328)
        case .silver: .lit(red: 1.2075, green: 1.2075, blue: 1.2075, less: 0.075)
        case .bronze: .lit(red: 2.062, green: 1.0644, blue: 0.5491)
        }
    }
}

extension ColorMatrix {
    /// A coin that nobody has won.
    static let unwon = lit(red: 0.45, green: 0.45, blue: 0.45)

    /// A picture in one colour, by how light each of its pixels is.
    static func lit(red: Float, green: Float, blue: Float, less: Float = 0) -> ColorMatrix {
        var matrix = ColorMatrix()
        (matrix.r1, matrix.r2, matrix.r3, matrix.r5) = (0.2126 * red, 0.7152 * red, 0.0722 * red, -less)
        (matrix.g1, matrix.g2, matrix.g3, matrix.g5) = (0.2126 * green, 0.7152 * green, 0.0722 * green, -less)
        (matrix.b1, matrix.b2, matrix.b3, matrix.b5) = (0.2126 * blue, 0.7152 * blue, 0.0722 * blue, -less)
        return matrix
    }
}
