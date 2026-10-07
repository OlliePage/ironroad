import IronroadCore
import SwiftUI

struct KineticsInventoryIcon: View {
    let balance: Int64
    var artScale: CGFloat = 1
    var countFontSize: Double = InventoryBadgeLayout.countFontSize
    var body: some View {
        GeometryReader { proxy in
            let stage = KineticsInventoryStage(balance: balance)
            let text = InventoryQuantity.text(balance)
            let badgeSize = InventoryBadgeLayout.badgeSize(text: text, fontSize: countFontSize)
            let frames = InventoryBadgeLayout.layout(
                slotWidth: proxy.size.width, slotHeight: proxy.size.height,
                artScale: artScale, relativeWidth: stage.relativeWidth,
                badgeWidth: badgeSize.width, badgeHeight: badgeSize.height)
            ZStack(alignment: .topLeading) {
                Image(stage.assetName).resizable().interpolation(.none).scaledToFit()
                    .frame(width: frames.art.width, height: frames.art.height)
                    .offset(x: frames.art.x, y: frames.art.y)
                IronroadStyle.numberText(text, size: CGFloat(countFontSize))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1).fixedSize()
                    .frame(width: frames.badge.width, height: frames.badge.height)
                    .background {
                        if frames.art.intersects(frames.badge) {
                            RoundedRectangle(cornerRadius: 3).fill(IronroadStyle.background)
                        }
                    }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }
}
