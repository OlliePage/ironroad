import IronroadCore
import SwiftUI

/// The chosen thing: its picture, what the app says of it, and its verbs.
/// Beside the figure the picture stands above the words; under the bag it stands
/// to their left. Only the words scroll, so the verbs are always in reach.
struct PadKitItem: View {
    let bag: InventoryBag
    @ObservedObject var lampSpends: PhoneLampSpendBook
    let layout: KitPageLayout

    private var place: KitPlace { bag.place }
    private var isTall: Bool { layout.isThreeAcross }
    private static let edge: CGFloat = 14
    private static let backHeight: CGFloat = 44
    /// Where the words run on beneath the verbs, they fade out over this much.
    private static let wordsFade: CGFloat = 12
    /// What is said of a thing nobody has described: that it is in the bag, which a worn one is not.
    private static let undescribed = ItemExamine.text(for: ItemID(rawValue: ""))

    var body: some View {
        let subject = PadKitSubject(bag: bag, lampSpends: lampSpends)
        VStack(alignment: .leading, spacing: 8) {
            if place.showsOverflow, !place.showsLampRecovery {
                PhonePanelBackRow {
                    if place.overflowChoice != nil, !isList(subject) { place.overflowChoice = nil } else { place.showsOverflow = false }
                }
                .padding(.horizontal, -12)
            }
            switch subject {
            case .moreItems: PadKitMoreItems(bag: bag, clueScrolls: bag.clueScrolls)
            case .nothing: empty
            case .stack, .equipment, .clue, .lampCheck: detail(subject)
            }
        }
        .padding(Self.edge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // Under the bag the bronze pane is the item's own.
            if isTall {
                RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.141, green: 0.161, blue: 0.122))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth))
            }
        }
        .containerIdentifier("pad.kit.item")
        .placed(layout.item)
    }

    private func isList(_ subject: PadKitSubject) -> Bool {
        if case .moreItems = subject { true } else { false }
    }

    @ViewBuilder
    private var empty: some View {
        if bag.settings.configuration == nil || SkillsAPIError.isNotConfiguredMessage(bag.viewModel.errorMessage) {
            PhoneConnectPrompt()
                .frame(maxWidth: 330)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Nothing is chosen, or nothing held yet. The bag's own picture keeps the place.
            Image(ShellDestination.inventory.navigationAssetName)
                .resizable().interpolation(.none).scaledToFit()
                .frame(width: 132, height: 132)
                .saturation(0).opacity(0.2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: One thing

    private func detail(_ subject: PadKitSubject) -> some View {
        let shape = isTall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        return shape {
            if isTall, let title = title(subject) { heading(title) }
            if let art = art(subject) {
                PadKitWell(art: art)
                    .frame(width: isTall ? nil : wellSize.width, height: isTall ? wellSize.height : nil)
            }
            if case .clue(let clue) = subject {
                parchment(clue)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if !isTall, let title = title(subject) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            heading(title)
                            Spacer(minLength: 0)
                            if case .stack(let stack, nil) = subject { line(PhoneBagItemDetail.quantity(stack)) }
                        }
                    }
                    ScrollView {
                        words(subject).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentMargins(.bottom, Self.wordsFade, for: .scrollContent)
                    .scrollBounceBehavior(.always)
                    .scrollIndicators(.hidden)
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.wordsFade)
                        }
                    }
                    .refreshable { await bag.onRefresh() }
                    verbs(subject)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Where the verbs stand when the item lies under the bag, right of its picture.
    static func verbsMinX(_ layout: KitPageLayout) -> CGFloat {
        layout.item.minX + edge + wellWidth(layout) + 18
    }

    private static func wellWidth(_ layout: KitPageLayout) -> CGFloat {
        min(400, ((layout.item.width - 2 * edge) * 0.43).rounded())
    }

    /// The picture takes what the words and the verbs leave it, which on a short page is about half.
    private var wellSize: CGSize {
        let inner = layout.item.insetBy(dx: Self.edge, dy: Self.edge)
        let back = place.showsOverflow ? Self.backHeight + 8 : 0
        return CGSize(width: Self.wellWidth(layout),
                      height: min(400, max(150, ((inner.height - back) * 0.574 - 106).rounded())))
    }

    private func title(_ subject: PadKitSubject) -> String? {
        switch subject {
        case .stack(let stack, _): ItemCatalog.name(of: stack.itemID)
        case .lampCheck: InventoryCopy.interruptedLamp
        case .equipment, .clue, .moreItems, .nothing: nil
        }
    }

    private func art(_ subject: PadKitSubject) -> PadKitWell.Art? {
        switch subject {
        case .stack(let stack, _): .item(stack.itemID)
        case .equipment(let item, _): .named(item.item.assetName)
        case .clue(let clue): .clue(clue)
        case .lampCheck: lampSpends.pendingRequest.map { .item(ItemID(rawValue: $0.itemID)) } ?? checkedLamp.map(PadKitWell.Art.item)
        case .moreItems, .nothing: nil
        }
    }

    /// The lamp whose result has just been read, which is no longer pending.
    private var checkedLamp: ItemID? { lampSpends.lastOutcome?.grade?.itemID }

    private func heading(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: 24).foregroundStyle(IronroadStyle.figure)
            .lineLimit(2).minimumScaleFactor(0.8)
    }

    private func line(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.cream)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func quietLine(_ text: String) -> some View {
        IronroadStyle.numberText(text, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.muted)
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func words(_ subject: PadKitSubject) -> some View {
        switch subject {
        case .stack(let stack, let worn):
            VStack(alignment: .leading, spacing: factPadding) {
                if isTall, worn == nil { line(PhoneBagItemDetail.quantity(stack)) }
                let examined = ItemExamine.text(for: stack.itemID)
                if worn == nil || examined != Self.undescribed { quietLine(examined) }
                facts(stack.itemID)
            }
        case .equipment(let item, _):
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    IronroadStyle.numberText(item.item.name.uppercased(), size: PadPanes.Size.button)
                        .foregroundStyle(IronroadStyle.figure).lineLimit(2)
                    Spacer(minLength: 0)
                    Text(item.item.rarity.rawValue.uppercased())
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).tracking(0.7).lineLimit(1)
                        .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
                }
                ForEach(EquipmentBoostSummary.rows(equippedItems: [item.item]), id: \.text) { boost in
                    IronroadStyle.numberText(boost.text.uppercased(), size: PadPanes.Size.small)
                        .foregroundStyle(IronroadStyle.progress).lineLimit(2)
                }
                quietLine(item.item.lore)
            }
        case .lampCheck: lampWords
        case .clue, .moreItems, .nothing: EmptyView()
        }
    }

    /// Closer together under the bag with a way back above them, which leaves the least height there is.
    private var factPadding: CGFloat { !isTall && place.showsOverflow ? 7 : 12 }

    private func facts(_ itemID: ItemID) -> some View {
        let lines = PhoneBagItemDetail.facts(for: itemID, outfitsCount: bag.outfitsCount, mixingAvailable: bag.mixingAvailable)
            + [PhoneBagItemDetail.note(for: itemID)].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(lines, id: \.self) { fact in
                line(fact)
                    .padding(.vertical, factPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(height: 1) }
            }
        }
        .accessibilityIdentifier("event.bag-item.facts")
    }

    @ViewBuilder
    private var lampWords: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let request = lampSpends.pendingRequest, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) {
                IronroadStyle.numberText(PhoneLampRecoveryPanel.heading, size: PadPanes.Size.button)
                    .foregroundStyle(IronroadStyle.cream)
                line(PhoneLampRecoveryPanel.request(request, grade: grade))
                quietLine(PhoneLampRecoveryPanel.explanation)
            }
            if let message = lampSpends.resultMessage {
                line(message).accessibilityIdentifier("phone.lamp.result")
            }
            if let message = lampSpends.errorMessage {
                line(message).accessibilityIdentifier("phone.lamp.error")
            }
            if lampSpends.isSpending {
                HStack(spacing: 10) {
                    ProgressView().tint(IronroadStyle.cream)
                    quietLine(PhoneLampRecoveryPanel.checking)
                }
            }
        }
        .accessibilityIdentifier("phone.lamp.recovery")
    }

    @ViewBuilder
    private func verbs(_ subject: PadKitSubject) -> some View {
        let verbs = subject.verbs(bag)
        if !verbs.isEmpty {
            VStack(spacing: 12) {
                ForEach(verbs.indices, id: \.self) { index in
                    let verb = verbs[index]
                    Button(action: verb.act) { Text(verb.title) }
                        .buttonStyle(CelebrationButtonStyle(kind: index == 0 ? .primary : .plain))
                        .padHover(cornerRadius: 5)
                        .disabled(!verb.isEnabled)
                        .opacity(verb.isEnabled ? 1 : 0.45)
                        .accessibilityIdentifier(verb.identifier)
                }
            }
        }
    }

    /// A clue is read, not operated: the parchment has no button, and stays open until something else is chosen.
    private func parchment(_ clue: ClueScrollBag.Entry) -> some View {
        GeometryReader { proxy in
            ScrollView {
                PhoneClueScrollWords(scroll: clue.scroll, fills: true)
                    .padding(.horizontal, 24).padding(.vertical, 26)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .background { LevelUpParchment() }
        .accessibilityIdentifier("phone.inventory.clue-scroll")
    }
}

/// The grey stone the chosen thing lies on, larger than anywhere on iPhone.
private struct PadKitWell: View {
    enum Art {
        case item(ItemID), named(String), clue(ClueScrollBag.Entry)
    }

    let art: Art

    var body: some View {
        GeometryReader { proxy in
            let margin = min(proxy.size.height * 0.11, proxy.size.width * 0.13)
            picture
                .padding(.vertical, margin)
                .padding(.horizontal, min(margin, proxy.size.width * 0.08))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .stoneSurface(Color(red: 0.306, green: 0.306, blue: 0.298), border: Color(red: 0.494, green: 0.412, blue: 0.318),
                      cornerRadius: 6, seed: 5_610)
    }

    @ViewBuilder
    private var picture: some View {
        switch art {
        case .item(let itemID):
            if let name = ItemArtworkAsset.name(for: itemID, imageExists: { UIImage(named: $0) != nil }) {
                ItemTrimmedArtwork(assetName: name)
            } else {
                ItemArtwork(itemID: itemID)
            }
        case .named(let name): ItemTrimmedArtwork(assetName: name)
        case .clue(let clue): PhoneClueScrollArt(entry: clue)
        }
    }
}

/// Everything held, for what the twenty-eight places have no room for. A row
/// opens the thing here, so it can be worn or used without a place of its own.
private struct PadKitMoreItems: View {
    let bag: InventoryBag
    @ObservedObject var clueScrolls: PhoneClueScrollStore

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(bag.items) { item in row(item.id, item.item.name) }
                ForEach(bag.bagItems, id: \.itemID) { row("bag:\($0.itemID.rawValue)", InventoryCopy.row($0)) }
                ForEach(clueScrolls.bag.entries) { row($0.id, PhoneClueScrollArt.label(for: $0)) }
            }
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .refreshable { await bag.onRefresh() }
    }

    private func row(_ id: String, _ name: String) -> some View {
        Button {
            if bag.place.mixingFrom != nil {
                if !bag.place.mixIsUpdating, !bag.wearIsUpdating { _ = bag.finishesMix(with: id) }
            } else if let clue = bag.clue(id), clue.kind != .scroll {
                if bag.canOpenCasket { bag.showCasket(clue) }
            } else {
                bag.place.overflowChoice = id
            }
        } label: {
            HStack(spacing: 12) {
                PadKitArt(bag: bag, id: id, countSize: 0).frame(width: 48, height: 48)
                IronroadStyle.numberText(name, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                PhoneLinkChevron().foregroundStyle(IronroadStyle.muted)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 64)
            .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.28)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .accessibilityIdentifier("pad.kit.more.\(id)")
    }
}

/// "Drop the Barbell?", asked beside the button that asked it. A system
/// dialog would hide the button that keeps it.
struct PadKitDropCard: View {
    let bag: InventoryBag
    let layout: KitPageLayout

    var body: some View {
        if let item = bag.place.pendingDrop {
            let isBeside = layout.isThreeAcross
            // The Drop button is the last thing in the item pane.
            let left = isBeside ? layout.item.minX + 14 : PadKitItem.verbsMinX(layout)
            let button = CGRect(x: left, y: layout.item.maxY - 62, width: layout.item.maxX - 14 - left, height: 48)
            let size = CGSize(width: min(330, layout.figure.width - 8), height: 164)
            let card = isBeside
                ? CGRect(x: layout.item.minX - 12 - size.width, y: layout.item.maxY - 8 - size.height, width: size.width, height: size.height)
                : CGRect(x: button.midX - size.width / 2, y: button.minY - 12 - size.height, width: size.width, height: size.height)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { bag.place.pendingDrop = nil }
                question(item).placed(card)
                BagMenuPointer(edge: isBeside ? .trailing : .bottom, border: PadPanes.outline)
                    .placed(isBeside ? CGRect(x: card.maxX - 2, y: button.midY - 10, width: 10, height: 20)
                        : CGRect(x: button.midX - 10, y: card.maxY - 2, width: 20, height: 10))
                    .allowsHitTesting(false)
            }
        }
    }

    private func question(_ item: OwnedEquipmentItemPayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(InventoryCopy.dropQuestion(item))
                .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(InventoryCopy.dropWarning)
                .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
                .lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button { bag.place.pendingDrop = nil; bag.drop(item) } label: { Text(InventoryCopy.drop) }
                    .buttonStyle(CelebrationButtonStyle(kind: .primary)).padHover(cornerRadius: 5)
                    .accessibilityIdentifier("pad.kit.drop.confirm")
                Button { bag.place.pendingDrop = nil } label: { Text(InventoryCopy.keep) }
                    .buttonStyle(CelebrationButtonStyle(kind: .plain)).padHover(cornerRadius: 5)
                    .accessibilityIdentifier("pad.kit.drop.keep")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .stoneSurface(Color(red: 0.141, green: 0.161, blue: 0.122), border: PadPanes.outline, cornerRadius: 8, seed: 5_620, shadow: true)
        .containerIdentifier("pad.kit.drop")
    }
}

