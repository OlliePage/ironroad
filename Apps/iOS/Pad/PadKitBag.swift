import IronroadCore
import SwiftUI
import UIKit

/// The bag's twenty-eight places, four across and seven down as on every other
/// device. The one chosen is joined to the pane it opened where they touch.
struct PadKitBag<Drag: Gesture>: View {
    let bag: InventoryBag
    let layout: KitPageLayout
    let arrangement: InventoryArrangement
    let lift: PadKitLift?
    let tap: (Int) -> Void
    let openMenu: (Int) -> Void
    let drag: (Int, String) -> Drag

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<InventoryArrangement.capacity, id: \.self) { index in
                slot(index).placed(layout.slotFrame(index))
            }
        }
        .containerIdentifier("phone.inventory.grid")
    }

    private var place: KitPlace { bag.place }

    /// The one thing that is open beside the bag.
    private var chosenID: String? {
        if let chest = place.casket?.chest.reveal {
            return bag.clueScrolls.bag.entries.first { $0.kind == .casket(workoutID: chest.dropID) }?.id
        }
        guard !place.showsOverflow, !place.showsLampRecovery, case .held(let id)? = place.choice else { return nil }
        return id
    }

    @ViewBuilder
    private func slot(_ index: Int) -> some View {
        let id = arrangement.slots[index]
        let cell = cell(index, id: id)
        if let id {
            // A drag that has not moved yet must not hold back the long press.
            cell.highPriorityGesture(drag(index, id))
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.45, maximumDistance: 4).onEnded { _ in openMenu(index) })
        } else {
            cell
        }
    }

    private func cell(_ index: Int, id: String?) -> some View {
        let isChosen = id != nil && id == chosenID
        let isMixSource = place.mixingFrom != nil && bag.stack(id)?.itemID == place.mixingFrom
        let isTarget = lift?.target == .bag(index)
        let isAway = id != nil && (lift?.id == id || place.pending?.id == id)
        // A pouch opens the stall while there is one, and an empty place only answers a mix.
        let answers = id != nil && (id != InventoryArrangement.currencyID || bag.stallIsReachable || place.mixingFrom != nil)
        return ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(isChosen || isMixSource ? Color(red: 0.141, green: 0.161, blue: 0.122) : .clear)
            InventoryBagArt(bag: bag, id: id, countSize: layout.cell >= 90 ? 17 : 14)
                .opacity(isAway ? 0.2 : 1)
                .accessibilityIdentifier("phone.inventory.slot.\(index).content.\(bag.contentTag(for: id))")
        }
        .frame(width: layout.cell, height: layout.cell)
        .modifier(PhonePanelCell())
        .padChosen(isChosen || isMixSource, joins: isChosen ? edge(index) : nil, cornerRadius: 6)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(IronroadStyle.figure, lineWidth: isTarget ? 2 : 0).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .modifier(PadKitSlotHover(isOn: answers))
        .onTapGesture { tap(index) }
        .gesture(PadKitSecondaryClick { openMenu(index) })
        .containerIdentifier("phone.inventory.slot.\(index)")
    }

    private func edge(_ index: Int) -> Edge? {
        switch layout.join(index) {
        case .trailing: .trailing
        case .bottom: .bottom
        case nil: nil
        }
    }
}

private struct PadKitSlotHover: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View {
        content.contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 6)).hoverEffect(.highlight, isEnabled: isOn)
    }
}

/// The second button of a mouse or trackpad, which opens the same menu as a long press.
private struct PadKitSecondaryClick: UIGestureRecognizerRepresentable {
    let action: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.buttonMaskRequired = .secondary
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { action() }
    }
}

// MARK: The foot

/// The links that appear only when there is something to finish, or more held than there are places for.
enum PadKitLink: Hashable {
    case mix, lamp, more

    /// Room for "28 OF 28 SLOTS USED" and a gap.
    static let countWidth: CGFloat = 166

    /// Wide enough for the words and the box round them.
    var width: CGFloat {
        switch self {
        case .mix: 200
        case .lamp: 248
        case .more: 140
        }
    }
}

/// What the bag has to say: the last result or the ingredient being asked for, how full it is, and its links.
struct PadKitFoot: View {
    let bag: InventoryBag
    let layout: KitPageLayout
    let arrangement: InventoryArrangement
    let links: [PadKitLink]
    let sharesCount: Bool
    /// A chest or a lamp has its answer on the way, and is not to be put aside.
    let stageIsBusy: Bool

    private var place: KitPlace { bag.place }

