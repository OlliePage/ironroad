import IronroadCore
import SwiftUI
import UIKit

/// What a tap on something in the inventory opens.
enum WatchInventoryOpening: Hashable {
    case equipment(String)
    case lamp(LampGrade)
    case stack(ItemID)
    case kinetics
}

struct WatchInventoryScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var bag: WatchBagReadModel
    let gear: WatchGearStore
    @ObservedObject var lampRitual: WatchLampRitualStore
    let refresh: () async -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var slotFrames: [Int: CGRect] = [:]
    @State private var drag: WatchInventoryDrag?
    @GestureState private var fingerIsDown = false
    @State private var targetedSlot: Int?
    @State private var opened: WatchInventoryOpening?
    @State private var movingID: String?

    /// Below nothing while the purse is short.
    private var balance: Int64 { skills.kinetics?.standing ?? 0 }
    private var bagItems: [OwnedEquipmentItemPayload] { model.items.filter { !$0.isEquipped } }
    private var availableIDs: [String] {
        (balance != 0 ? [InventoryArrangement.currencyID] : []) + bagItems.map { $0.id }
    }
    private var stackIDs: [String] { bag.stacks.map { BagInventoryProjection.Row.id(for: $0.itemID) } }
    /// Everything this Watch knows to be held, in the order in which the iPhone's Inventory hands out
    /// spaces, so that nothing moves when the iPhone next saves its own.
    private var heldIDs: [String] { availableIDs + stackIDs }
    private var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }
    private var arrangement: InventoryArrangement {
        var result = settings.inventoryArrangement
        // Add discoveries before hiding known absent items so the displayed
        // positions are exactly those a move will use in canonical storage.
        // Legacy keys are resolved first so a pre-repeat-drops save doesn't
        // show the same item twice (its old key plus the discovered copy id).
        if model.hasLoadedOnce, skills.kinetics != nil {
            result.includeMissing(availableIDs: heldIDs, resolvingLegacyKeysAgainst: bagItems)
        }
        var hidden = Set(model.items.filter(\.isEquipped).map { $0.id })
        if let wallet = skills.kinetics, wallet.standing == 0 {
            hidden.insert(InventoryArrangement.currencyID)
        }
        // The bag's answer names every stack that is held and not worn. The iPhone
        // clears the space of one that is gone only when its own Inventory is opened.
        // An answer from before its last layout came knows nothing of what is new there.
        if bag.hasAnswered(since: settings.inventoryCompanionAcceptedAt ?? .distantPast) {
            let held = Set(stackIDs)
            hidden.formUnion(result.slots.compactMap { $0 }.filter {
                BagInventoryProjection.stackItemID(fromBagID: $0) != nil && !held.contains($0)
            })
        }
        return result.projected(hidingIDs: hidden)
    }
    /// What each space holds, in the order they are drawn.
    var slots: [String?] { arrangement.slots }
    /// Held, but with no space. The saved order decides who has one, so this is
    /// the newest find as a rule, not the last by id. A clue scroll is never
    /// here: the Watch learns of those from the saved order alone.
    var overflow: [String] {
        guard model.hasLoadedOnce, skills.kinetics != nil else { return [] }
        let placed = Set(slots.compactMap { $0 })
        return heldIDs.filter { !placed.contains($0) }
    }

    /// The way back to a rub the player has not heard the end of. Not by its space:
    /// it may have been the last lamp, and since the Watch sends its own rubs no
    /// other device knows of this one.
    var lampResult: WatchInventoryOpening? { lampRitual.unread.map { .lamp($0.grade) } }
    var lampResultTitle: String {
        if lampRitual.isChecking { return LampRitualCopy.checking }
        return lampRitual.status == .sending ? LampRitualCopy.rubbing : LampRitualCopy.checkResult
    }

    /// What to say about the reads behind the page: nothing once all are in. The
    /// coins come with the skills, and the spaces wait for them.
    var readNote: String? {
        if let failure = model.failure ?? bag.failure { return failure.message }
        if skills.kinetics == nil, let message = skills.errorMessage { return message }
        return model.hasLoadedOnce && bag.hasLoadedOnce && skills.kinetics != nil ? nil : "Reading inventory…"
    }

    var body: some View {
        GeometryReader { proxy in
            WatchMasterScreen(title: "Inventory") {
                HStack {
                    Text("Inventory").font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(WatchMasterStyle.gold)
                    Spacer()
                    Text("\(slots.compactMap { $0 }.count) / 28")
                        .foregroundStyle(WatchMasterStyle.muted)
                }
                if let readNote {
                    Text(readNote).ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("watch.inventory.read-note")
                }
                if let lampResult, let rub = lampRitual.unread {
                    Button { opened = lampResult } label: {
                        WatchMasterRow(icon: WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: rub.grade.itemID))?
                                            .assetName ?? "NavInventory",
                                       title: lampResultTitle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch.inventory.lamp-result")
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
                            .allowsHitTesting(false)
                    }
                }
                if !overflow.isEmpty {
                    Text("More items (\(overflow.count))").foregroundStyle(WatchMasterStyle.gold)
                        .accessibilityIdentifier("watch.inventory.overflow")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4),
                                              count: columnCount(width: proxy.size.width)), spacing: 4) {
                        ForEach(Array(overflow.enumerated()), id: \.element) { index, id in
                            cell(id: id, index: InventoryArrangement.capacity + index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard movingID == nil else { return }
                                    opened = opening(for: id)
                                }
                                .accessibilityIdentifier("watch.inventory.overflow.\(index)")
                        }
                    }
                }
                Text("Drag items to arrange. Hold an item for Move item, then scroll to any slot.")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
                NavigationLink(value: WatchOutcomeDestination.tab(.wornEquipment)) {
                    WatchMasterRow(icon: "NavEquipment", title: "Equipment")
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("watch.inventory.equipment")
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
        .onChange(of: scope) { _, _ in
            cancelMove()
            // The lamp ritual handles a change of connection itself.
            if case .lamp = opened {} else { opened = nil }
        }
        .onChange(of: availableIDs) { _, _ in cancelMove() }
        .onChange(of: bag.stacks) { _, _ in
            // A lamp tapped before its count was in opened as any stack does. Now it can be rubbed.
            if case .stack(let itemID)? = opened { opened = opening(for: BagInventoryProjection.Row.id(for: itemID)) }
        }
        .onChange(of: settings.inventoryArrangementRevision) { _, _ in cancelMove() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancelMove() } }
        .onDisappear { cancelMove() }
        .navigationDestination(item: $opened) { opening in
            switch opening {
            case .equipment(let id): WatchEquipmentItemScreen(model: model, itemID: id, gear: gear, refresh: refresh)
            case .lamp(let grade): WatchLampRitualScreen(grade: grade, skills: skills, bag: bag, store: lampRitual, refresh: refresh)
            case .stack(let itemID): WatchBagItemScreen(bag: bag, itemID: itemID, gear: gear, refresh: refresh)
            case .kinetics: WatchJourneyScreen(skills: skills)
            }
        }
    }

    private func cell(id: String?, index: Int) -> some View {
        WatchInventoryCell(item: bagItems.first { $0.id == id },
            balance: id == InventoryArrangement.currencyID ? balance : nil,
            index: index,
            reserved: id.map { !availableIDs.contains($0) } ?? false,
            unownedArt: id.flatMap(WatchBagArt.entry(forUnownedBagID:)),
            stackQuantity: id.flatMap(stackQuantity(forBagID:)),
            left: id.flatMap(gearLeft(forBagID:)))
    }

    /// What a tap on `id` opens. Nil for an empty space, for equipment the
    /// Watch has not read, and for a clue scroll, which has its own link.
    func opening(for id: String?) -> WatchInventoryOpening? {
        guard let id else { return nil }
        if id == InventoryArrangement.currencyID { return .kinetics }
        if let grade = lampGrade(forBagID: id) { return .lamp(grade) }
        if let itemID = BagInventoryProjection.stackItemID(fromBagID: id) { return .stack(itemID) }
        return bagItems.contains { $0.id == id } ? .equipment(id) : nil
    }

    /// A held lamp stack opens the lamp ritual; an empty or unread stack has nothing to rub.
    private func lampGrade(forBagID id: String?) -> LampGrade? {
        guard let id, let itemID = BagInventoryProjection.stackItemID(fromBagID: id),
              (bag.quantity(for: itemID) ?? 0) > 0 else { return nil }
        return LampGrade(itemID: itemID)
    }

    /// The Watch's own read of a canonical bag stack's held count
    /// (`WatchBagReadModel`, requested alongside equipment for the Inventory
    /// tab) — nil for any id outside that namespace, or before that read
    /// completes once.
    private func stackQuantity(forBagID id: String) -> Int? {
        BagInventoryProjection.stackItemID(fromBagID: id).flatMap(bag.quantity(for:))
    }

    private func gearLeft(forBagID id: String) -> Int? {
        let itemID = bagItems.first { $0.id == id }.map { ItemID(rawValue: $0.item.id.rawValue) }
            ?? BagInventoryProjection.stackItemID(fromBagID: id)
        return itemID.flatMap(bag.gearLeft)
    }

    @ViewBuilder private func slot(_ index: Int) -> some View {
        let id = slots[index]
        // The clue scroll (and its casket) live in the bag without an owned
        // equipment record (PR #149, `it-quests-ui`); `isClue` is what tells
        // that apart from any other bag entry the Watch has no record for. Those
        // other entries (the phone's `bag:`-prefixed stacks, e.g. lamps) draw
        // through `WatchBagArt` below and, once `WatchBagReadModel` has read
        // one, carry a real count, take the next free space and leave when they
        // are gone — but they are still never draggable and never join
        // `availableIDs`.
        let isClue = id.map(ClueScrollBag.isClueID) ?? false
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
                .accessibilityIdentifier("watch.inventory.slot.\(index)")
        } else {
            let content = framed
                .contentShape(Rectangle())
                .onTapGesture {
                    if let movingID { move(movingID, to: index); self.movingID = nil }
                    else { opened = opening(for: id) }
                }
                .accessibilityIdentifier("watch.inventory.slot.\(index)")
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
                    if let opening = opening(for: id) { Button("Inspect item") { opened = opening } }
                }
            } else { content }
        }
    }

    func move(_ id: String, to destination: Int) {
        guard availableIDs.contains(id), model.hasLoadedOnce, skills.kinetics != nil else { return }
        // Presentation may hide equipped items or a spent wallet. A reorder
        // must preserve those identities and every companion-only placement.
        // Legacy keys are resolved first so a persisted move can never carry
        // a duplicate (the old key alongside the discovered copy id) into
        // the shared arrangement.
        var next = settings.inventoryArrangement
        next.includeMissing(availableIDs: heldIDs, resolvingLegacyKeysAgainst: bagItems)
        guard next.move(id, to: destination) else { return }
        settings.saveInventoryArrangement(next)
    }
    private func cancelDrag() { drag = nil; targetedSlot = nil }
    private func cancelMove() { cancelDrag(); movingID = nil }
    private func columnCount(width: CGFloat) -> Int {
        width < 185 ? 3 : 4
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
/// - A canonical bag stack (`BagInventoryProjection.idPrefix`): a lamp, a
///   potion, a fragment, or a weapon or cosmetic out of a loot box. Its count
///   comes from `WatchBagReadModel`.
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

    /// A bag item's own picture, for an item this build may not know.
    static func entry(for itemID: ItemID) -> Entry {
        entry(forUnownedBagID: BagInventoryProjection.Row.id(for: itemID))
            ?? Entry(assetName: "shippingbox.fill", label: itemID.rawValue, isSystemImage: true)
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
        // A canonical bag stack: anything in the catalogue but the Ironbound
        // Barbell, which always has its own owned-item record instead.
        guard let itemID = BagInventoryProjection.stackItemID(fromBagID: id),
              itemID.rawValue != EquipmentItemID.ironboundBarbell.rawValue,
              let item = ItemCatalog.item(itemID)
        else { return nil }
        if let grade = LampGrade(itemID: itemID) {
            // The phone's own lamp art (`ItemArtworkAsset`, the Roadwarden
            // renders) lives in the iOS-only `app/sources/iOS/RoadwardenAssets.xcassets`.
            // This compact "Icon" rendition of that same approved art — sized
            // for a small grid cell, unused anywhere before this — is copied
            // byte-for-byte into the shared, Watch-visible catalogue
            // (`app/sources/Shared/SkillAssets.xcassets/Items`) rather than
            // commissioning new Watch-only art.
            return Entry(assetName: "RoadwardenLamp\(grade.rawValue.capitalized)Icon", label: item.name)
        }
        // The boots' own picture is iOS-only as well, and shared the same way.
        if itemID == "roadwarden_boots" { return Entry(assetName: "RoadwardenBootsIcon", label: item.name) }
        if let name = ItemArtworkAsset.name(for: itemID, imageExists: { UIImage(named: $0) != nil }) {
            return Entry(assetName: name, label: item.name)
        }
        // Not in the shared catalogue. The phone's own `ItemArtwork` fallback
        // still reads as something held, with its count, which the muted
        // "reserved" box does not.
        return Entry(assetName: "shippingbox.fill", label: item.name, isSystemImage: true)
    }
}

