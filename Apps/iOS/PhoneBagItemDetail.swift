import IronroadCore
import SwiftUI
import UIKit

struct EventBagSelection: Identifiable {
    let stack: ItemStack
    var id: String { stack.itemID.rawValue }
}

struct PhoneBagItemArt: View {
    let stack: ItemStack
    private var artwork: String? {
        if stack.itemID.rawValue == "roadwarden_boots" { return "RoadwardenBoots" }
        if stack.itemID.rawValue.hasPrefix("lamp_") { return "RoadwardenLamp" }
        guard let name = ItemCatalog.item(stack.itemID)?.assetName, UIImage(named: name) != nil else { return nil }
        return name
    }
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let artwork {
                Image(artwork).resizable().scaledToFit()
            } else {
                Image(systemName: "shippingbox.fill").resizable().scaledToFit()
                    .foregroundStyle(IronroadStyle.phoneBronze).padding(8)
            }
            if stack.quantity > 1 {
                Text(stack.quantity.formatted()).font(.caption.bold().monospacedDigit())
                    .padding(3).foregroundStyle(IronroadStyle.cream).background(IronroadStyle.background)
            }
        }.accessibilityHidden(true)
    }
}

struct PhoneBagItemDetail: View {
    let stack: ItemStack
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if embedded { content }
        else {
            NavigationStack {
                content.navigationTitle("Bag")
                    .toolbar { Button("Done") { dismiss() }.frame(minWidth: 44, minHeight: 44) }
            }
        }
    }
    private var content: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue)
                    .font(.system(.title, design: .serif).bold()).accessibilityAddTraits(.isHeader)
                PhoneBagItemArt(stack: stack).frame(height: 240)
                Text("Quantity: \(stack.quantity)").font(.headline)
                Text("Stored in your bag.").font(.body)
                if stack.itemID.rawValue == "roadwarden_boots" { Text("Cosmetic").font(.subheadline) }
            }.padding(24).frame(maxWidth: .infinity)
        }.foregroundStyle(IronroadStyle.cream).background(IronroadStyle.background)
            .accessibilityIdentifier("event.bag-item")
    }
}
