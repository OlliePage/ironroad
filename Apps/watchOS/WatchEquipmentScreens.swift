import IronroadCore
import SwiftUI

struct WatchInventoryScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var bag: WatchBagReadModel
    let refresh: () async -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var slotFrames: [Int: CGRect] = [:]
    @State private var drag: WatchInventoryDrag?
    @GestureState private var fingerIsDown = false
    @State private var targetedSlot: Int?
    @State private var selectedItem: String?
    @State private var movingID: String?

    private var balance: Int64 { skills.kinetics?.balance ?? 0 }
    private var bagItems: [OwnedEquipmentItemPayload] { model.items.filter { !$0.isEquipped } }
    private var availableIDs: [String] {
        (balance > 0 ? [InventoryArrangement.currencyID] : []) + bagItems.map { $0.id }
    }
    private var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }
    private var arrangement: InventoryArrangement {
        var result = settings.inventoryArrangement
        // Add discoveries before hiding known absent items so the displayed
        // positions are exactly those a move will use in canonical storage.
        // Legacy keys are resolved first so a pre-repeat-drops save doesn't
        // show the same item twice (its old key plus the discovered copy id).
        if model.hasLoadedOnce, skills.kinetics != nil {
            result.includeMissing(availableIDs: availableIDs, resolvingLegacyKeysAgainst: bagItems)
        }
        var hidden = Set(model.items.filter(\.isEquipped).map { $0.id })
        if let wallet = skills.kinetics, wallet.balance == 0 {
            hidden.insert(InventoryArrangement.currencyID)
        }
        return result.projected(hidingIDs: hidden)
    }

    var body: some View {
        GeometryReader { proxy in
            WatchMasterScreen(title: "Inventory") {
                HStack {
                    Text("Inventory").font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(WatchMasterStyle.gold)
                    Spacer()
                    Text("\(arrangement.slots.compactMap { $0 }.count) / 28")
                        .foregroundStyle(WatchMasterStyle.muted)
                }
                if movingID != nil {
                    Text("Tap a slot to place the item.")
                    Button("Cancel move") { movingID = nil }.buttonStyle(.plain)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4),
                                          count: columnCount(width: proxy.size.width)), spacing: 4) {
                    ForEach(0..<InventoryArrangement.capacity, id: \.self) { index in
                        slot(index)
                    }
                }
                .coordinateSpace(name: "watch.inventory.grid")
                .onPreferenceChange(WatchInventorySlotFrames.self) { slotFrames = $0 }
                .overlay(alignment: .topLeading) {
                    if let drag, let frame = slotFrames[drag.source] {
                        cell(id: drag.id, index: drag.source)
                            .frame(width: frame.width, height: frame.height)
                            .shadow(color: .black.opacity(0.6), radius: 5, y: 3)
                            .position(x: drag.location.x + drag.offset.width,
                                      y: drag.location.y + drag.offset.height)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                Text("Drag items to arrange. Hold an item for Move item, then scroll to any slot.")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
                NavigationLink(value: WatchOutcomeDestination.tab(.wornEquipment)) {
                    WatchMasterRow(icon: "NavEquipment", title: "Equipment")
                }.buttonStyle(.plain)
                NavigationLink("Found equipment", value: WatchOutcomeDestination.discovery(workoutID: nil, findID: nil))
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.inventory.finds")
                Button("Refresh") { Task { await refresh() } }
                    .buttonStyle(WatchWorkoutButtonStyle())
            }
            .scrollDisabled(drag != nil)
            .task(id: model.requestIdentity) { await refresh() }
            .accessibilityIdentifier("watch.inventory")
        }
        .onChange(of: fingerIsDown) { _, down in if !down { cancelDrag() } }
        .onChange(of: scope) { _, _ in cancelMove(); selectedItem = nil }
        .onChange(of: availableIDs) { _, _ in cancelMove() }
        .onChange(of: settings.inventoryArrangementRevision) { _, _ in cancelMove() }
        .onChange(of: dynamicTypeSize) { _, _ in cancelMove() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancelMove() } }
        .onDisappear { cancelMove() }
        .navigationDestination(item: $selectedItem) { id in
            WatchEquipmentItemScreen(model: model, itemID: id, refresh: refresh)
        }
    }

    private func cell(id: String?, index: Int) -> some View {
        WatchInventoryCell(item: bagItems.first { $0.id == id },
            balance: id == InventoryArrangement.currencyID ? balance : nil,
            index: index, large: dynamicTypeSize > .xLarge,
            reserved: id.map { !availableIDs.contains($0) } ?? false,
            unownedArt: id.flatMap(WatchBagArt.entry(forUnownedBagID:)),
            stackQuantity: id.flatMap(stackQuantity(forBagID:)))
    }

    /// The Watch's own read of a canonical bag stack's held count
    /// (`WatchBagReadModel`, requested alongside equipment for the Inventory
    /// tab) — nil for any id outside that namespace, or before that read
    /// completes once.
    private func stackQuantity(forBagID id: String) -> Int? {
        BagInventoryProjection.stackItemID(fromBagID: id).flatMap(bag.quantity(for:))
    }

    @ViewBuilder private func slot(_ index: Int) -> some View {
        let id = arrangement.slots[index]
        let item = bagItems.first { $0.id == id }
        let unownedArt = id.flatMap(WatchBagArt.entry(forUnownedBagID:))
        let heldQuantity = id.flatMap(stackQuantity(forBagID:))
        // The clue scroll (and its casket) live in the bag without an owned
        // equipment record (PR #149, `it-quests-ui`), so `item` above is
        // always nil for them; `isClue` is what tells that apart from any
        // other phone-only bag entry the Watch doesn't fully model yet. Those
        // other entries (the phone's `bag:`-prefixed stacks, e.g. lamps) draw
        // through `WatchBagArt` below and, once `WatchBagReadModel` has read
        // one, carry a real count — but they are still never draggable and
        // never join `availableIDs`, since the Watch still cannot establish
        // that one is gone (only that its count changed).
        let isClue = id.map(ClueScrollBag.isClueID) ?? false
        let label = id == InventoryArrangement.currencyID ? "\(balance) Kinetics"
            : item?.item.name ?? unownedArt.map { entry in
                heldQuantity.map { "\(entry.label), \($0)" } ?? entry.label
              }
            ?? (id == nil ? "Empty" : "Item available on iPhone")
        let framed = cell(id: id, index: index)
            .opacity(drag?.id == id && id != nil ? 0.25 : 1)
            .overlay { RoundedRectangle(cornerRadius: 5).stroke(WatchMasterStyle.gold,
                lineWidth: targetedSlot == index || (id != nil && movingID == id) ? 2 : 0)
                .allowsHitTesting(false) }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: WatchInventorySlotFrames.self,
                        value: [index: proxy.frame(in: .named("watch.inventory.grid"))])
                }
            }
        if isClue && movingID == nil {
            // Not draggable yet (it never joins `availableIDs` above). With
            // no move pending, the slot opens Challenges, which
            // already has the scroll's full detail, instead of the dead tap
            // a plain "reserved" slot would give it. Gating the
            // `NavigationLink` on `movingID == nil` (rather than a gesture
            // mask on top of it) means no Button sits in the view tree at
            // all while a move is pending, so there is nothing for a
            // pending tap to race against.
            NavigationLink(value: WatchOutcomeDestination.tab(.quests)) { framed }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Slot \(index + 1), \(label)")
                .accessibilityHint("Open Challenges")
                .accessibilityIdentifier("watch.inventory.slot.\(index)")
        } else if isClue {
            // A move is pending: place the moved item here, the same swap
            // every other slot allows (`InventoryArrangement.move` doesn't
            // care what was there before). This is the same tap-to-place
            // path the non-clue branch below uses, so the placement is
            // certain rather than resting on gesture-vs-button precedence.
            framed
                .contentShape(Rectangle())
                .onTapGesture {
                    if let movingID { move(movingID, to: index); self.movingID = nil }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Slot \(index + 1), \(label)")
                .accessibilityHint("Tap to place selected item")
                .accessibilityIdentifier("watch.inventory.slot.\(index)")
                .accessibilityAction(named: "Place selected item here") {
                    if let movingID { move(movingID, to: index); self.movingID = nil }
                }
        } else {
            let content = framed
                .contentShape(Rectangle())
                .onTapGesture {
                    if let movingID { move(movingID, to: index); self.movingID = nil }
                    else { selectedItem = item?.id }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Slot \(index + 1), \(label)")
                .accessibilityHint(movingID == nil ? "Drag to arrange" : "Tap to place selected item")
                .accessibilityIdentifier("watch.inventory.slot.\(index)")
                .accessibilityAction(named: "Place selected item here") {
                    if let movingID { move(movingID, to: index); self.movingID = nil }
                }
            if let id, availableIDs.contains(id) {
                content.highPriorityGesture(
                    DragGesture(minimumDistance: 4, coordinateSpace: .named("watch.inventory.grid"))
                        .updating($fingerIsDown) { _, down, _ in down = true }
                        .onChanged { value in
                            guard movingID == nil, let frame = slotFrames[index] else { return }
                            if drag == nil {
                                drag = WatchInventoryDrag(id: id, scope: scope, source: index,
                                    location: value.location, offset: CGSize(width: frame.midX - value.startLocation.x,
                                        height: frame.midY - value.startLocation.y))
                            }
                            guard drag?.scope == scope, drag?.id == id else { cancelDrag(); return }
                            drag?.location = value.location
                            targetedSlot = slotFrames.first { $0.value.contains(value.location) }?.key
                        }
                        .onEnded { value in
                            if drag?.scope == scope, drag?.id == id,
                               let destination = slotFrames.first(where: { $0.value.contains(value.location) })?.key {
                                move(id, to: destination)
                            }
                            cancelDrag()
                        },
                    including: movingID == nil ? .all : .subviews
                )
                .contextMenu {
                    Button("Move item") { cancelDrag(); movingID = id }
                    if let item { Button("Inspect item") { selectedItem = item.id } }
                }
                .accessibilityAction(named: "Pick up to move") { movingID = id }
                .accessibilityAction(named: "Cancel move") { cancelMove() }
            } else { content }
        }
    }

    private func move(_ id: String, to destination: Int) {
        guard availableIDs.contains(id), model.hasLoadedOnce, skills.kinetics != nil else { return }
        // Presentation may hide equipped items or a spent wallet. A reorder
        // must preserve those identities and every companion-only placement.
        // Legacy keys are resolved first so a persisted move can never carry
        // a duplicate (the old key alongside the discovered copy id) into
        // the shared arrangement.
        var next = settings.inventoryArrangement
        next.includeMissing(availableIDs: availableIDs, resolvingLegacyKeysAgainst: bagItems)
        guard next.move(id, to: destination) else { return }
        settings.saveInventoryArrangement(next)
    }
    private func cancelDrag() { drag = nil; targetedSlot = nil }
    private func cancelMove() { cancelDrag(); movingID = nil }
    private func columnCount(width: CGFloat) -> Int {
        dynamicTypeSize > .xLarge ? 2 : width < 185 ? 3 : 4
    }
}

