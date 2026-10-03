import SwiftUI

struct KineticsInventoryIcon: View {
    let balance: Int64
    var artScale: CGFloat = 1
    var body: some View {
        GeometryReader { proxy in
            let stage = KineticsInventoryStage(balance: balance)
            let count = InventoryQuantity.text(balance)
            let available = min(proxy.size.width, proxy.size.height)
            let desired = min(available * 0.9 * artScale * stage.relativeWidth, available * 0.98)
            // The count has its own reserved corner and the art fits beside or
            // below it, never under it (app audit F27).
            let layout = KineticsInventoryLayout(
                cellWidth: Double(proxy.size.width),
                cellHeight: Double(proxy.size.height),
                count: count,
                desiredArtSide: Double(desired)
            )
            ZStack {
                Image(stage.assetName).resizable().interpolation(.none).scaledToFit()
                    .frame(width: CGFloat(layout.art.width), height: CGFloat(layout.art.height))
                    .position(x: CGFloat(layout.art.x + layout.art.width / 2),
                              y: CGFloat(layout.art.y + layout.art.height / 2))
                Text(count)
                    .font(IronroadStyle.gameFont(size: CGFloat(KineticsInventoryLayout.countFontSize)))
                    // The box is measured at the default text size; the slot
                    // does not grow with Dynamic Type, so neither does this.
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: CGFloat(layout.badge.width), height: CGFloat(layout.badge.height))
                    .position(x: CGFloat(layout.badge.x + layout.badge.width / 2),
                              y: CGFloat(layout.badge.y + layout.badge.height / 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(balance) Kinetics")
    }
}
