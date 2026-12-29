import IronroadCore
import SwiftUI

/// What a workout turned up, as a card over the page the player was on: the
/// thing itself at the left, what it does beside it, and the choice at the foot.
struct PadItemFound: View {
    /// Nil on iPhone. The sheet keeps 22 pt of the page in view at each side.
    static func card(in layout: ShellLayout) -> CGSize? {
        guard layout.style == .pad else { return nil }
        let window = layout.panel.maxX + 2 * ShellLayout.outerMargin
        return CGSize(width: min(700, window - 44), height: 531)
    }

    @ObservedObject var store: EquipmentDiscoveryStore
    let size: CGSize
    let revealed: Bool
    var worn: SmallCelebrationNotice?
    let equip: () -> Void
    let done: () -> Void

    private static let headerHeight: CGFloat = 58
    private static let padding: CGFloat = 24
    static let cornerRadius: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let find = store.selected { detail(find) } else { waiting }
            }
            .padding(Self.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if let worn {
                    PhoneSmallCelebrationToast(notice: worn)
                        .frame(maxWidth: 420)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(IronroadStyle.cream)
        .background(IronroadStyle.background)
        .overlay { RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(CelebrationPalette.bronze, lineWidth: 1).allowsHitTesting(false) }
        // The sheet holds a little back at the head and foot, which would show as bands.
        .ignoresSafeArea()
        #if DEBUG
        .task(id: store.selected == nil) {
            guard store.selected?.seenAt == nil, let choice = Self.reviewChoice else { return }
            await store.choose(choice)
        }
        #endif
    }

    private var header: some View {
        ZStack {
            Text("Item found")
            HStack {
                Spacer()
                Button(action: done) {
                    Text("Done").foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14).frame(minWidth: 64, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .padHover()
                .accessibilityIdentifier("pad.found.done")
            }
        }
        .font(IronroadStyle.gameFont(size: PadPanes.Size.button))
        .padding(.horizontal, 10)
        .frame(height: Self.headerHeight)
        .background(IronroadStyle.tileEdge)
        .overlay(alignment: .bottom) { rule }
    }

    private var rule: some View { Rectangle().fill(CelebrationPalette.bevel.opacity(0.55)).frame(height: 1) }

    private func detail(_ find: EquipmentDiscoveryPayload) -> some View {
        HStack(spacing: Self.padding) {
            PadKitWell(art: .item(find.item.id))
                .opacity(revealed ? 1 : 0)
                .accessibilityIdentifier("equipment.discovery.art")
                .overlay(alignment: .bottom) {
                    Text(EquipmentDiscoveryPresentation.rarity(find.rarity).uppercased())
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.body)).tracking(2).lineLimit(1)
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.bottom, 18)
                }
                .frame(width: min(288, size.width * 0.41))
            VStack(alignment: .leading, spacing: 0) {
                words(find)
                actions(find).padding(.top, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .containerIdentifier("equipment.discovery.detail.\(find.item.id.rawValue)")
    }

    private func words(_ find: EquipmentDiscoveryPayload) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("EQUIPMENT FOUND").font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                    .foregroundStyle(IronroadStyle.figure)
                Text(find.item.name).font(IronroadStyle.gameFont(size: PadPanes.Size.pageTitle))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12).padding(.bottom, 16)
                ForEach(EquipmentBoostSummary.facts(find.item, liftingXPMultiplier: find.liftingXPMultiplier), id: \.self) { fact in
                    Text(fact).font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) { rule }
                }
                Text(EquipmentDiscoveryPresentation.ownership(find))
                    .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.muted)
                    .padding(.top, 4)
                if let warning = EquipmentDiscoveryPresentation.replacementWarning(find) {
                    Text(warning).font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.figure)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                if let message = store.errorMessage { error(message).padding(.top, 12) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
    }

    /// The same choices the iPhone offers, under the same conditions.
    @ViewBuilder private func actions(_ find: EquipmentDiscoveryPayload) -> some View {
        HStack(spacing: 12) {
            if store.isLoading || store.isActing { ProgressView().tint(IronroadStyle.figure) }
            if find.quantityOwned > 0 && !find.isEquipped {
                Button("Equip", action: equip)
                    .buttonStyle(CelebrationButtonStyle(kind: .primary))
                    .padHover(cornerRadius: 5)
                    .disabled(store.isActing)
                    .frame(maxWidth: find.seenAt == nil ? 112 : .infinity)
                    .accessibilityIdentifier("equipment.discovery.equip")
            }
            if find.seenAt == nil {
                Button("Keep in inventory") { Task { await store.choose(.keep) } }
                    .buttonStyle(CelebrationButtonStyle(kind: .plain))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padHover(cornerRadius: 5)
                    .disabled(store.isActing)
                    .accessibilityIdentifier("equipment.discovery.keep")
            } else {
                Text("Reward recorded").font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: find.isEquipped ? .leading : .center)
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        if let message = store.errorMessage {
            error(message).multilineTextAlignment(.center).frame(maxWidth: 420)
        } else if store.isLoading {
            ProgressView().controlSize(.large).tint(IronroadStyle.figure)
        }
    }

    private func error(_ message: String) -> some View {
        Text(message).font(IronroadStyle.gameFont(size: PadPanes.Size.body)).lineSpacing(5)
            .foregroundStyle(IronroadStyle.decayText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("equipment.discovery.error")
    }
}

/// Fits the sheet to the iPad's card. The iPhone's sheet stays the system's own,
/// and it is one modifier for both, so a resize never reloads the find.
struct PadItemFoundSheet: ViewModifier {
    let card: CGSize?

    func body(content: Content) -> some View {
        content
            .presentationSizing(PadItemFoundSizing(card: card))
            .presentationCornerRadius(card == nil ? nil : PadItemFound.cornerRadius)
    }
}

private struct PadItemFoundSizing: PresentationSizing {
    let card: CGSize?

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        let system: AutomaticPresentationSizing = .automatic
        return card.map { ProposedViewSize($0) } ?? system.proposedSize(for: root, context: context)
    }
}

