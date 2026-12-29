import IronroadCore
import SwiftUI

/// What a piece of gear has left, on its picture: 100, 75, 50, 25 or 0, amber
/// from 25 down (`GearWear`). A broken piece is grey as well. The corner is the
/// one that no page puts a stack's count in.
private struct GearLeftMark: ViewModifier {
    let left: Int?
    let size: CGFloat

    func body(content: Content) -> some View {
        content
            .saturation(left == 0 ? 0 : 1)
            .opacity(left == 0 ? 0.45 : 1)
            .overlay(alignment: .bottomLeading) {
                if let left, size > 0 {
                    IronroadStyle.numberText(String(left), size: size)
                        .foregroundStyle(GearWear.isLow(left) ? IronroadStyle.lagging : IronroadStyle.cream)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 3).padding(.vertical, 1)
                        .background(IronroadStyle.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// Nil draws nothing: the thing never wears out. A `size` of zero greys a
    /// broken piece and leaves its number to the words beside it.
    func gearLeft(_ left: Int?, size: CGFloat) -> some View { modifier(GearLeftMark(left: left, size: size)) }
}
