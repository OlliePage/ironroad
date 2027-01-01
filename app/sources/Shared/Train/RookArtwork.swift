import IronroadCore
import SwiftUI

/// The half-smile from the first panel of Rook's training illustration.
/// The portrait uses the same framing at picker, row and invitation sizes.
struct RookPortrait: View {
    let size: CGFloat

    var body: some View {
        let scale = size / 209
        Image("RookAtPractice")
            .resizable()
            .frame(width: 887 * scale, height: 1774 * scale)
            .offset(x: (443.5 - 565) * scale, y: (887 - 161) * scale)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color(red: 0.76, green: 0.59, blue: 0.47), lineWidth: max(1, size / 38)) }
    }
}

/// First panel of the practice painting, including the knot on his sleeve.
struct RookWearingKnot: View {
    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 422
            Image("RookAtPractice")
                .resizable()
                .frame(width: 887 * scale, height: 1774 * scale)
                .offset(x: -365 * scale, y: -37 * scale)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
    }
}

struct RookBenchScene: View {
    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, proxy.size.height / 1.5)
            Image("RookAtBench")
                .resizable()
                .frame(width: width, height: width * 1.5)
                .position(x: proxy.size.width / 2, y: proxy.size.height - width * 0.75)
        }
        .clipped()
    }
}

/// Three square portraits across, two down. Clip the neighbouring tiles
/// before the round rim, including at the smallest Watch size.
struct RookExpression: View {
    let mood: RookMood
    let size: CGFloat

    var body: some View {
        let tile: (CGFloat, CGFloat) = switch mood {
        case .neutral: (0, 0)
        case .smug: (1, 0)
        case .impressed: (2, 0)
        case .amused: (0, 1)
        case .frustrated: (1, 1)
        case .defeated: (2, 1)
        }
        Image("RookExpressions")
            .resizable()
            .frame(width: size * 3, height: size * 2)
            .offset(x: size * (1 - tile.0), y: size * (0.5 - tile.1))
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color(hex: 0xD6AC75), lineWidth: max(1, size / 38)) }
    }
}