#if DEBUG
extension PadItemFound {
    /// `--ironroad-open=found/<n>` shows the nth sample find over the page, and
    /// `found/<n>/kept` or `found/<n>/worn` goes on to choose. `found/loading` is
    /// one still being read and `found/missing` one that is gone.
    static var reviewID: String? {
        guard let word = reviewWords.first else { return nil }
        guard let number = Int(word), EquipmentDiscoveryProof.finds.indices.contains(number) else {
            return "evt_" + String(repeating: "f", count: 32)
        }
        return EquipmentDiscoveryProof.finds[number].id
    }

    private static var reviewWords: [String] {
        let prefix = "--ironroad-open=found/"
        let found = ProcessInfo.processInfo.arguments.last { $0.hasPrefix(prefix) }
        return found?.dropFirst(prefix.count).split(separator: "/").map(String.init) ?? []
    }

    static var reviewChoice: EquipmentDiscoveryChoice? {
        switch reviewWords.last {
        case "kept": .keep
        case "worn": .equip
        default: nil
        }
    }

    @MainActor
    static func reviewStore() -> EquipmentDiscoveryStore {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://equipment-proof.invalid"
        settings.readKey = "proof-only"
        settings.appWriteKey = "proof-write-only"
        guard reviewWords.first == "loading" else { return EquipmentDiscoveryProof.store(settings: settings) }
        return EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in try await Task.sleep(for: .seconds(600)); return .init(items: []) },
            detail: { _, _, _ in try await Task.sleep(for: .seconds(600)); throw EquipmentDiscoveryClientError.notFound },
            action: { _, _, _, _, _ in throw EquipmentDiscoveryClientError.notFound },
            operationPersistence: .ephemeral)
    }
}
#endif
