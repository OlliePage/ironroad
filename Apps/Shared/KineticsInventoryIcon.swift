import SwiftUI

struct KineticsInventoryIcon: View {
    let balance: Int64
    var artScale: CGFloat = 1
    var body: some View {
        GeometryReader { proxy in
            let stage = KineticsInventoryStage(balance: balance)
            let size = min(proxy.size.width, proxy.size.height) * 0.9 * artScale
            Image(stage.assetName).resizable().interpolation(.none).scaledToFit()
                .frame(width: size * stage.relativeWidth, height: size * stage.relativeWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    Text(InventoryQuantity.text(balance)).font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(IronroadStyle.figure)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .lineLimit(1).minimumScaleFactor(0.5).padding(4)
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(balance) Kinetics")
    }
}
