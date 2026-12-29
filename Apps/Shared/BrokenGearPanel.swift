import IronroadCore
import SwiftUI

/// The gear that the session broke, on that session's result: each piece grey,
/// with its name and that it broke (Ollie, 29 December 2026). Nothing when
/// nothing broke.
struct BrokenGearPanel: View {
    let items: [ItemID]
    /// How large the picture of a single piece is.
    let picture: CGFloat
    let size: CGFloat

    var body: some View {
        if !items.isEmpty {
            // A whole outfit put on together can break together.
            let side = items.count > 2 ? picture * 0.6 : picture
            VStack(alignment: .leading, spacing: side / 6) {
                ForEach(items, id: \.self) { itemID in
                    HStack(spacing: side / 5) {
                        ItemArtwork(itemID: itemID, fit: .slot).gearLeft(0, size: 0).frame(width: side, height: side)
                        Text(GearWearCopy.broke(ItemCatalog.name(of: itemID)))
                            .font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.decayText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(picture / 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stoneSurface(IronroadStyle.well, border: IronroadStyle.decay, cornerRadius: 6, seed: 9_240)
            .accessibilityIdentifier("outcome.broken-gear")
        }
    }
}
