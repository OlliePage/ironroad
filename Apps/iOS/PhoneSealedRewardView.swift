import IronroadCore
import SwiftUI

#if DEBUG
/// Static, no-network review harness for the sealed casket's gold-light
/// reveal (nt-diary-celebration, scope item 1): launched with
/// `--ironroad-sealed-reward-review`, it shows `PhoneSealedRewardView` in
/// its `.opening` state with no simulator interaction needed.
struct PhoneSealedRewardReviewScreen: View {
    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            VStack {
                Spacer()
                PhoneSealedRewardView(reveal: Self.opening, canOpen: false, open: {})
                    .padding(20)
                Spacer()
            }
        }
    }

    /// `.opened`, not merely `.opening`: `PhoneDropCasketIcon`'s lit state
    /// keys off having actual contents (`opened != nil`), matching a real
    /// visit where the server has already answered by the time the lid
    /// finishes lifting.
    private static var opening: SealedRewardReveal {
        var reveal = SealedRewardReveal(reward: .sealed(dropID: "review-demo", clueCasket: false))!
        _ = reveal.beginOpening()
        reveal.finish(OpenDropsResponse(
            workoutID: "review-demo",
            items: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1),
                   SessionDropItemPayload(itemID: "lamp_standard", quantity: 1)],
            opened: true, duplicate: false))
        return reveal
    }
}
#endif

/// The workout's drop on its own screen: a sealed chest that, when tapped,
/// presses down, lifts its lid in a flood of gold light and raises each item
/// out of the opening to rest in a row above it (celebration concept
/// `03-medium-casket`). Ordinary loot stays closed until actual contents
/// select its presentation. An explicitly identified clue casket may start
/// its lid immediately; no items are named before the answer. The screen selects
/// feedback only after a valid fresh reply. Opening uses the same idempotent route as the log
/// row. `ChestOpeningTimeline` holds the clock; this view only draws it.
struct PhoneSealedRewardView: View {
    let reveal: SealedRewardReveal
    let canOpen: Bool
    let open: () -> Void
    /// Item ids from `opened.items` never seen obtained before this drop
    /// (`it-collection-log`'s new-entry banner). Empty when no item log is
    /// wired in (previews, tests).
    var newItemIDs: Set<String> = []
    /// Where the opening has got to. Nil for a chest nobody is opening here,
    /// which is drawn as it stands: a receipt alone never earns a celebration.
    var opening: SealedRewardOpening?
    /// The single button that closes the screen, shown once the items have
    /// landed. Nil when the caller supplies its own exit.
    var takeAll: (() -> Void)?
    /// Shrinks the chest to the height offered, so that the button beneath it
    /// needs no scrolling. Off, the chest keeps its full size.
    var fitsHeight = false

    @Environment(\.scenePhase) private var scenePhase
    /// Follows `isAtRest` a moment behind it, so that what is beneath the chest
    /// fades in after the chest itself has moved.
    @State private var settled: Bool

    init(reveal: SealedRewardReveal, canOpen: Bool, open: @escaping () -> Void,
         newItemIDs: Set<String> = [], takeAll: (() -> Void)? = nil,
         opening: SealedRewardOpening? = nil, fitsHeight: Bool = false) {
        self.reveal = reveal
        self.canOpen = canOpen
        self.open = open
        self.newItemIDs = newItemIDs
        self.takeAll = takeAll
        self.opening = opening
        self.fitsHeight = fitsHeight
        _settled = State(initialValue: Self.isAtRest(reveal, opening))
    }

    private static func isAtRest(_ reveal: SealedRewardReveal, _ opening: SealedRewardOpening?) -> Bool {
        guard case .opened = reveal.state else { return false }
        return !(opening?.show.isPlaying ?? false)
    }

    private var isTappable: Bool {
        guard canOpen else { return false }
        switch reveal.state {
        case .sealed, .failed: return true
        case .opening, .opened: return false
        }
    }

    private var opened: OpenedWorkoutDrop? {
        if case .opened(let opened) = reveal.state { return opened }
        return nil
    }

    private var statusLine: String {
        switch reveal.state {
        case .sealed: canOpen ? SealedRewardRevealCopy.sealed : SealedRewardRevealCopy.sealedElsewhere
        case .opening: SealedRewardRevealCopy.opening
        case .opened: SealedRewardRevealCopy.opened
        case .failed: SealedRewardRevealCopy.stillSealed
        }
    }

    private var running: Bool {
        scenePhase == .active && (opening?.show ?? .init()).isMoving(reveal, at: Date())
    }

    private func clock(now: Date) -> ChestOpeningShow.Clock {
        (opening?.show ?? .init()).clock(for: reveal.state, at: now)
    }

    var body: some View {
        VStack(spacing: 12) {
            if let opened, OpenedDropCelebration.size(for: opened, casket: reveal.casket) == .small {
                PhoneCommonDropReceipt(opened: opened, newItemIDs: newItemIDs, takeAll: takeAll)
            } else {
                casketContent
            }
        }
        .modifier(ChestOpeningWatch(opening: opening))
        .onChange(of: Self.isAtRest(reveal, opening)) { _, atRest in settled = atRest }
    }

