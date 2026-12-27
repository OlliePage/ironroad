import SwiftUI

/// The pixel arrow that means a level is about to go.
struct FadingArrow: View {
    let size: CGFloat

    var body: some View {
        Canvas { context, _ in
            let pixel = size / 6
            for (x, y, width) in [(2, 0, 2), (2, 1, 2), (2, 2, 2), (0, 3, 6), (1, 4, 4), (2, 5, 2)] {
                context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: CGFloat(width) * pixel, height: pixel)),
                             with: .color(IronroadStyle.rustBar))
            }
        }
        .frame(width: size, height: size)
    }
}
