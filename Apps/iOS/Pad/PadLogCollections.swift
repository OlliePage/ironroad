import IronroadCore
import SwiftUI

/// Items and pets side by side, or the pets below the items on a narrower
/// page. The bestiary, once the world is open, is below the pets. What was
/// found opens beside its own card.
struct PadLogCollections: View {
    @ObservedObject var itemLog: PhoneItemLogStore
    @ObservedObject var pets: PhonePetStore
    let place: LogPlace
    let layout: LogPageLayout
    let height: CGFloat
    let top: CGFloat
    let isActive: Bool
    @Environment(PhoneBestiaryStore.self) private var bestiary: PhoneBestiaryStore?

    var body: some View {
        Group {
            if layout.collectionsStandSideBySide {
                HStack(alignment: .top, spacing: layout.gap) {
                    PadLogCollection(part: .items, collected: itemsCollected, scrolls: true) { items }
                        .frame(width: layout.items)
                    petColumn.frame(width: layout.pets)
                }
            } else {
                stacked {
                    PadLogCollection(part: .items, collected: itemsCollected, scrolls: false) { items }
                    PadLogCollection(part: .pets, collected: petsCollected, scrolls: false) { petCards }
                    bestiaryPart
                }
            }
        }
        .environment(\.padLogRefresh, refresh)
        .frame(width: layout.items + (layout.collectionsStandSideBySide ? layout.gap + layout.pets : 0),
               height: height - top, alignment: .topLeading)
        .overlayPreferenceValue(PadLogFoundAnchor.self) { anchor in
            GeometryReader { proxy in found(anchor.map { proxy[$0] }, in: proxy.size) }
        }
        .offset(y: top)
        // The shell keeps the Log mounted, so appearing happens only once.
        .task(id: isActive) { if isActive { await refresh() } }
        #if DEBUG
        .onChange(of: [itemLog.payload != nil, pets.collection != nil], initial: true) { _, _ in
            place.openWords(items: itemLog.payload, pets: pets.collection)
        }
        #endif
    }

    @ViewBuilder
    private var petColumn: some View {
        if bestiary == nil {
            PadLogCollection(part: .pets, collected: petsCollected, scrolls: true) { petCards }
        } else {
            stacked {
                PadLogCollection(part: .pets, collected: petsCollected, scrolls: false) { petCards }
                bestiaryPart
            }
        }
    }

    @ViewBuilder
    private var bestiaryPart: some View {
        if let bestiary {
            PadLogCollection(part: .bestiary, collected: bestiaryCollected, scrolls: false) { creatures(bestiary) }
        }
    }

    private func stacked(@ViewBuilder _ parts: () -> some View) -> some View {
        ScrollView { VStack(spacing: layout.gap) { parts() } }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
            .mask(PhonePanelViewportFade())
    }

    private func refresh() async {
        async let petRefresh: Void = pets.refresh()
        async let itemRefresh: Void = itemLog.refresh()
        async let bestiaryRefresh: Void? = bestiary?.refresh()
        _ = await (petRefresh, itemRefresh, bestiaryRefresh)
    }

    private var bestiaryCollected: (text: String, done: Double)? {
        bestiary?.book.map { ($0.metText, Double($0.metCount) / Double(max($0.slots.count, 1))) }
    }

    private var itemsCollected: (text: String, done: Double)? {
        itemLog.payload.map { ($0.collectedText, Double($0.obtainedCount) / Double(max($0.totalCount, 1))) }
    }

    private var petsCollected: (text: String, done: Double)? {
        pets.collection.map { ($0.collectedText, Double($0.ownedSkills.count) / Double(max($0.cards.count, 1))) }
    }

    // MARK: - The cards