    private var casketContent: some View {
        VStack(spacing: 10) {
            Text(SealedRewardRevealCopy.heading(reveal.casket))
                .font(IronroadStyle.gameFont(size: 22))
                .tracking(0.9)
                .foregroundStyle(IronroadStyle.header)

            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { context in
                let c = clock(now: context.date)
                stage(c)
                    .onChange(of: itemsLanded(c), initial: true) { _, landed in
                        if landed { opening?.finishShow() }
                    }
            }

            ZStack(alignment: .top) {
                // Without this the chest would grow and shrink with the lines
                // beneath it on the way from sealed to open.
                if fitsHeight { footerOnceOpen.hidden() }
                footer
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .stoneSurface(IronroadStyle.inset, border: IronroadStyle.phoneBronze, cornerRadius: 2, seed: 9_613)
        .overlay { CelebrationMetalFrame() }
        .animation(.easeOut(duration: 0.3), value: settled)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            statusText(statusLine)

            if isTappable {
                Button(action: open) {
                    Text(SealedRewardRevealCopy.openAction)
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                        .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                                      cornerRadius: 3, seed: 9_611)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.outcome.sealed-reward.open")
            }

            if case .failed(let message) = reveal.state {
                Text(message)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.outcome.sealed-reward.error")
            }

            if let opened, itemsLandedNow(opened) {
                resultText(SealedRewardRevealCopy.result(for: opened))
                    .accessibilityIdentifier("phone.outcome.sealed-reward.result")
                if let takeAll {
                    Button(action: takeAll) { takeAllLabel }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                        .accessibilityIdentifier("phone.outcome.reward-done")
                }
            }
        }
    }

    private var footerOnceOpen: some View {
        VStack(spacing: 10) {
            statusText(SealedRewardRevealCopy.opened)
            resultText(opened.map(SealedRewardRevealCopy.result(for:)) ?? SealedRewardRevealCopy.addedToBag)
            if takeAll != nil { takeAllLabel }
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 19))
            .foregroundStyle(IronroadStyle.levelUp)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func resultText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(IronroadStyle.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var takeAllLabel: some View {
        Text(SealedRewardRevealCopy.takeAll)
            .font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 28).padding(.vertical, 10)
            .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                          cornerRadius: 3, seed: 9_612, shadow: true)
    }

    private func itemsLanded(_ c: ChestOpeningShow.Clock) -> Bool {
        guard let opened, opening?.show.isPlaying == true, let age = c.itemsAge else { return false }
        return ChestOpeningTimeline.isSettled(itemCount: opened.items.count, itemsAgeMS: age)
    }

    private func itemsLandedNow(_ opened: OpenedWorkoutDrop) -> Bool {
        settled || opened.items.isEmpty
    }

    private func stage(_ c: ChestOpeningShow.Clock) -> some View {
        RewardCasketStageLayout(itemCount: opened?.items.count ?? 0, fitsHeight: fitsHeight) {
        GeometryReader { proxy in
            let width = proxy.size.width
            let layout = RewardCasketLayout(width: width, itemCount: opened?.items.count ?? 0,
                                            height: proxy.size.height)
            let chest = CGFloat(layout.chestSize)
            let chestY = CGFloat(layout.itemsHeight)
            let isShut = reveal.isShut
            let pressDip = CGFloat(ChestOpeningTimeline.press(at: isShut ? 0 : c.lidAge)) * 8
            let lid = isShut ? 0 : ChestOpeningTimeline.lid(at: c.lidAge)
            let shake = CGFloat(c.failAge.map(ChestOpeningTimeline.shake(at:)) ?? 0)
            let from = CGPoint(x: width / 2 - chest * 0.02, y: chestY + chest * 0.5)
            ZStack(alignment: .topLeading) {
                Button(action: open) {
                    ZStack {
                        Circle()
                            .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.55), .clear],
                                                 center: .center, startRadius: 0, endRadius: chest * 0.75))
                            .frame(width: chest * 1.5, height: chest * 1.5)
                            .opacity(lid * (0.65 + 0.35 * glowPulse(c.lidAge)))
                        RoadwardenCasketRig(progress: lid)
                            .frame(width: chest, height: chest)
                    }
                    .frame(width: chest, height: chest)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isTappable)
                .offset(x: (width - chest) / 2 + shake, y: chestY + pressDip)
                .accessibilityIdentifier("phone.outcome.sealed-reward")