    var body: some View {
        ZStack(alignment: .topLeading) {
            strip.placed(layout.strip)
            count.placed(layout.count)
            if layout.isThreeAcross {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(sharesCount ? links.dropLast() : links, id: \.self) { link($0).frame(height: KitPageLayout.stripHeight) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .placed(layout.links)
            } else {
                HStack(spacing: PadPanes.gap) { ForEach(links, id: \.self, content: link) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .placed(layout.links)
            }
        }
    }

    @ViewBuilder
    private var strip: some View {
        if let first = place.mixingFrom {
            HStack(spacing: 10) {
                words(InventoryCopy.mixing(first)).accessibilityIdentifier("phone.inventory.mix.selection")
                Spacer(minLength: 4)
                Button { place.mixingFrom = nil } label: {
                    Text("Cancel").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 10).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padHover()
                .accessibilityIdentifier("phone.inventory.mix.cancel")
            }
        } else if let notice = bag.footerNotice {
            words(notice)
                .accessibilityIdentifier("phone.inventory.mix.result")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func words(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 17).foregroundStyle(IronroadStyle.cream)
            .lineLimit(2).minimumScaleFactor(0.8)
    }

    private var count: some View {
        HStack(spacing: 0) {
            Text(InventoryCopy.slotsUsed(arrangement))
                .font(IronroadStyle.font(.number, size: 17)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("phone.inventory.summary")
                .frame(maxWidth: .infinity)
            if sharesCount, let last = links.last { link(last) }
        }
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.24))
        .overlay(alignment: layout.isThreeAcross ? .top : .bottom) {
            Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1)
        }
    }

    private func link(_ link: PadKitLink) -> some View {
        Button { open(link) } label: {
            IronroadStyle.numberText(title(link), size: 17)
                .foregroundStyle(link == .more ? IronroadStyle.cream : IronroadStyle.figure)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(isOpen(link) ? Color(red: 0.141, green: 0.161, blue: 0.122) : .clear,
                            in: RoundedRectangle(cornerRadius: 7))
                .padChosen(isOpen(link), joins: layout.isThreeAcross ? .trailing : .bottom,
                           gap: layout.isThreeAcross ? PadPanes.gap : PadPanes.gap + 3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padHover()
        .disabled(link == .mix && (place.mixIsUpdating || bag.wearIsUpdating))
        .accessibilityIdentifier(identifier(link))
    }

    private func title(_ link: PadKitLink) -> String {
        switch link {
        case .mix: InventoryCopy.retryMix
        case .lamp: InventoryCopy.finishLamp
        case .more: InventoryCopy.moreItems(bag.overflowCount)
        }
    }

    private func identifier(_ link: PadKitLink) -> String {
        switch link {
        case .mix: "phone.inventory.mix.retry"
        case .lamp: "phone.inventory.lamp-recovery"
        case .more: "pad.kit.more"
        }
    }

    private func isOpen(_ link: PadKitLink) -> Bool {
        switch link {
        case .mix: false
        case .lamp: place.showsLampRecovery
        case .more: place.showsOverflow && !place.showsLampRecovery
        }
    }

    private func open(_ link: PadKitLink) {
        guard !stageIsBusy else { return }
        place.menuIndex = nil
        place.pendingDrop = nil
        if link != .mix {
            place.casket = nil
            place.rubbingLamp = nil
        }
        switch link {
        case .mix: bag.finishMix(first: nil, second: nil)
        case .lamp:
            place.showsOverflow = false
            place.showsLampRecovery = true
        case .more:
            place.showsLampRecovery = false
            place.overflowChoice = nil
            place.showsOverflow = true
        }
    }
}

// MARK: The menu

/// The slot's own menu, for a long press or a second click. It keeps to the bag, so the item it is about stays in view.
struct PadKitMenu: View {
    let bag: InventoryBag
    let layout: KitPageLayout
    let arrangement: InventoryArrangement
    let examine: (String) -> Void
    private static let width: CGFloat = 228

    var body: some View {
        if let index = bag.place.menuIndex, let menu = bag.menuContent(for: arrangement.slots[index]) {
            let slot = layout.slotFrame(index)
            let room = CGSize(width: layout.bag.width, height: layout.isThreeAcross ? layout.count.maxY : layout.bag.maxY)
            let placement = PhoneBagItemMenu.placement(for: slot, in: room, rowCount: menu.rows.count, width: Self.width)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { bag.place.menuIndex = nil }
                BagItemContextMenuView(title: menu.title, rows: menu.rows,
                                       onAction: { bag.perform($0, on: arrangement.slots[index], examine: examine) },
                                       border: PadPanes.outline)
                    .placed(placement.frame)
                BagMenuPointer(edge: placement.pointerEdge, border: PadPanes.outline)
                    .placed(placement.pointer)
                    .allowsHitTesting(false)
            }
        }
    }
}
