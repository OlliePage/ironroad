import IronroadCore
import SwiftUI

struct EventBagSelection: Identifiable {
    let stack: ItemStack
    var id: String { stack.itemID.rawValue }
}

struct PhoneBagItemArt: View {
    let stack: ItemStack
    var fit: ItemArtwork.Fit = .contained
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ItemArtwork(itemID: stack.itemID, fit: fit)
            if stack.quantity > 1 {
                Text(stack.quantity.formatted()).font(.caption.bold().monospacedDigit())
                    .padding(3).foregroundStyle(IronroadStyle.cream).background(IronroadStyle.background)
            }
        }
    }
}

struct PhoneBagItemDetail: View {
    let stack: ItemStack
    /// Whether this server pays lifting XP for worn outfit pieces.
    var outfitsCount = false
    /// Whether this server lets a drink be drunk.
    var mixingAvailable = false
    var embedded = false
    /// What repairs it, where the piece lies in the bag.
    var bag: InventoryBag?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if embedded { content }
        else {
            NavigationStack {
                content.navigationTitle("Inventory")
                    .toolbar {
                        Button { dismiss() } label: { Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                    }
            }
        }
    }
    private var facts: [String] {
        Self.facts(for: stack.itemID, outfitsCount: outfitsCount, mixingAvailable: mixingAvailable)
    }
    /// What a drink does, or what a wearable item does and asks for; food, lamps and the rest have none.
    static func facts(for itemID: ItemID, outfitsCount: Bool, mixingAvailable: Bool) -> [String] {
        if mixingAvailable, let drink = ItemDrinking.fact(for: itemID) { return [drink] }
        guard let item = ItemCatalog.item(itemID), item.slot != nil else { return [] }
        return EquipmentBoostSummary.facts(item, liftingXPMultiplier: outfitsCount ? OutfitLadder.live.multiplier(for: item.id) : nil,
                                           skillGear: outfitsCount ? .live : nil)
    }
    /// "Ironbound Harness 25" for a piece that wears out, and the name alone for the rest.
    static func title(_ itemID: ItemID, left: Int?) -> String {
        let name = ItemCatalog.name(of: itemID)
        return left.map { GearWearCopy.named(name, left: $0) } ?? name
    }
    private var left: Int? { bag.flatMap { GearWear.left(stack.itemID, in: $0.gear) } }
    static func quantity(_ stack: ItemStack) -> String { "Quantity: \(CountFormat.whole(stack.quantity))" }
    /// Worn for its looks alone.
    static func note(for itemID: ItemID) -> String? { itemID.rawValue == "roadwarden_boots" ? "Cosmetic" : nil }
    private var content: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(Self.title(stack.itemID, left: left))
                    .font(.system(.title, design: .serif).bold())
                PhoneBagItemArt(stack: stack).gearLeft(left, size: 0).frame(height: 240)
                if let bag { GearRepairPanel(bag: bag, itemID: stack.itemID) }
                Text(Self.quantity(stack)).font(.headline)
                Text(ItemExamine.text(for: stack.itemID)).font(.body)
                if !facts.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(facts, id: \.self) { Text($0).font(IronroadStyle.font(.body)) }
                    }
                    .accessibilityIdentifier("event.bag-item.facts")
                }
                if let note = Self.note(for: stack.itemID) { Text(note).font(.subheadline) }
            }.padding(24).frame(maxWidth: .infinity)
        }.foregroundStyle(IronroadStyle.cream).background(IronroadStyle.background)
            .accessibilityIdentifier("event.bag-item")
    }
}