private struct WatchInventoryDrag {
    let id: String
    let scope: String
    let source: Int
    var location: CGPoint
    let offset: CGSize
}

private struct WatchInventorySlotFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

/// The Watch inventory's art for a bag slot with no `OwnedEquipmentItemPayload`
/// behind it. Two kinds of id land here:
///
/// - A clue scroll or casket (PR #149, `it-quests-ui`; `ClueScrollBag.idPrefix`):
///   no server-side bag row, so no owned-item record for the Watch to read.
/// - A canonical bag stack (`BagInventoryProjection.idPrefix`) — a lamp,
///   fragment or the session table's ledger-side potion, `SessionDrops.swift`
///   — which the Watch has never read a quantity for (`WatchEquipmentScreens`
///   has no bag read at all until `WatchBagReadModel`, added alongside this).
///
/// Both used to fall through to the generic "reserved" box below (`sh-watch-
/// bag-stack-art`; the clue scroll's own version of this bug was PR #166).
/// Add the next mapped kind here, not in the "reserved" branch, or it draws
/// as an empty box again the way the clue scroll did.
enum WatchBagArt {
    struct Entry: Equatable {
        let assetName: String
        let label: String
        /// True when `assetName` is an SF Symbol (`Image(systemName:)`)
        /// rather than a catalogue asset (`Image(_:)`/`WatchMasterIcon`).
        var isSystemImage = false
    }