                if let opened, let age = c.itemsAge {
                    ForEach(Array(opened.items.enumerated()), id: \.offset) { index, stack in
                        risingItem(stack, index: index, age: age, from: from, layout: layout)
                    }
                }
            }
        }
        }
    }

    private func glowPulse(_ ms: Double) -> Double { 0.5 + 0.5 * sin(ms / 260) }

    @ViewBuilder
    private func risingItem(_ stack: ItemStack, index: Int, age: Double, from: CGPoint,
                            layout: RewardCasketLayout) -> some View {
        let t = ChestOpeningTimeline.rise(item: index, itemsAgeMS: age)
        if t > 0 {
            let centre = layout.itemCentre(index: index)
            let target = CGPoint(x: centre.x, y: centre.y)
            let x = from.x + (target.x - from.x) * t
            let y = from.y + (target.y - from.y) * t - CGFloat(sin(t * .pi)) * 28
            let name = ItemCatalog.name(of: stack.itemID)
            VStack(spacing: 3) {
                PhoneBagItemArt(stack: ItemStack(itemID: stack.itemID, quantity: 1))
                    .frame(width: max(1, min(70, layout.itemWidth - 10)),
                           height: max(1, min(70, layout.itemWidth - 10)))
                    .overlay(alignment: .topTrailing) {
                        let pop = ChestOpeningTimeline.badgeScale(item: index, itemsAgeMS: age)
                        if newItemIDs.contains(stack.itemID.rawValue), pop > 0 {
                            Text("NEW")
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(0.5)
                                .foregroundStyle(IronroadStyle.darkLabel)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(IronroadStyle.levelUp, in: Capsule())
                                .scaleEffect(pop)
                                .offset(x: 10, y: -4)
                        }
                    }
                Text(name.uppercased())
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(3).multilineTextAlignment(.center)
                    .opacity(t)
                Text("\u{00D7} \(stack.quantity)")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .opacity(t)
            }
            .frame(width: layout.itemWidth)
            .scaleEffect(0.4 + 0.6 * CGFloat(t))
            .opacity(min(1, t * 4))
            .position(x: x, y: y)
            .accessibilityIdentifier("phone.outcome.sealed-reward.item.\(stack.itemID.rawValue)")
        }
    }
}

/// Tells an opening that its chest is on the screen, and lets go of what it was
/// playing when the player looks away or its time is up.
struct ChestOpeningWatch: ViewModifier {
    let opening: SealedRewardOpening?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .preference(key: PhoneRewardToastPreference.self, value: opening?.notice)
            .onAppear { opening?.appeared() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { opening?.finishShow() } }
            .task(id: opening?.notice?.id) { await opening?.dismissNoticeInTime() }
    }
}

struct PhoneRewardToastPreference: PreferenceKey {
    static let defaultValue: SmallCelebrationNotice? = nil
    static func reduce(value: inout SmallCelebrationNotice?, nextValue: () -> SmallCelebrationNotice?) {
        if let next = nextValue() { value = next }
    }
}

/// Attached to the screen outside its ScrollView: a two-second reward notice
/// cannot expire above the viewport while its permanent receipt is scrolled.
struct PhoneRewardToastRail: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.shellLayout) private var layout
    @State private var notice: SmallCelebrationNotice?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(PhoneRewardToastPreference.self) { value in
                notice = scenePhase == .active ? value : nil
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let notice {
                    PhoneSmallCelebrationToast(notice: notice)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        // As wide as its words on iPad, where a band this wide would be a box round it.
                        .background(layout.style == .pad ? Color.clear : IronroadStyle.background)
                }
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { notice = nil } }
    }
}

/// Ordinary credited-item receipt: visible after its brief notice has gone.
/// No large casket, hidden quantity, delayed exit or inferred first-find badge.
struct PhoneCommonDropReceipt: View {
    let opened: OpenedWorkoutDrop
    var newItemIDs: Set<String> = []
    var takeAll: (() -> Void)?
    /// The iPad's result has margins of its own.
    var margin: CGFloat = 18

    var body: some View {
        VStack(spacing: 12) {
            Text(SealedRewardRevealCopy.itemsFound)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(IronroadStyle.header)
                .accessibilityIdentifier("phone.outcome.common-drop.receipt")
            ForEach(Array(opened.items.enumerated()), id: \.offset) { _, stack in
                PhoneDropItemRow(stack: stack)
                    .overlay(alignment: .topTrailing) {
                        if newItemIDs.contains(stack.itemID.rawValue) {
                            Text("NEW")
                                .font(IronroadStyle.gameFont(size: 13))
                                .foregroundStyle(IronroadStyle.levelUp)
                                .padding(5)
                        }
                    }
                    .accessibilityIdentifier("phone.outcome.sealed-reward.item.\(stack.itemID.rawValue)")
            }
            Text(SealedRewardRevealCopy.result(for: opened))
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phone.outcome.sealed-reward.result")
            if let takeAll {
                Button(action: takeAll) {
                    Text(SealedRewardRevealCopy.takeAll)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 28).padding(.vertical, 10)
                        .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                                      cornerRadius: 3, seed: 9_612, shadow: true)
                }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 3)
                    .accessibilityIdentifier("phone.outcome.reward-done")
            }
        }
        .padding(margin)
        .frame(maxWidth: .infinity)
    }
}

/// Intrinsic height follows the actual proposed frame width, including in
/// ImageRenderer and narrow split layouts; no global screen measurement.
private struct RewardCasketStageLayout: Layout {
    let itemCount: Int
    let fitsHeight: Bool
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let layout = RewardCasketLayout(width: proposal.width ?? 280, itemCount: itemCount,
                                        height: fitsHeight ? proposal.height.map { Double($0) } : nil)
        return CGSize(width: layout.width, height: layout.stageHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: bounds.origin, anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
        }
    }
}
