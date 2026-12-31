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