    static func entry(forUnownedBagID id: String) -> Entry? {
        if ClueScrollBag.isClueID(id) {
            // Both the open scroll and its unopened casket reuse the Notice
            // Board glyph on the Watch's small grid, exactly as the phone's own bag
            // reuses it for the scroll (`PhoneClueScrollArt`); the phone's
            // casket art (`LootCasketArt`, the lit casket) is iOS-only and
            // has no Watch catalogue entry yet. The label says "Clue" rather
            // than naming either state, since this id alone can't tell a still-
            // open scroll from a completed casket (the phone's kind comes from a
            // second read, `GET /drops`, that the Watch's bag doesn't have).
            return Entry(assetName: "NavQuests", label: "Clue")
        }
        // A canonical bag stack: an item with no worn slot that never earns
        // an `OwnedEquipmentItemPayload` (`SessionDropTable.default`,
        // `FragmentSets.all`) — lamps, fragments, the ledger-side potions.
        // `item.slot == nil` is what keeps this from ever matching the
        // Ironbound Barbell, the one other `ledgerSide` item, which is a
        // real weapon with its own owned-item record instead.
        guard let itemID = BagInventoryProjection.stackItemID(fromBagID: id),
              let item = ItemCatalog.item(itemID), item.ledgerSide, item.slot == nil
        else { return nil }
        switch item.kind {
        case .lamp:
            guard let grade = LampGrade(itemID: itemID) else { return nil }
            // The phone's own lamp art (`ItemArtworkAsset`, the Roadwarden
            // renders) lives in the iOS-only `Apps/iOS/RoadwardenAssets.xcassets`.
            // This compact "Icon" rendition of that same approved art — sized
            // for a small grid cell, unused anywhere before this — is copied
            // byte-for-byte into the shared, Watch-visible catalogue
            // (`Apps/Shared/SkillAssets.xcassets/Items`) rather than
            // commissioning new Watch-only art.
            return Entry(assetName: "RoadwardenLamp\(grade.rawValue.capitalized)Icon", label: item.name)
        default:
            // Fragments and the session table's ledger-side potions have no
            // dedicated art on either device yet: the phone's own `ItemArtwork`
            // falls back to this exact SF Symbol for them today
            // (`Apps/Shared/ItemArtwork.swift`), so this draws the same
            // placeholder rather than inventing new art ahead of it. It still
            // reads as occupied (a real name and, when held more than one,
            // a count) rather than the muted, non-interactive reserved box.
            return Entry(assetName: "shippingbox.fill", label: item.name, isSystemImage: true)
        }
    }
}