/// Where a chest is opened and a lamp is rubbed: over the figure and the item,
/// with the bag they fill or come from still in view, or over the whole page
/// where that would be too narrow. The two screens are the iPhone's own.
struct PadKitStage: View {
    let bag: InventoryBag
    let layout: KitPageLayout
    let itemLog: PhoneItemLogStore?
    let isActive: Bool
    /// Any wider and the skills would lie over the sides of the plate's own frame.
    private static let ritualWidth: CGFloat = 510

    var body: some View {
        let place = bag.place
        ZStack {
            Color.clear
                .sealedRewardDetail(Binding(get: { place.casket }, set: { place.casket = $0 }),
                                    identifier: "phone.inventory.casket", isActive: isActive,
                                    settings: bag.settings, itemLog: itemLog)
                .padding(layout.isThreeAcross ? 8 : 0)
                .allowsHitTesting(place.casket != nil)
            if let selection = place.rubbingLamp, let grade = LampGrade(itemID: selection.stack.itemID) {
                PhoneLampRitualScreen(grade: grade,
                                      held: bag.bagItems.first { $0.itemID == grade.itemID }?.quantity ?? 0,
                                      skills: bag.skills, settings: bag.settings, book: bag.lampSpends,
                                      bagReadStartedAt: bag.bagReadStartedAt, onSpent: bag.onBagChanged,
                                      session: place.ritual, close: { place.rubbingLamp = nil })
                    .frame(maxWidth: Self.ritualWidth)
                    // Its last points are the ground a phone's home bar stands on.
                    .padding(.bottom, -18)
                    // The wall outside the frame fades into the pane, where a phone's runs off the screen.
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.026),
                                               .init(color: .black, location: 0.974), .init(color: .clear, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                    .padding(.vertical, 2)
            }
        }
        .placed(layout.stage)
    }
}
