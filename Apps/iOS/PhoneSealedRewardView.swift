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
                   SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)],
            opened: true, duplicate: false))
        return reveal
    }
}
#endif

/// The workout's drop on its own screen: a sealed chest that, when tapped,
/// presses down, lifts its lid in a flood of gold light and raises each item
/// out of the opening to rest in a row above it (celebration concept
/// `03-medium-casket`). The lid moves at once and holds open, light pulsing,
/// until the server answers; the items start only after the answer, so
/// nothing is named early. The medium haptic is fired by the screen when the
/// answer arrives. Opening goes through the same idempotent open as the log
/// row. `ChestOpeningTimeline` holds the clock; this view only draws it.
struct PhoneSealedRewardView: View {
    let reveal: SealedRewardReveal
    let canOpen: Bool
    let open: () -> Void
    /// Item ids from `opened.items` never seen obtained before this drop
    /// (`it-collection-log`'s new-entry banner). Empty when no item log is
    /// wired in (previews, tests).
    var newItemIDs: Set<String> = []
    /// The single button that closes the screen, shown once the items have
    /// landed. Nil when the caller supplies its own exit.
    var takeAll: (() -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @State private var tapAt: Date?
    @State private var answeredAt: Date?
    @State private var failedAt: Date?
    @State private var settled = false
    /// Seen already opened on arrival (a return to the screen, a replay):
    /// show the finished chest rather than replaying the opening.
    @State private var arrivedOpen = false

    init(reveal: SealedRewardReveal, canOpen: Bool, open: @escaping () -> Void,
         newItemIDs: Set<String> = [], takeAll: (() -> Void)? = nil) {
        self.reveal = reveal
        self.canOpen = canOpen
        self.open = open
        self.newItemIDs = newItemIDs
        self.takeAll = takeAll
        if case .opened = reveal.state { _arrivedOpen = State(initialValue: true) }
    }

    private var isOpening: Bool { reveal.state == .opening }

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
        guard scenePhase == .active, !arrivedOpen, !settled else { return false }
        switch reveal.state {
        case .sealed: return false
        case .opening, .opened: return true
        case .failed: return failedAt.map { Date().timeIntervalSince($0) * 1000 < ChestOpeningTimeline.shakeMS } ?? false
        }
    }

    private struct Clock {
        var tapAge: Double
        var itemsAge: Double?
        var failAge: Double?
    }

    private func clock(now: Date) -> Clock {
        if arrivedOpen || settled || scenePhase != .active && opened != nil {
            return Clock(tapAge: 100_000, itemsAge: opened == nil ? nil : 100_000, failAge: nil)
        }
        let tapAge = tapAt.map { max(0, now.timeIntervalSince($0) * 1000) } ?? 0
        var itemsAge: Double?
        if let tapAt, let answeredAt {
            let start = ChestOpeningTimeline.itemsStart(answeredAtMS: answeredAt.timeIntervalSince(tapAt) * 1000)
            itemsAge = tapAge - start
        }
        return Clock(tapAge: tapAge, itemsAge: itemsAge,
                     failAge: failedAt.map { now.timeIntervalSince($0) * 1000 })
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(SealedRewardRevealCopy.heading(reveal.casket))
                .font(IronroadStyle.gameFont(size: 22))
                .tracking(0.9)
                .foregroundStyle(IronroadStyle.header)

            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { context in
                let c = clock(now: context.date)
                stage(c)
                    .onChange(of: itemsLanded(c)) { _, landed in
                        if landed { settled = true }
                    }
            }

            Text(statusLine)
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.levelUp)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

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
                Text(SealedRewardRevealCopy.result(for: opened))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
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
                        .transition(.opacity)
                        .accessibilityIdentifier("phone.outcome.reward-done")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .stoneSurface(IronroadStyle.inset, border: IronroadStyle.phoneBronze, cornerRadius: 2, seed: 9_613)
        .overlay { CelebrationMetalFrame() }
        .animation(.easeOut(duration: 0.3), value: settled)
        .onAppear { if opened != nil { arrivedOpen = true } }
        .onChange(of: reveal.state) { _, new in
            switch new {
            case .opening:
                tapAt = Date(); answeredAt = nil; failedAt = nil; settled = false; arrivedOpen = false
            case .opened:
                if tapAt == nil { arrivedOpen = true } else { answeredAt = Date() }
            case .failed:
                failedAt = Date(); tapAt = nil; answeredAt = nil
            case .sealed:
                break
            }
        }
    }

    private func itemsLanded(_ c: Clock) -> Bool {
        guard let opened, let age = c.itemsAge else { return false }
        return ChestOpeningTimeline.isSettled(itemCount: opened.items.count, itemsAgeMS: age)
    }

    private func itemsLandedNow(_ opened: OpenedWorkoutDrop) -> Bool {
        settled || arrivedOpen || opened.items.isEmpty
    }

    private func stage(_ c: Clock) -> some View {
        RewardCasketStageLayout(itemCount: opened?.items.count ?? 0) {
        GeometryReader { proxy in
            let width = proxy.size.width
            let layout = RewardCasketLayout(width: width, itemCount: opened?.items.count ?? 0)
            let chest = CGFloat(layout.chestSize)
            let chestY = CGFloat(layout.itemsHeight)
            let waiting = reveal.state != .sealed && !(failedAt != nil && reveal.state != .opening)
            let pressDip = CGFloat(ChestOpeningTimeline.press(at: waiting ? c.tapAge : 0)) * 8
            let lid = waiting ? ChestOpeningTimeline.lid(at: c.tapAge) : 0
            let shake = CGFloat(c.failAge.map(ChestOpeningTimeline.shake(at:)) ?? 0)
            let from = CGPoint(x: width / 2 - chest * 0.02, y: chestY + chest * 0.5)
            ZStack(alignment: .topLeading) {
                Button(action: open) {
                    ZStack {
                        Circle()
                            .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.55), .clear],
                                                 center: .center, startRadius: 0, endRadius: chest * 0.75))
                            .frame(width: chest * 1.5, height: chest * 1.5)
                            .opacity(lid * (0.65 + 0.35 * glowPulse(c.tapAge)))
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
            let name = ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue
            VStack(spacing: 3) {
                PhoneBagItemArt(stack: ItemStack(itemID: stack.itemID, quantity: 1))
                    .frame(width: min(70, layout.itemWidth - 10), height: min(70, layout.itemWidth - 10))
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

/// Intrinsic height follows the actual proposed frame width, including in
/// ImageRenderer and narrow split layouts; no global screen measurement.
private struct RewardCasketStageLayout: Layout {
    let itemCount: Int
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let layout = RewardCasketLayout(width: proposal.width ?? 280, itemCount: itemCount)
        return CGSize(width: layout.width, height: layout.stageHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: bounds.origin, anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
        }
    }
}