struct WatchInventoryCell: View {
    let item: OwnedEquipmentItemPayload?
    let balance: Int64?
    let index: Int
    let large: Bool
    var reserved = false
    var unownedArt: WatchBagArt.Entry? = nil
    /// The stack's held count, when the Watch has read one
    /// (`WatchBagReadModel`) — nil for a kind it hasn't read, exactly like a
    /// phone bag row showing no count until its quantity is known.
    var stackQuantity: Int? = nil
    private var occupied: Bool { item != nil || balance != nil || reserved || unownedArt != nil }
    var body: some View {
        ZStack {
            Color.clear
            if let balance {
                KineticsInventoryIcon(balance: balance)
            } else if let item {
                VStack(spacing: 2) {
                    ItemSlotArtwork(assetName: item.item.artworkAssetName, interpolation: .none)
                    if large { Text(item.item.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }
                }
            } else if let unownedArt {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 2) {
                        if unownedArt.isSystemImage {
                            Image(systemName: unownedArt.assetName).resizable().scaledToFit()
                                .frame(width: large ? 30 : 25, height: large ? 30 : 25)
                        } else {
                            ItemSlotArtwork(assetName: unownedArt.assetName, interpolation: .none)
                        }
                        if large { Text(unownedArt.label).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Same top-leading placement and style the Kinetics pouch
                    // already uses for its own count (`KineticsInventoryIcon`),
                    // so a bag stack's count reads as the Watch's one existing
                    // convention for "this slot holds more than one", not a new one.
                    if let stackQuantity, stackQuantity > 1 {
                        Text(InventoryQuantity.text(Int64(stackQuantity)))
                            .font(IronroadStyle.gameFont(size: 13))
                            .foregroundStyle(WatchMasterStyle.cream)
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                            .lineLimit(1).minimumScaleFactor(0.5).padding(3)
                    }
                }
            } else if reserved {
                Image(systemName: "shippingbox").foregroundStyle(WatchMasterStyle.muted)
            }
        }
        .frame(maxWidth: .infinity).frame(height: large ? 64 : 48)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 5).fill(LinearGradient(
            colors: [WatchMasterStyle.raised.opacity(occupied ? 1 : 0.5), WatchMasterStyle.panel],
            startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(
            WatchMasterStyle.bronze.opacity(occupied ? 0.8 : 0.45), lineWidth: 0.8))
        .overlay(alignment: .topLeading) {
            if !occupied {
                Text("\(index + 1)").font(.system(size: 9))
                    .foregroundStyle(WatchMasterStyle.muted.opacity(0.6)).padding(4)
            }
        }
    }
}

enum WatchEquipmentPosition: String, CaseIterable, Identifiable {
    case head, body, legs, feet, cape, hands, weapon, shield
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var asset: String { "Equipment" + title }
}

struct WatchEquipmentScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    /// The bag's worn slots (audit F34): armour, shields and bag weapons worn
    /// on iPhone, beside the legacy Barbell `model` reports.
    @ObservedObject var bag: WatchBagReadModel
    let refresh: () async -> Void
    @State private var selected: WatchEquipmentPosition = .weapon

