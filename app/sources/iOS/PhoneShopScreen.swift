import IronroadCore
import SwiftUI

/// The merchant's stall, opened from the Kinetics pouch: what is for sale
/// today, what the player can sell, and one question before anything changes
/// hands. It takes the place of the bag inside the panel, on the iPhone and on
/// the iPad's kit page.
struct PhoneShopScreen: View {
    @ObservedObject private var store: PhoneShopStore
    private let worldIsOpen: Bool
    private let outfitsCount: Bool
    /// Reads again everything a trade changes outside the stall.
    private let onTraded: @MainActor () async -> Void
    private let close: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var offer: ShopPresentation.Offer?
    /// The player has agreed to the offer, and its answer is on the way.
    @State private var isAgreed = false

    init(stall: InventoryStall, outfitsCount: Bool, onTraded: @escaping @MainActor () async -> Void, close: @escaping () -> Void) {
        store = stall.store
        worldIsOpen = stall.worldIsOpen
        self.outfitsCount = outfitsCount
        self.onTraded = onTraded
        self.close = close
    }

    private var stall: ShopPresentation? {
        store.shop.flatMap { $0.isOpen ? ShopPresentation(shop: $0, worldIsOpen: worldIsOpen, outfitsCount: outfitsCount) : nil }
    }

    private var isBusy: Bool { isAgreed || store.isTrading }

