import IronroadCore
import SwiftUI

/// The badge of a routine, or a workout, that came from Hevy.
struct HevyMark: View {
    var size: CGFloat = 34
    /// As small as a word on a line, where the square would be too tall.
    var isTag = false

    var body: some View {
        Text("Hevy")
            .font(.system(size: size * 9.5 / 34, weight: .bold))
            .foregroundStyle(Color(hex: 0x111111))
            .fixedSize()
            .padding(.horizontal, isTag ? 4 : 0)
            .frame(width: isTag ? nil : size, height: isTag ? 13 : size)
            .background(.white, in: RoundedRectangle(cornerRadius: isTag ? 4 : LogBadgeMark.radius(size)))
    }
}