    @ViewBuilder
    private var items: some View {
        if let payload = itemLog.payload {
            ForEach(payload.groups, id: \.group) { group in
                HStack(alignment: .firstTextBaseline) {
                    Text(group.name.uppercased()).foregroundStyle(IronroadStyle.figure)
                    Spacer(minLength: 8)
                    Text("\(group.obtainedCount)/\(group.totalCount)").foregroundStyle(IronroadStyle.muted)
                }
                .font(IronroadStyle.gameFont(size: 17))
                .padding(.horizontal, 4)
                .padding(.top, group.group == payload.groups.first?.group ? 0 : 8)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(group.entries) { entry in
                        card(isFound: entry.obtained, isOpen: openItem == entry.id) { open(.item(entry), isOpen: openItem == entry.id) } label: {
                            PadLogItemCard(entry: entry)
                        }
                        .accessibilityIdentifier("phone.item-log.\(entry.id)")
                    }
                }
                .containerIdentifier("phone.item-log.group.\(group.group.rawValue)")
            }
        }
        if let note = LogCollectionsPresentation.note(for: .items, reading: itemLog.reading) {
            PhoneCollectionNote(note: note, retry: itemLog.refresh)
                .padding(.vertical, itemLog.payload == nil ? 30 : 0)
                .containerIdentifier(itemLog.payload == nil ? "phone.item-log.empty" : "phone.item-log.message")
        }
    }

    @ViewBuilder
    private var petCards: some View {
        if let collection = pets.collection {
            Text(collection.activeLine)
                .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("phone.pets.summary")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(collection.cards) { pet in
                    card(isFound: pet.owned, isOpen: openPet == pet.skill) { open(.pet(pet), isOpen: openPet == pet.skill) } label: {
                        PadLogPetCard(card: pet)
                    }
                    .modifier(PetMenu(pet: pet, store: pets))
                    .accessibilityIdentifier("phone.pets.\(pet.skill.rawValue)")
                }
            }
            .containerIdentifier("phone.pets.grid")
        }
        if let note = LogCollectionsPresentation.note(for: .pets, reading: pets.reading) {
            PhoneCollectionNote(note: note, retry: pets.refresh)
                .padding(.vertical, pets.collection == nil ? 30 : 0)
                .containerIdentifier(pets.collection == nil ? "phone.pets.empty" : "phone.pets.message")
        }
    }

    @ViewBuilder
    private func creatures(_ store: PhoneBestiaryStore) -> some View {
        if let book = store.book {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(book.slots, id: \.id) { slot in
                    let isOpen = slot.card != nil && openCreature == slot.card?.name
                    card(isFound: slot.card != nil, isOpen: isOpen) {
                        if let creature = slot.card { open(.creature(creature), isOpen: isOpen) }
                    } label: {
                        PadLogCreatureCard(slot: slot)
                    }
                    .accessibilityIdentifier("phone.bestiary.\(slot.id)")
                }
            }
            .containerIdentifier("phone.bestiary.grid")
            PhoneLandsWalked(lands: book.lands).padding(.horizontal, 4)
        }
        if let note = LogCollectionsPresentation.note(for: .bestiary, reading: store.reading) {
            PhoneCollectionNote(note: note, retry: store.refresh)
                .padding(.vertical, store.book == nil ? 30 : 0)
                .containerIdentifier(store.book == nil ? "phone.bestiary.empty" : "phone.bestiary.message")
        }
    }

    @ViewBuilder
    private func card(isFound: Bool, isOpen: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        if isFound {
            Button(action: action, label: label)
                .buttonStyle(.plain)
                .padHover(cornerRadius: 6)
                .padChosen(isOpen, cornerRadius: 6)
                .anchorPreference(key: PadLogFoundAnchor.self, value: .bounds) { isOpen ? $0 : nil }
        } else {
            label()
        }
    }

    // MARK: - What was found

    private var openItem: String? {
        if case .item(let entry) = place.collectionDetail { entry.id } else { nil }
    }

    private var openPet: Skill? {
        if case .pet(let card) = place.collectionDetail { card.skill } else { nil }
    }

    private var openCreature: String? {
        if case .creature(let card) = place.collectionDetail { card.name } else { nil }
    }

    /// A second tap on a card puts it away again.
    private func open(_ detail: PhoneCollectionDetail, isOpen: Bool) {
        place.collectionDetail = isOpen ? nil : detail
    }

    @ViewBuilder
    private func found(_ anchor: CGRect?, in page: CGSize) -> some View {
        if let detail = place.collectionDetail {
            PadLogFoundCard(detail: detail, pets: pets, anchor: anchor, page: page) { place.collectionDetail = nil }
        }
    }
}