    /// The catalogue item worn at `position`, unless the legacy Barbell
    /// holds the weapon slot.
    private func wornItem(at position: WatchEquipmentPosition) -> ItemDefinition? {
        if position == .weapon, model.state?.equippedItem(in: .weapon) != nil { return nil }
        guard let slot = WornSlot(rawValue: position.rawValue), let itemID = bag.worn[slot],
              let item = ItemCatalog.item(itemID), item.slot == slot else { return nil }
        return item
    }

    var body: some View {
        WatchMasterScreen(title: "Equipment") {
            HStack(spacing: 0) {
                rail([.head, .body, .legs, .feet])
                WatchCharacterPortrait(artwork: WatchCharacterArtwork.resolve(model.state))
                rail([.cape, .hands, .weapon, .shield])
            }
            if selected == .weapon, let item = model.state?.equippedItem(in: .weapon) {
                NavigationLink {
                    WatchEquipmentItemScreen(model: model, itemID: item.id, refresh: refresh)
                } label: {
                    WatchMasterPanel {
                        HStack(spacing: 6) {
                            WatchMasterIcon(name: item.item.artworkAssetName, size: 29)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.item.name).font(IronroadStyle.gameFont(size: 16))
                                    .foregroundStyle(WatchMasterStyle.gold)
                                Text("Weapon · equipped").font(.caption2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                }.buttonStyle(.plain)
                .accessibilityIdentifier("watch.equipment.item.\(item.id)")
            } else if let worn = wornItem(at: selected) {
                WatchMasterPanel {
                    HStack(spacing: 6) {
                        ItemArtwork(itemID: worn.id).frame(width: 29, height: 29)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(worn.name).font(IronroadStyle.gameFont(size: 16))
                                .foregroundStyle(WatchMasterStyle.gold)
                            Text("\(selected.title) · worn").font(.caption2)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("watch.equipment.worn.\(worn.id.rawValue)")
            } else {
                WatchMasterPanel {
                    Text(selected.title).font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(WatchMasterStyle.gold)
                    Text(model.hasLoadedOnce ? "Nothing equipped" : "Equipment not received")
                        .foregroundStyle(WatchMasterStyle.muted)
                }.accessibilityIdentifier("watch.equipment.selected-slot")
            }
            NavigationLink(value: WatchOutcomeDestination.tab(.inventory)) {
                WatchMasterRow(icon: "NavInventory", title: "Inventory",
                               value: "")
            }.buttonStyle(.plain)
            WatchEquipmentReadStatus(model: model)
            Button("Refresh") { Task { await refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle())
                .accessibilityIdentifier("watch.equipment.refresh")
        }
        .refreshable { await refresh() }
        .task(id: model.requestIdentity) { await refresh() }
        .accessibilityIdentifier("watch.equipment")
    }

    private func rail(_ positions: [WatchEquipmentPosition]) -> some View {
        VStack(spacing: 0) {
            ForEach(positions) { position in
                let item = position == .weapon ? model.state?.equippedItem(in: .weapon) : nil
                let worn = wornItem(at: position)
                let filled = item != nil || worn != nil
                Button { selected = position } label: {
                    Group {
                        if let worn {
                            ItemArtwork(itemID: worn.id).frame(width: 25, height: 25)
                        } else {
                            WatchMasterIcon(name: item?.item.artworkAssetName ?? position.asset, size: 25)
                        }
                    }
                        .opacity(filled ? 1 : 0.72)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 4).fill(WatchMasterStyle.panel))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(
                            selected == position || filled ? WatchMasterStyle.gold.opacity(0.7)
                                : WatchMasterStyle.bronze.opacity(0.7), lineWidth: 0.8))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(position.title), \(item?.item.name ?? worn?.name ?? "empty")")
                .accessibilityIdentifier("watch.equipment.slot.\(position.rawValue)")
            }
        }.frame(width: 36)
    }
}

/// The same observed store drives both destinations and any open item detail.
/// A navigation value is an item ID, never a retained account's item snapshot.
struct WatchEquipmentCollectionContent: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let showsWorn: Bool
    let refresh: () async -> Void
    private var visibleItems: [OwnedEquipmentItemPayload] { showsWorn ? model.equippedItems : model.items }

    var body: some View {
        WatchEquipmentReadStatus(model: model)
        if model.hasLoadedOnce {
            if visibleItems.isEmpty {
                WatchWorkoutPanel(title: showsWorn ? "NOTHING EQUIPPED" : "NO ITEMS YET", seed: 3_814) {
                    Text(showsWorn
                         ? "No equipment effects are active. Choose what to wear on iPhone."
                         : "Items you own will appear here after Ironroad records them.")
                }
                .accessibilityIdentifier(showsWorn ? "watch.equipment.empty" : "watch.inventory.empty")
            } else {
                ForEach(visibleItems) { item in
                    NavigationLink {
                        WatchEquipmentItemScreen(model: model, itemID: item.id, refresh: refresh)
                    } label: {
                        WatchWorkoutNavigationLabel(assetName: item.item.artworkAssetName,
                                                     title: item.item.name) {
                            Text(item.isEquipped ? "Equipped · Weapon" : "Owned · Not equipped")
                            Text(item.item.rarity.rawValue.capitalized)
                                .foregroundStyle(WatchWorkoutStyle.muted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch.equipment.item.\(item.id)")
                }
                Text("Change equipment in Ironroad on iPhone.")
                    .font(.footnote)
                    .foregroundStyle(WatchWorkoutStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct WatchEquipmentReadStatus: View {
    @ObservedObject var model: WatchEquipmentReadModel

    var body: some View {
        if let error = model.errorMessage {
            WatchWorkoutPanel(title: model.hasLoadedOnce ? "SAVED EQUIPMENT" : "EQUIPMENT UNAVAILABLE", seed: 3_815) {
                Text(error)
            }
        } else if !model.hasLoadedOnce {
            ProgressView("Reading equipment…")
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } else if model.isLoading {
            ProgressView("Updating equipment…").font(.footnote)
        }
        if let date = model.lastSuccessfulUpdate {
            Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch.equipment.updated")
        }
        if let error = model.cacheError {
            Text(error).font(.footnote).foregroundStyle(IronroadStyle.lagging)
        }
    }
}

struct WatchEquipmentItemScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let itemID: String
    let refresh: () async -> Void

    var body: some View {
        WatchMasterScreen(title: "Item") {
                WatchEquipmentReadStatus(model: model)
                if let item = model.item(copyID: itemID) {
                    WatchEquipmentItemFacts(item: item)
                } else if model.hasLoadedOnce {
                    WatchWorkoutPanel(title: "ITEM UNAVAILABLE", seed: 3_817) {
                        Text("This item is not in your current inventory.")
                    }
                }
                Button("Refresh") { Task { await refresh() } }
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.equipment.detail.refresh")
            }
            .navigationTitle("Item")
            .toolbar(.visible, for: .navigationBar)
            .task(id: model.requestIdentity) {
                guard !Task.isCancelled else { return }
                await refresh()
            }
            .accessibilityIdentifier("watch.equipment.detail")
    }
}

struct WatchEquipmentItemFacts: View {
    let item: OwnedEquipmentItemPayload

    var body: some View {
        VStack(spacing: 7) {
            WatchWorkoutPanel(title: item.item.name.uppercased(), seed: 3_818) {
                Image(item.item.artworkAssetName)
                    .resizable().renderingMode(.original).interpolation(.none).antialiased(false)
                    .scaledToFit().frame(maxWidth: .infinity).frame(height: 76)
                    .accessibilityHidden(true)
                Text(item.isEquipped ? "Equipped · Weapon" : "Owned · Not equipped")
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .accessibilityIdentifier("watch.equipment.detail.state")
                Text(item.item.rarity.rawValue.capitalized)
                Text(item.item.lore).foregroundStyle(WatchWorkoutStyle.muted)
            }
            WatchWorkoutPanel(title: item.isEquipped ? "ACTIVE EFFECTS" : "EFFECTS WHEN WORN", seed: 3_819) {
                ForEach(Array(item.item.xpBoosts.enumerated()), id: \.offset) { _, boost in
                    Text(WatchEquipmentPresentation.effect(boost))
                        .accessibilityIdentifier("watch.equipment.effect.\(boost.skill.rawValue)")
                }
                if item.item.xpBoosts.isEmpty { Text("No XP effects.") }
            }
            WatchWorkoutPanel(title: "ACQUIRED", seed: 3_820) {
                Text(item.acquiredAt.formatted(date: .abbreviated, time: .shortened))
                Text("Recorded with a completed workout.").foregroundStyle(WatchWorkoutStyle.muted)
            }
            Text("Change equipment in Ironroad on iPhone.")
                .font(.footnote).foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum WatchEquipmentPresentation {
    static func effect(_ boost: EquipmentXPBoost) -> String {
        let percent = (boost.multiplier - 1) * 100
        let amount = percent.formatted(.number.precision(.fractionLength(0...2)))
        return "\(percent >= 0 ? "+" : "")\(amount)% \(boost.skill.displayName) XP on \(boost.exerciseTag) exercises."
    }
}
