import IronroadCore
import SwiftUI

/// One end of the bar with its plates on, as it stands in the gym.
struct LoadedBar: View {
    /// Heaviest first.
    let eachSide: [Double]
    /// Points to one of the picture's pixels.
    let scale: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(([LoadedBarLayout.bar] + LoadedBarLayout(eachSide: eachSide).pieces).enumerated()), id: \.offset) { _, piece in
                Image(piece.asset)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: piece.frame.width * scale, height: piece.frame.height * scale)
                    .offset(x: piece.frame.minX * scale, y: piece.frame.minY * scale)
            }
        }
        .frame(width: LoadedBarLayout.size.width * scale, height: LoadedBarLayout.size.height * scale, alignment: .topLeading)
        .containerIdentifier("train.weight.bar")
    }
}