private struct PadLogFoundAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct PadLogRefreshKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () async -> Void = {}
}

private extension EnvironmentValues {
    var padLogRefresh: @MainActor @Sendable () async -> Void {
        get { self[PadLogRefreshKey.self] }
        set { self[PadLogRefreshKey.self] = newValue }
    }
}

/// The same choice the pet's own card offers, without opening it.
private struct PetMenu: ViewModifier {
    let pet: PetCollection.Card
    let store: PhonePetStore

    @ViewBuilder
    func body(content: Content) -> some View {
        if pet.owned {
            content.contextMenu {
                Button(PhonePetDetail.toggleLabel(isActive: pet.isActive)) { store.makeActive(pet.isActive ? nil : pet.skill) }
            }
        } else {
            content
        }
    }
}

/// One collection under a heading that stays put while its cards scroll.
private struct PadLogCollection<Content: View>: View {
    let part: LogCollectionsPresentation.Part
    let collected: (text: String, done: Double)?
    let scrolls: Bool
    @ViewBuilder let content: Content
    @Environment(LogPlace.self) private var place: LogPlace?
    @Environment(\.padLogRefresh) private var refresh

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 11) {
                HStack(spacing: 10) {
                    PhoneCollectionIcon(part: part).frame(width: 28, height: 28)
                    Text(LogCollectionsCopy.title(part).uppercased())
                        .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure).lineLimit(1)
                    Spacer(minLength: 8)
                    if let collected {
                        IronroadStyle.numberText(collected.text, size: 17).foregroundStyle(IronroadStyle.figure)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if let collected { PadLogBar(value: collected.done, height: 5) }
            }
            .padding(.horizontal, 4)
            if scrolls {
                ScrollView { cards }
                    .contentMargins(.bottom, 12, for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .refreshable { await refresh() }
                    .mask(PhonePanelViewportFade())
            } else {
                cards.padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: scrolls ? (collected == nil ? 230 : .infinity) : nil, alignment: .top)
        .background {
            Color.clear
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7,
                              seed: seed)
                .contentShape(Rectangle())
                .onTapGesture { place?.collectionDetail = nil }
        }
        .containerIdentifier(identifier)
    }

    private var seed: UInt64 {
        switch part {
        case .items: 2_970
        case .pets: 2_971
        case .bestiary: 2_972
        }
    }

    private var identifier: String {
        switch part {
        case .items: "phone.item-log.screen"
        case .pets: "phone.pets.screen"
        case .bestiary: "phone.bestiary.screen"
        }
    }

    private var cards: some View {
        VStack(spacing: 10) { content }
            .padding(1)
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { place?.collectionDetail = nil } }
    }
}

private struct PadLogItemCard: View {
    let entry: ItemLogEntryPayload

    var body: some View {
        VStack(spacing: 4) {
            PhoneItemLogArt(entry: entry, fit: .slot)
                .frame(height: 62)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                .overlay(alignment: .bottomTrailing) {
                    if entry.obtained { PadLogPill(text: "×\(entry.timesFound)", isGold: true).padding(2) }
                }
            Text(entry.obtained ? entry.name : "??")
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(entry.obtained ? IronroadStyle.figure : IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 33)
        }
        .modifier(PadLogFoundSurface(isFound: entry.obtained, isActive: false))
    }
}

private struct PadLogPetCard: View {
    let card: PetCollection.Card

    var body: some View {
        VStack(spacing: 6) {
            PhonePetArt(skill: card.skill, owned: card.owned)
                .frame(height: 52)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            Text(card.owned ? card.name : "??")
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(card.owned ? IronroadStyle.figure : IronroadStyle.muted)
            Text(card.skill.displayName)
                .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
            PadLogPill(text: card.statusLabel, isGold: card.owned)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .modifier(PadLogFoundSurface(isFound: card.owned, isActive: card.isActive))
    }
}

private struct PadLogCreatureCard: View {
    let slot: BestiaryPresentation.Slot

