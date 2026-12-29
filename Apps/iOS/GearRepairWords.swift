import IronroadCore
import SwiftUI

/// Why the last repair of a piece did not happen.
struct GearRepairNotice: Equatable {
    let itemID: ItemID
    let text: String
}

/// What a worn piece's page says above its repair: that it is broken, what the
/// player holds and is short of, and why the last try did not happen. Nothing for a piece at 100.
/// While the server has repairs stopped it says that instead of the price.
struct GearRepairWords: View {
    let bag: InventoryBag
    let itemID: ItemID
    let size: CGFloat
    var alignment = HorizontalAlignment.leading

    var body: some View {
        if let gear = bag.gear, let piece = gear.condition(of: itemID) {
            VStack(alignment: alignment, spacing: 6) {
                if piece.left == 0 { line(GearWearCopy.broken, IronroadStyle.lagging) }
                if gear.repairsStopped == true {
                    line(GearWearCopy.repairsStopped, IronroadStyle.cream)
                } else {
                    line(GearWearCopy.paying(piece.repairThousandths, from: gear.kineticsThousandths),
                         gear.kineticsThousandths < piece.repairThousandths ? IronroadStyle.decayText : IronroadStyle.cream)
                    if let notice = bag.place.repairNotice, notice.itemID == itemID { line(notice.text, IronroadStyle.decayText) }
                }
            }
            .multilineTextAlignment(alignment == .center ? .center : .leading)
            .accessibilityIdentifier("gear.repair.words")
        }
    }

    private func line(_ text: String, _ colour: Color) -> some View {
        IronroadStyle.numberText(text, size: size).foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }
}

/// The same with the button that pays, for the iPhone's pages. The iPad keeps
/// its verbs together at the foot of the pane.
struct GearRepairPanel: View {
    let bag: InventoryBag
    let itemID: ItemID

    var body: some View {
        if bag.gear?.condition(of: itemID) != nil {
            VStack(spacing: 14) {
                GearRepairWords(bag: bag, itemID: itemID, size: 18, alignment: .center)
                if let verb = bag.repairVerb(itemID) {
                    Button(action: verb.act) { Text(verb.title) }
                        .buttonStyle(CelebrationButtonStyle(kind: .primary))
                        .disabled(!verb.isEnabled)
                        .opacity(verb.isEnabled ? 1 : 0.45)
                        .accessibilityIdentifier(verb.identifier)
                }
            }
            .onDisappear { bag.place.repairNotice = nil }
        }
    }
}