/// Trimmed to the item and fitted to whatever frame it is given.
struct WatchBagItemArt: View {
    let entry: WatchBagArt.Entry
    var body: some View {
        if entry.isSystemImage {
            Image(systemName: entry.assetName).resizable().scaledToFit().scaleEffect(0.55)
        } else {
            ItemSlotArtwork(assetName: entry.assetName)
        }
    }
}

struct WatchInventoryCell: View {
    let item: OwnedEquipmentItemPayload?
    let balance: Int64?
    let index: Int
    var reserved = false
    var unownedArt: WatchBagArt.Entry? = nil
    /// The stack's held count, when the Watch has read one
    /// (`WatchBagReadModel`) — nil for a kind it hasn't read, exactly like a
    /// phone bag row showing no count until its quantity is known.
    var stackQuantity: Int? = nil
    /// What a piece of gear has left.
    var left: Int? = nil
    private var occupied: Bool { item != nil || balance != nil || reserved || unownedArt != nil }
    var body: some View {
        ZStack {
            Color.clear
            if let balance {
                KineticsInventoryIcon(balance: balance, countFontSize: InventoryBadgeLayout.watchCountFontSize)
            } else if let item {
                VStack(spacing: 2) {
                    ItemSlotArtwork(assetName: item.item.assetName)
                        .gearLeft(left, size: 13)
                }
            } else if let unownedArt {
                ZStack(alignment: .topLeading) {
                    WatchBagItemArt(entry: unownedArt)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .gearLeft(left, size: 13)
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
        .frame(maxWidth: .infinity).frame(height: 48)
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

struct WatchEquipmentScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    @ObservedObject var bag: WatchBagReadModel
    let gear: WatchGearStore
    let refresh: () async -> Void
    @State private var selected: WornSlot = .weapon

    /// The bag knows every slot but the Barbell's, and the status below is the
    /// Barbell's alone. Nil when that says the same already.
    var bagNote: String? { model.failure == nil ? bag.failure?.message : nil }

    var body: some View {
        WatchMasterScreen(title: "Equipment") {
            WatchWornPieces(model: model, bag: bag, gear: gear, selected: $selected, refresh: refresh)
            NavigationLink(value: WatchOutcomeDestination.tab(.inventory)) {
                WatchMasterRow(icon: "NavInventory", title: "Inventory",
                               value: "")
            }.buttonStyle(.plain)
            WatchEquipmentReadStatus(model: model)
            if let bagNote { Text(bagNote).ironroadText(.body, size: 13).fixedSize(horizontal: false, vertical: true) }
            Button("Refresh") { Task { await refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle())
                .accessibilityIdentifier("watch.equipment.refresh")
        }
        .refreshable { await refresh() }
        .task(id: model.requestIdentity) { await refresh() }
        .accessibilityIdentifier("watch.equipment")
    }
}

/// The character between its slots, and what the chosen slot holds.
struct WatchWornPieces: View {
    @ObservedObject var model: WatchEquipmentReadModel
    @ObservedObject var bag: WatchBagReadModel
    let gear: WatchGearStore
    @Binding var selected: WornSlot
    let refresh: () async -> Void
    /// Kept here and not by the row, which goes when its piece is taken off.
    @State private var opened: WatchGearStore.Piece?

    private static let leftRail: [WornSlot] = [.head, .body, .legs, .feet]
    private static let rightRail: [WornSlot] = [.cape, .hands, .weapon, .shield]

    /// Everything worn, from the two reads that each know part of it.
    var loadout: WornLoadout { WornLoadout(equipment: model.state, bagWorn: bag.worn) }
    /// Worn in a slot the rails have no space for, such as a ring.
    var besideTheRails: [WornSlot] {
        let worn = loadout.bySlot
        return WornSlot.allCases.filter { worn[$0] != nil && !(Self.leftRail + Self.rightRail).contains($0) }
    }
    /// Until both reads have come in, a slot with nothing in it may not be empty.
    var knowsEverySlot: Bool { model.hasLoadedOnce && bag.hasLoadedOnce }
    /// The mace is only drawn while the Barbell is the weapon beside it.
    var portrait: WatchCharacterArtwork? {
        let artwork = WatchCharacterArtwork.resolve(model.state)
        return artwork == .ironbound && !loadout.wieldsIronboundBarbell ? .unarmed : artwork
    }

    var body: some View {
        let worn = loadout.bySlot
        HStack(spacing: 0) {
            rail(Self.leftRail, worn: worn)
            WatchCharacterPortrait(artwork: portrait, worn: worn.mapValues(\.itemID))
            rail(Self.rightRail, worn: worn)
        }
        .navigationDestination(item: $opened) { piece in
            switch piece {
            case .barbell(let copyID): WatchEquipmentItemScreen(model: model, itemID: copyID, gear: gear, refresh: refresh)
            case .bag(let itemID): WatchBagItemScreen(bag: bag, itemID: itemID, gear: gear, refresh: refresh)
            }
        }
        if let occupant = worn[selected] {
            row(occupant, in: selected)
        } else {
            WatchMasterPanel {
                IronroadStyle.numberText(selected.rawValue.capitalized, size: 17)
                    .foregroundStyle(WatchMasterStyle.gold)
                Text(knowsEverySlot ? "Nothing equipped" : "Equipment not received")
                    .foregroundStyle(WatchMasterStyle.muted)
            }.accessibilityIdentifier("watch.equipment.selected-slot")
        }
        if !besideTheRails.isEmpty {
            Text("Also worn").ironroadText(.body).foregroundStyle(WatchMasterStyle.gold)
            ForEach(besideTheRails, id: \.self) { slot in
                if let occupant = worn[slot] { row(occupant, in: slot) }
            }
        }
    }

    private func row(_ occupant: WornLoadout.Occupant, in slot: WornSlot) -> some View {
        Button { opened = occupant.piece } label: {
            WatchMasterPanel {
                HStack(spacing: 6) {
                    art(occupant, size: 29)
                    VStack(alignment: .leading, spacing: 3) {
                        IronroadStyle.numberText(bag.gearLeft(occupant.itemID).map { GearWearCopy.named(occupant.name, left: $0) }
                                                 ?? occupant.name, size: 16)
                            .foregroundStyle(WatchMasterStyle.gold)
                        Text("\(slot.rawValue.capitalized) · equipped").ironroadText(.body, size: 13)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2)
                }
            }
        }.buttonStyle(.plain)
        .accessibilityIdentifier("watch.equipment.worn.\(slot.rawValue)")
    }

    private func rail(_ slots: [WornSlot], worn: [WornSlot: WornLoadout.Occupant]) -> some View {
        VStack(spacing: 0) {
            ForEach(slots, id: \.self) { slot in
                let occupant = worn[slot]
                Button { selected = slot } label: {
                    Group {
                        if let occupant { art(occupant, size: 25).gearLeft(bag.gearLeft(occupant.itemID), size: 11) }
                        else { WatchMasterIcon(name: "Equipment" + slot.rawValue.capitalized, size: 25).opacity(0.72) }
                    }
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 4).fill(WatchMasterStyle.panel))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(
                        selected == slot || occupant != nil ? WatchMasterStyle.gold.opacity(0.7)
                            : WatchMasterStyle.bronze.opacity(0.7), lineWidth: 0.8))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.equipment.slot.\(slot.rawValue)")
            }
        }.frame(width: 36)
    }

    /// `size` is what shows; the bag's art keeps an inset of its own around it.
    @ViewBuilder private func art(_ occupant: WornLoadout.Occupant, size: CGFloat) -> some View {
        switch occupant {
        case .barbell(let owned): WatchMasterIcon(name: owned.item.assetName, size: size)
        case .bagItem(let itemID):
            let side = size / (1 - 2 * ItemSlotArtwork.insetFraction)
            WatchBagItemArt(entry: WatchBagArt.entry(for: itemID)).frame(width: side, height: side)
        }
    }
}

private extension WornLoadout.Occupant {
    var name: String {
        switch self {
        case .barbell(let owned): owned.item.name
        case .bagItem(let itemID): ItemCatalog.name(of: itemID)
        }
    }
    var piece: WatchGearStore.Piece {
        switch self {
        case .barbell(let owned): .barbell(copyID: owned.id)
        case .bagItem(let itemID): .bag(itemID)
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
    let gear: WatchGearStore
    let refresh: () async -> Void

    var body: some View {
        WatchMasterScreen(title: "Item") {
                WatchEquipmentReadStatus(model: model)
                if let item = model.item(copyID: itemID) {
                    WatchEquipmentItemFacts(item: item, gear: gear)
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
            .onDisappear { gear.forget(.barbell(copyID: itemID)) }
            .accessibilityIdentifier("watch.equipment.detail")
    }
}

struct WatchEquipmentItemFacts: View {
    let item: OwnedEquipmentItemPayload
    var gear: WatchGearStore?

    var body: some View {
        let left = gear?.left(for: .barbell(copyID: item.id))
        VStack(spacing: 7) {
            WatchWorkoutPanel(title: (left.map { GearWearCopy.named(item.item.name, left: $0) } ?? item.item.name).uppercased(), seed: 3_818) {
                Image(ironroad: item.item.assetName)
                    .resizable().renderingMode(.original).interpolation(.none).antialiased(false)
                    .scaledToFit().gearLeft(left, size: 0).frame(maxWidth: .infinity).frame(height: 76)
                Text(item.isEquipped ? "Equipped · Weapon" : "Owned · Not equipped")
                    .ironroadText(.body, size: 13).foregroundStyle(WatchWorkoutStyle.gold)
                    .accessibilityIdentifier("watch.equipment.detail.state")
                Text(item.item.rarity.rawValue.capitalized).ironroadText(.body, size: 13)
                Text(item.item.lore).ironroadText(.body, size: 13).foregroundStyle(WatchWorkoutStyle.muted)
            }
            if let gear { WatchGearButton(gear: gear, piece: .barbell(copyID: item.id)) }
            WatchWorkoutPanel(title: item.isEquipped ? "ACTIVE EFFECTS" : "EFFECTS WHEN WORN", seed: 3_819) {
                ForEach(EquipmentBoostSummary.rows(equippedItems: [item.item]), id: \.text) { boost in
                    IronroadStyle.numberText(boost.text, size: 13)
                }
                if item.item.xpBoosts.isEmpty { Text("No XP effects.").ironroadText(.body, size: 13) }
            }
            WatchWorkoutPanel(title: "ACQUIRED", seed: 3_820) {
                Text(item.acquiredAt.formatted(date: .abbreviated, time: .shortened)).ironroadText(.body, size: 13)
                Text("Recorded with a completed workout.").ironroadText(.body, size: 13)
                    .foregroundStyle(WatchWorkoutStyle.muted)
            }
        }
    }
}

/// Something from the bag, spare or worn.
struct WatchBagItemScreen: View {
    @ObservedObject var bag: WatchBagReadModel
    let itemID: ItemID
    @ObservedObject var gear: WatchGearStore
    let refresh: () async -> Void
    @State private var openedAt = Date()

    var body: some View {
        let spare = bag.quantity(for: itemID) ?? 0
        let isWorn = bag.worn.values.contains(itemID)
        let isHeld = spare > 0 || isWorn
        let isAnswered = bag.hasAnswered(since: openedAt)
        WatchMasterScreen(title: "Item") {
            if isHeld {
                WatchBagItemFacts(itemID: itemID, spare: spare, isWorn: isWorn,
                                  outfitsCount: bag.outfitsCount, mixingAvailable: bag.mixingAvailable, gear: gear)
            } else if let note = gear.note(for: .bag(itemID)) {
                WatchGearLastOne(itemID: itemID, note: note)
            } else if isAnswered {
                WatchWorkoutPanel(title: "ITEM UNAVAILABLE", seed: 3_817) {
                    Text("This item is not in your current inventory.").ironroadText(.body, size: 13)
                }
            }
            if let failure = bag.failure {
                Text(failure.message).ironroadText(.body, size: 13)
            } else if !isHeld, !isAnswered {
                ProgressView("Reading inventory…").ironroadText(.body, size: 13).frame(maxWidth: .infinity)
            }
            Button("Refresh") { Task { await refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle())
        }
        .task(id: bag.requestIdentity) { await refresh() }
        .onDisappear { gear.forget(.bag(itemID)) }
        .accessibilityIdentifier("watch.bag-item")
    }
}

struct WatchBagItemFacts: View {
    let itemID: ItemID
    /// Held and not worn.
    let spare: Int
    let isWorn: Bool
    var outfitsCount = false
    var mixingAvailable = false
    var gear: WatchGearStore?

    var holdingText: String {
        guard isWorn else { return "\(spare.formatted()) in inventory" }
        return spare == 0 ? "Equipped" : "Equipped · \(spare.formatted()) more in inventory"
    }
    /// The item's own words. One without any gets the line that every such item
    /// shares, which says it is in the inventory: not so for one that is only worn.
    var examine: String? {
        let text = ItemExamine.text(for: itemID)
        return spare > 0 || text != ItemExamine.text(for: "") ? text : nil
    }
    /// What wearing it does and asks for. Food, lamps and the rest have none.
    var facts: [String] {
        guard let item = ItemCatalog.item(itemID), item.slot != nil else { return [] }
        let smithGear = gear?.smithPiece(itemID)
        return EquipmentBoostSummary.facts(item, liftingXPMultiplier: outfitsCount
                                           ? OutfitLadder.live.multiplier(for: itemID, smithGear: smithGear) : nil,
                                           skillGear: outfitsCount ? .live : nil, smithGear: smithGear)
    }
    /// What drinking it does.
    var drink: String? { mixingAvailable ? ItemDrinking.fact(for: itemID) : nil }

    var body: some View {
        let left = gear?.left(for: .bag(itemID)), name = ItemCatalog.name(of: itemID)
        VStack(spacing: 7) {
            WatchWorkoutPanel(title: (left.map { GearWearCopy.named(name, left: $0) } ?? name).uppercased(), seed: 3_821) {
                WatchBagItemArt(entry: WatchBagArt.entry(for: itemID))
                    .gearLeft(left, size: 0)
                    .frame(maxWidth: .infinity).frame(height: 76)
                IronroadStyle.numberText(holdingText, size: 13).foregroundStyle(WatchWorkoutStyle.gold)
                    .accessibilityIdentifier("watch.bag-item.state")
                if let examine { Text(examine).ironroadText(.body, size: 13).foregroundStyle(WatchWorkoutStyle.muted) }
            }
            if let gear { WatchGearButton(gear: gear, piece: .bag(itemID)) }
            if !facts.isEmpty {
                WatchWorkoutPanel(title: "WHEN WORN", seed: 3_822) {
                    ForEach(facts, id: \.self) { Text($0).ironroadText(.body, size: 13) }
                }
            }
            if let drink {
                WatchWorkoutPanel(title: "WHEN DRUNK", seed: 3_823) { Text(drink).ironroadText(.body, size: 13) }
            }
        }
    }
}