    var body: some View {
        let isMet = slot.card != nil
        VStack(spacing: 6) {
            PhoneCreatureArt(isMet: isMet)
                .frame(height: 62)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            Text(slot.card?.name ?? "??")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(isMet ? IronroadStyle.figure : IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 35)
        }
        .modifier(PadLogFoundSurface(isFound: isMet, isActive: false))
    }
}

/// As tall as what it holds, up to `limit`, and scrolled past that.
private struct PadLogScrolledCard<Content: View>: View {
    let limit: CGFloat
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 300

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, limit))
    }
}

private struct PadLogPill: View {
    let text: String
    let isGold: Bool

    var body: some View {
        IronroadStyle.numberText(text, size: 15)
            .foregroundStyle(isGold ? IronroadStyle.darkLabel : IronroadStyle.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(isGold ? IronroadStyle.levelUp : Color.black.opacity(0.35), in: Capsule())
    }
}

private struct PadLogFoundSurface: ViewModifier {
    let isFound: Bool
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(isFound ? PadLogStyle.foundFill : IronroadStyle.inset.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isFound ? IronroadStyle.levelUp : PadLogStyle.rowEdge,
                                  lineWidth: isActive ? 3 : isFound ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
    }
}

/// A found item or pet, or a creature met, standing beside its card and joined
/// to it.
private struct PadLogFoundCard: View {
    let detail: PhoneCollectionDetail
    @ObservedObject var pets: PhonePetStore
    /// Where its card is, or nil while that is out of sight.
    let anchor: CGRect?
    let page: CGSize
    let close: () -> Void
    @State private var height: CGFloat = 250

    private static let width: CGFloat = 258
    private static let gap: CGFloat = 18

    private var isPet: Bool { if case .pet = detail { true } else { false } }

    var body: some View {
        let size = CGSize(width: Self.width, height: height)
        let anchor = anchor.flatMap { CGRect(origin: .zero, size: page).contains(CGPoint(x: $0.midX, y: $0.midY)) ? $0 : nil }
        let place = anchor.map { LogPageLayout.floating(size, beside: $0, gap: Self.gap, in: page) }
        let frame = place?.frame ?? CGRect(x: (page.width - size.width) / 2, y: (page.height - size.height) / 2,
                                           width: size.width, height: size.height)
        ZStack(alignment: .topLeading) {
            card
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .offset(x: frame.minX, y: frame.minY)
            if let anchor, let place {
                neck(from: place.isRight ? anchor.maxX : frame.maxX, to: place.isRight ? frame.minX : anchor.minX,
                     at: min(max(anchor.midY, frame.minY + 25), frame.maxY - 25))
            }
        }
        .containerIdentifier("phone.adventure-log.collection.detail")
    }

    private var card: some View {
        VStack(spacing: isPet ? 14 : 18) {
            Text(detail.title)
                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.figure)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 34)
            switch detail {
            case .item(let entry): PhoneItemLogDetail(entry: entry)
            case .pet(let pet):
                PhonePetDetail(card: pet, isActive: pets.collection?.active == pet.skill,
                               makeActive: { pets.makeActive(pet.skill) }, stopShowing: { pets.makeActive(nil) }, close: close)
            case .creature(let creature):
                // What stands above and below it in this card.
                PadLogScrolledCard(limit: max(200, page.height - 94)) { PhoneBestiaryDetail(card: creature) }
            }
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: isPet ? 16 : 22, trailing: 16))
        .frame(width: Self.width)
        .overlay(alignment: .topTrailing) { PadLogCloseMark(identifier: "pad.log.found.close", action: close).padding(6) }
        .background(PadLogStyle.chosenFill, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.55), radius: 14, y: 8)
    }

    /// It overlaps both outlines by their own width, so neither shows through.
    private func neck(from left: CGFloat, to right: CGFloat, at middle: CGFloat) -> some View {
        let line = PadPanes.outlineWidth
        return Rectangle().fill(PadLogStyle.chosenFill)
            .overlay(alignment: .top) { Rectangle().fill(PadPanes.outline).frame(height: line) }
            .overlay(alignment: .bottom) { Rectangle().fill(PadPanes.outline).frame(height: line) }
            .frame(width: max(0, right - left) + 2 * line, height: PadPanes.neckHeight)
            .offset(x: left - line, y: middle - PadPanes.neckHeight / 2)
            .allowsHitTesting(false)
    }
}