    var body: some View {
        VStack(spacing: 10) {
            header
            if let trade = store.pending, !isBusy { unanswered(trade) }
            if let notice = store.notice {
                words(notice, size: 17, colour: IronroadStyle.figure).accessibilityIdentifier("phone.shop.notice")
            }
            if let stall { goods(stall) } else { state }
        }
        .frame(maxWidth: PadPanes.readingWidth)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay { if let offer { question(offer) } }
        .background { PhoneDestinationBackground() }
        .task { await store.refresh() }
        .task(id: store.shop?.rotatesAt) { await waitForNewStock() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await store.refresh() } } }
        .onDisappear { store.forgetNotice() }
        .containerIdentifier("phone.shop.screen")
    }

    // MARK: The top

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            PhonePanelBackRow(action: close).padding(.horizontal, -12)
            Text(ShopCopy.title).ironroadText(.title).foregroundStyle(IronroadStyle.figure)
            if let stall {
                HStack(spacing: 6) {
                    KineticCoin().frame(width: 24, height: 24)
                    IronroadStyle.numberText(KineticsFormat.amount(stall.balanceThousandths), size: 22)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("phone.shop.balance")
                    Spacer(minLength: 8)
                    words(ShopCopy.newStock(at: stall.changesAt, in: .current), size: 15, colour: IronroadStyle.muted)
                        .fixedSize()
                }
            }
        }
    }

    private func unanswered(_ trade: ShopTrade) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            words(ShopCopy.question(trade.kind, name: ItemCatalog.name(of: trade.itemID), quantity: trade.request.quantity,
                                    thousandths: trade.request.thousandths), size: 18)
            words(ShopCopy.unanswered, size: 15, colour: IronroadStyle.muted)
            Button(ShopCopy.tryAgain) { agree(to: trade) }
                .buttonStyle(CelebrationButtonStyle(kind: .primary))
                .accessibilityIdentifier("phone.shop.retry")
        }
        .padding(12)
        .modifier(PhonePanelCell())
        .containerIdentifier("phone.shop.unanswered")
    }

    /// In place of the goods, when there are none to show.
    @ViewBuilder
    private var state: some View {
        let (line, canRetry) = store.shop != nil ? (ShopCopy.closed, false)
            : store.couldNotRead && !store.isLoading ? (ShopCopy.unreachable, true) : (ShopCopy.looking, false)
        words(line, size: 17).padding(.top, 24).accessibilityIdentifier("phone.shop.state")
        if canRetry {
            Button(ShopCopy.tryAgain) { Task { await store.refresh() } }
                .buttonStyle(CelebrationButtonStyle())
                .accessibilityIdentifier("phone.shop.reload")
        }
    }

    // MARK: The goods

    private func goods(_ stall: ShopPresentation) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if store.couldNotRead { words(ShopCopy.unreachable, size: 15, colour: IronroadStyle.muted) }
                heading(ShopCopy.forSale)
                if stall.goods.isEmpty { words(ShopCopy.nothingForSale, size: 16, colour: IronroadStyle.muted) }
                ForEach(stall.goods) { good in
                    row(good.id) {
                        VStack(alignment: .leading, spacing: 3) {
                            words(good.name, size: 19)
                            ForEach(good.lines, id: \.self) { words($0, size: 14, colour: IronroadStyle.muted) }
                        }
                        price(good.price, isOffered: good.canAfford) { offer = stall.offer(buying: good) }
                            .frame(width: 96)
                            .accessibilityIdentifier("phone.shop.buy.\(good.id.rawValue)")
                    }
                }
                heading(ShopCopy.spares).padding(.top, 10)
                if stall.spares.isEmpty, stall.broken.isEmpty { words(ShopCopy.nothingToSell, size: 16, colour: IronroadStyle.muted) }
                ForEach(stall.spares) { spare in
                    row(spare.id) {
                        if spare.quantity == 1 {
                            words(spare.title, size: 19)
                            sell(1, of: spare, on: stall, verb: nil).frame(width: 96)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                words(spare.title, size: 19)
                                HStack(spacing: 8) {
                                    sell(1, of: spare, on: stall, verb: ShopCopy.sellOne)
                                    sell(spare.quantity, of: spare, on: stall, verb: ShopCopy.sellAll)
                                }
                            }
                        }
                    }
                }
                ForEach(stall.broken) { piece in
                    row(piece.id, left: 0) {
                        VStack(alignment: .leading, spacing: 3) {
                            words(piece.title, size: 19)
                            words(piece.line, size: 14, colour: IronroadStyle.muted)
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refresh() }
    }

    private func heading(_ title: String) -> some View {
        Text(title).ironroadText(.title, size: 18).foregroundStyle(IronroadStyle.figure)
    }

    private func row(_ id: ItemID, left: Int? = nil, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) {
            ItemArtwork(itemID: id, fit: .slot)
                .gearLeft(left, size: 0)
                .frame(width: 56, height: 56)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            content()
        }
        .padding(8)
        .modifier(PhonePanelCell())
        .containerIdentifier("phone.shop.item.\(id.rawValue)")
    }

    private func sell(_ quantity: Int, of spare: ShopPresentation.Spare, on stall: ShopPresentation, verb: String?) -> some View {
        price(spare.price(of: quantity), verb: verb, isOffered: true) { offer = stall.offer(selling: spare, quantity: quantity) }
            .accessibilityIdentifier("phone.shop.sell.\(quantity == 1 ? "one" : "all").\(spare.id.rawValue)")
    }

    /// A price that is also the button. Nothing is offered while an earlier
    /// trade has no answer.
    private func price(_ amount: String, verb: String? = nil, isOffered: Bool, action: @escaping () -> Void) -> some View {
        let isOn = isOffered && !isBusy && store.pending == nil
        return Button(action: action) {
            VStack(spacing: 1) {
                if let verb { IronroadStyle.wordsText(verb, size: 15).ironroadText(.link, size: 15).foregroundStyle(IronroadStyle.cream) }
                HStack(spacing: 5) {
                    KineticCoin().frame(width: 18, height: 18)
                    IronroadStyle.numberText(amount, size: 18).lineLimit(1).fixedSize()
                }
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(CelebrationButtonStyle())
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.45)
    }

    // MARK: The question

    private func question(_ offer: ShopPresentation.Offer) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if !isAgreed { self.offer = nil } }
            VStack(spacing: 12) {
                ItemArtwork(itemID: offer.trade.itemID).frame(width: 96, height: 96)
                words(offer.title, size: 21, alignment: .center)
                words(offer.detail, size: 16, colour: IronroadStyle.muted, alignment: .center)
                HStack(spacing: 12) {
                    Button(ShopCopy.notNow) { self.offer = nil }
                        .buttonStyle(CelebrationButtonStyle())
                        .accessibilityIdentifier("phone.shop.not-now")
                    Button(offer.action) { agree(to: offer.trade) }
                        .buttonStyle(CelebrationButtonStyle(kind: .primary))
                        .accessibilityIdentifier("phone.shop.agree")
                }
                .disabled(isAgreed).opacity(isAgreed ? 0.45 : 1)
            }
            .padding(18)
            .frame(maxWidth: 340)
            .stoneSurface(Color(red: 0.141, green: 0.161, blue: 0.122), border: PadPanes.outline, cornerRadius: 8, seed: 5_640, shadow: true)
            .padding(.horizontal, 24)
            .containerIdentifier("phone.shop.question")
        }
    }

    private func agree(to trade: ShopTrade) {
        guard !isBusy else { return }
        isAgreed = true
        Task {
            await store.trade(trade)
            isAgreed = false
            offer = nil
            await onTraded()
        }
    }

    /// The stall changes at one moment for everybody, whoever is looking.
    private func waitForNewStock() async {
        guard let change = store.shop?.rotatesAt else { return }
        try? await Task.sleep(for: .seconds(max(0, change.timeIntervalSinceNow) + 1))
        if !Task.isCancelled { await store.refresh() }
    }

    private func words(_ words: String, size: CGFloat, colour: Color = IronroadStyle.cream, alignment: TextAlignment = .leading) -> some View {
        IronroadStyle.wordsText(words, size: size)
            .foregroundStyle(colour)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
    }
}

#if DEBUG
/// `--ironroad-demo-stall`: the stall as it will look once the shop opens, kept
/// by a merchant who lives only on this phone, so that it can be looked at while
/// the real one is shut. With `--ironroad-demo-stall-silent` too, the merchant
/// takes the first trade and never says so.
struct PhoneShopDemoScreen: View {
    @StateObject private var store: PhoneShopStore

    init() {
        let merchant = DemoMerchant(isSilent: ProcessInfo.processInfo.arguments.contains("--ironroad-demo-stall-silent"))
        _store = StateObject(wrappedValue: {
            let settings = ConnectionSettings.preview()
            settings.serverURLString = "https://stall.example.test"
            settings.readKey = "demo"
            settings.appWriteKey = "demo"
            return PhoneShopStore(
                settings: settings, directory: FileManager.default.temporaryDirectory.appendingPathComponent("Stall-" + UUID().uuidString),
                fetchShop: { _, _ in await merchant.shop() }, sendTrade: { _, _, _, trade in try await merchant.answer(trade) })
        }())
    }

    var body: some View {
        PhoneShopScreen(stall: InventoryStall(store: store, isReachable: true, worldIsOpen: false), outfitsCount: true,
                        onTraded: {}, close: {})
    }

    private actor DemoMerchant {
        private var isSilent: Bool
        private var balance: Int64 = 1_234_750
        private var held: [ItemID: Int] = ["bread": 5, "leather_hood": 1, "iron_maul": 2, "ironbound_barbell": 4, "plate_greaves": 1]
        /// The hood reads 50 and the greaves are broken.
        private let uses: [ItemID: Int] = ["leather_hood": 10, "plate_greaves": 20]
        private var answers: [String: ShopTransactionResponse] = [:]

        init(isSilent: Bool) { self.isSilent = isSilent }

        func shop() -> ShopPayload {
            .build(userSeed: 7, at: Date(), balanceThousandths: balance,
                   holdings: Dictionary(uniqueKeysWithValues: held.map { ($0, ShopHolding(held: $1, uses: uses[$0] ?? 0)) }),
                   uses: uses, isOpen: true)
        }

        func answer(_ trade: ShopTrade) throws -> ShopReply {
            if let answer = answers[trade.request.transactionID] { return .traded(answer) }
            let change = trade.kind == .sell ? trade.request.thousandths : -trade.request.thousandths
            guard balance + change >= 0 else { return .refused(.insufficientKinetics) }
            balance += change
            held[trade.itemID, default: 0] += trade.kind == .sell ? -trade.request.quantity : trade.request.quantity
            let answer = ShopTransactionResponse(
                transactionID: trade.request.transactionID, kind: trade.kind.rawValue, itemID: trade.request.itemID,
                quantity: trade.request.quantity, thousandths: change, balanceThousandths: balance, bag: .empty, duplicate: false)
            answers[trade.request.transactionID] = answer
            if isSilent {
                isSilent = false
                throw SkillsAPIError.transport
            }
            return .traded(answer)
        }
    }
}
#endif
