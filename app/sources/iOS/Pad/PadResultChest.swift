import IronroadCore
import SwiftUI

/// A drop on iPad: the chest in its metal frame, filling whatever pane it was
/// opened in, or the list everyday items have instead of a chest. It says and
/// does what `PhoneSealedRewardView` does, from the same opening and the same
/// clock; only the arrangement is the iPad's.
struct PadDrop: View {
    let reveal: SealedRewardReveal
    let canOpen: Bool
    let open: () -> Void
    var newItemIDs: Set<String> = []
    var opening: SealedRewardOpening?
    var takeAll: (() -> Void)?
    /// In a page's pane, the way back to what the pane showed before and its
    /// name. Beside a workout's result there is nothing to go back to.
    var title: String?
    var back: (() -> Void)?
    /// False while the page this pane belongs to is out of sight.
    var takesKeys = true

    @State private var settled: Bool
    @Environment(\.scenePhase) private var scenePhase

    init(reveal: SealedRewardReveal, canOpen: Bool, open: @escaping () -> Void, newItemIDs: Set<String> = [],
         opening: SealedRewardOpening? = nil, takeAll: (() -> Void)? = nil, title: String? = nil,
         back: (() -> Void)? = nil, takesKeys: Bool = true) {
        self.reveal = reveal
        self.canOpen = canOpen
        self.open = open
        self.newItemIDs = newItemIDs
        self.opening = opening
        self.takeAll = takeAll
        self.title = title
        self.back = back
        self.takesKeys = takesKeys
        _settled = State(initialValue: Self.isAtRest(reveal, opening))
    }

    private static func isAtRest(_ reveal: SealedRewardReveal, _ opening: SealedRewardOpening?) -> Bool {
        guard case .opened = reveal.state else { return false }
        return !(opening?.show.isPlaying ?? false)
    }

    /// Everyday items are listed without a chest.
    static func isEveryday(_ reveal: SealedRewardReveal) -> Bool {
        guard case .opened(let opened) = reveal.state else { return false }
        return OpenedDropCelebration.size(for: opened, casket: reveal.casket) == .small
    }

    private var opened: OpenedWorkoutDrop? {
        if case .opened(let opened) = reveal.state { opened } else { nil }
    }

    private var isTappable: Bool { canOpen && reveal.isShut }

    var body: some View {
        Group {
            if let opened, Self.isEveryday(reveal) {
                everyday(opened)
            } else {
                chest
            }
        }
        .modifier(ChestOpeningWatch(opening: opening))
        .onChange(of: Self.isAtRest(reveal, opening)) { _, atRest in settled = atRest }
        .padMainKeys(takesKeys && (isTappable || opened != nil && settled)) {
            if isTappable { open() } else { takeAll?() }
        }
        .padCloseKey(takesKeys && back != nil) { back?() }
        #if DEBUG
        .task {
            guard let seconds = PadResultProof.tapsAfter, reveal.state == .sealed else { return }
            try? await Task.sleep(for: .seconds(seconds))
            open()
        }
        #endif
    }

    // MARK: Everyday items

    @ViewBuilder
    private func everyday(_ opened: OpenedWorkoutDrop) -> some View {
        let receipt = PhoneCommonDropReceipt(opened: opened, newItemIDs: newItemIDs, takeAll: takeAll,
                                             margin: back == nil ? 0 : 18)
        if back != nil {
            VStack(spacing: 0) {
                headingRow(nil)
                GeometryReader { proxy in
                    ScrollView {
                        receipt.frame(maxWidth: 520)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                }
            }
            .modifier(PadChestFrame())
        } else {
            ScrollView { receipt }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
        }
    }

    // MARK: The chest

    private var chest: some View {
        VStack(spacing: 0) {
            headingRow(SealedRewardRevealCopy.heading(reveal.casket))
            GeometryReader { proxy in
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { context in
                    let clock = clock(at: context.date)
                    PadChestStage(reveal: reveal, clock: clock, newItemIDs: newItemIDs, size: proxy.size,
                                  isTappable: isTappable, open: open)
                        .onChange(of: itemsLanded(clock), initial: true) { _, landed in
                            if landed { opening?.finishShow() }
                        }
                }
            }
            .frame(minHeight: 150, idealHeight: 420)
            .zIndex(-1)
            ZStack(alignment: .bottom) {
                // The room for what will be said once it is open is kept from
                // the start, so the chest never moves for a line of words.
                footer(isOpen: true, isAtRest: true).hidden()
                footer(isOpen: opened != nil, isAtRest: settled)
            }
            .padding(.top, 6)
            .padding(.horizontal, 24)
        }
        .padding(.bottom, 24)
        .modifier(PadChestFrame())
        .animation(.easeOut(duration: 0.3), value: settled)
        .animation(.easeOut(duration: 0.3), value: opened != nil)
    }

    private func clock(at date: Date) -> ChestOpeningShow.Clock {
        #if DEBUG
        if let age = PadResultProof.number("age"), opened != nil {
            return .init(lidAge: age, itemsAge: age - ChestOpeningTimeline.lidUpMS)
        }
        #endif
        return (opening?.show ?? .init()).clock(for: reveal.state, at: date)
    }

    private var running: Bool {
        scenePhase == .active && (opening?.show ?? .init()).isMoving(reveal, at: Date())
    }

    private func itemsLanded(_ clock: ChestOpeningShow.Clock) -> Bool {
        guard let opened, opening?.show.isPlaying == true, let age = clock.itemsAge else { return false }
        return ChestOpeningTimeline.isSettled(itemCount: opened.items.count, itemsAgeMS: age)
    }

    private func headingRow(_ heading: String?) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(IronroadStyle.cream)
                            .frame(width: 44, height: 44)
                            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze.opacity(0.7),
                                          cornerRadius: 4, seed: 9_643)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 4)
                    .accessibilityIdentifier("phone.panel.back")
                    .swipesBack(back)
                }
                if let title {
                    Text(title)
                        .font(IronroadStyle.gameFont(size: 21))
                        .foregroundStyle(IronroadStyle.figure)
                        .lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let heading {
                Text(heading)
                    .font(IronroadStyle.gameFont(size: back == nil ? 22 : 24))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.header)
                    .fixedSize()
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
        .frame(height: 44)
        .padding(.top, back == nil ? 18 : 22)
        .padding(.horizontal, 24)
    }

    // MARK: Beneath it

    private var statusLine: String {
        switch reveal.state {
        case .sealed: canOpen ? SealedRewardRevealCopy.sealed : SealedRewardRevealCopy.sealedElsewhere
        case .opening: SealedRewardRevealCopy.opening
        case .opened: SealedRewardRevealCopy.opened
        case .failed: SealedRewardRevealCopy.stillSealed
        }
    }

    /// What came out is only written down once it has all come out.
    private func footer(isOpen: Bool, isAtRest: Bool) -> some View {
        VStack(spacing: 8) {
            Text(isOpen ? SealedRewardRevealCopy.opened : statusLine)
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.levelUp)
                .multilineTextAlignment(.center)
            if case .failed(let message) = reveal.state, !isOpen {
                line(message).accessibilityIdentifier("phone.outcome.sealed-reward.error")
            }
            if isOpen {
                line(opened.map(SealedRewardRevealCopy.result(for:)) ?? SealedRewardRevealCopy.addedToBag)
                    .opacity(isAtRest ? 1 : 0)
                    .accessibilityIdentifier("phone.outcome.sealed-reward.result")
                if let takeAll {
                    Button(SealedRewardRevealCopy.takeAll, action: takeAll)
                        .buttonStyle(PadMomentButtonStyle(width: 200, height: 48))
                        .padding(.top, 6)
                        .opacity(isAtRest ? 1 : 0)
                        .disabled(!isAtRest)
                        .accessibilityIdentifier("phone.outcome.reward-done")
                }
            } else {
                // Its place is kept while the answer is on its way.
                Button(SealedRewardRevealCopy.openAction, action: open)
                    .buttonStyle(PadMomentButtonStyle(width: 200, height: 48))
                    .padding(.top, 6)
                    .opacity(isTappable ? 1 : 0)
                    .disabled(!isTappable)
                    .accessibilityIdentifier("phone.outcome.sealed-reward.open")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 16))
            .foregroundStyle(IronroadStyle.muted)
            .multilineTextAlignment(.center)
            .lineSpacing(6)
            .frame(maxWidth: 560)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The metalwork, which fills the pane rather than standing about the chest.
private struct PadChestFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .stoneSurface(IronroadStyle.inset, border: IronroadStyle.phoneBronze, cornerRadius: 2, seed: 9_613)
            .overlay { CelebrationMetalFrame(thickness: 9) }
    }
}

/// The chest and what rises out of it, at one moment of the opening.
private struct PadChestStage: View {
    let reveal: SealedRewardReveal
    let clock: ChestOpeningShow.Clock
    let newItemIDs: Set<String>
    let size: CGSize
    let isTappable: Bool
    let open: () -> Void

    private static let sides: CGFloat = 20

    private var items: [ItemStack] {
        if case .opened(let opened) = reveal.state { opened.items } else { [] }
    }

    private func layout(itemCount: Int) -> RewardCasketLayout {
        let width = Double(size.width - 2 * Self.sides), height = Double(size.height)
        return RewardCasketLayout(width: width, itemCount: itemCount, height: height,
                                  metrics: .pad(width: width, height: height, itemCount: itemCount))
    }

    /// Shut in the middle, open beneath its items, and between the two while the
    /// lid lifts. A clue casket lifts its lid before anyone knows how many
    /// things are inside, so it finds its last place as they begin to rise.
    private var place: RewardChestPlace {
        let height = Double(size.height)
        let shut = RewardChestPlace.shut(width: Double(size.width - 2 * Self.sides), height: height)
        let waiting = RewardChestPlace.open(layout(itemCount: 0), height: height).chest
        func eased(_ ms: Double, over length: Double) -> Double {
            let t = min(1, max(0, ms / length))
            return t * t * (3 - 2 * t)
        }
        let isClue = reveal.casket == .clue
        switch reveal.state {
        case .sealed: return shut
        case .failed:
            return isClue ? .between(waiting, shut, eased(clock.failAge ?? 10_000, over: 300)) : shut
        case .opening:
            return .between(shut, waiting, eased(clock.lidAge, over: ChestOpeningTimeline.lidUpMS))
        case .opened(let opened):
            let last = RewardChestPlace.open(layout(itemCount: opened.items.count), height: height).chest
            let lifted = RewardChestPlace.between(shut, isClue ? waiting : last,
                                                  eased(clock.lidAge, over: ChestOpeningTimeline.lidUpMS))
            return isClue ? .between(lifted, last, eased(clock.itemsAge ?? 10_000, over: 300)) : lifted
        }
    }

    var body: some View {
        let place = place
        let chest = CGFloat(place.size)
        let isShut = reveal.isShut
        let dip = CGFloat(ChestOpeningTimeline.press(at: isShut ? 0 : clock.lidAge)) * 10
        let lid = isShut ? 0 : ChestOpeningTimeline.lid(at: clock.lidAge)
        let shake = CGFloat(clock.failAge.map(ChestOpeningTimeline.shake(at:)) ?? 0)
        let top = CGFloat(place.top)
        ZStack(alignment: .topLeading) {
            Button(action: open) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.5), .clear],
                                             center: .center, startRadius: 0, endRadius: chest * 0.72))
                        .frame(width: chest * 1.44, height: chest * 1.44)
                        .opacity(lid * (0.65 + 0.35 * (0.5 + 0.5 * sin(clock.lidAge / 260))))
                    RoadwardenCasketRig(progress: lid)
                        .frame(width: chest, height: chest)
                }
                .frame(width: chest, height: chest)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isTappable)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 24).inset(by: chest * 0.06))
            .hoverEffect(.lift, isEnabled: isTappable)
            .offset(x: (size.width - chest) / 2 + shake, y: top + dip)
            .accessibilityIdentifier("phone.outcome.sealed-reward")

            if !items.isEmpty, let age = clock.itemsAge {
                let layout = layout(itemCount: items.count)
                let itemsTop = CGFloat(RewardChestPlace.open(layout, height: Double(size.height)).itemsTop)
                let mouth = CGPoint(x: size.width / 2 - chest * 0.02, y: top + chest * 0.5)
                ForEach(Array(items.enumerated()), id: \.offset) { index, stack in
                    let centre = layout.itemCentre(index: index)
                    PadRisingItem(stack: stack, metrics: layout.metrics, width: CGFloat(layout.itemWidth),
                                  isNew: newItemIDs.contains(stack.itemID.rawValue), index: index, age: age,
                                  from: mouth,
                                  to: CGPoint(x: Self.sides + CGFloat(centre.x), y: itemsTop + CGFloat(centre.y)))
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

private struct PadRisingItem: View {
    let stack: ItemStack
    let metrics: RewardCasketLayout.Metrics
    let width: CGFloat
    let isNew: Bool
    let index: Int
    let age: Double
    let from: CGPoint
    let to: CGPoint

    /// The pictures are square with empty edges, so they are drawn larger than
    /// their place and only the edges run past it. A lamp is wide and low, and
    /// has room to be larger still; each keeps its size beside the other grades.
    private var picture: CGFloat {
        LampGrade(itemID: stack.itemID) != nil ? metrics.artWidth * 1.15 : metrics.artHeight * 1.2
    }

    var body: some View {
        let t = ChestOpeningTimeline.rise(item: index, itemsAgeMS: age)
        if t > 0 {
            VStack(spacing: metrics.artHeight < 50 ? 3 : 5) {
                // How many is written underneath, so the art's own figure is left off.
                PhoneBagItemArt(stack: ItemStack(itemID: stack.itemID, quantity: 1))
                    .frame(width: picture, height: picture)
                    .frame(width: min(width - 8, metrics.artWidth), height: metrics.artHeight)
                    .overlay(alignment: .topTrailing) { badge }
                Text(ItemCatalog.name(of: stack.itemID).uppercased())
                    .font(IronroadStyle.gameFont(size: metrics.nameSize))
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    .opacity(t)
                Text("\u{00D7} \(stack.quantity)")
                    .font(IronroadStyle.gameFont(size: metrics.countSize))
                    .foregroundStyle(IronroadStyle.cream)
                    .opacity(t)
            }
            .frame(width: width)
            .scaleEffect(0.4 + 0.6 * CGFloat(t))
            .opacity(min(1, t * 4))
            .position(x: from.x + (to.x - from.x) * t,
                      y: from.y + (to.y - from.y) * t - CGFloat(sin(t * .pi)) * 28)
            .allowsHitTesting(false)
            .accessibilityIdentifier("phone.outcome.sealed-reward.item.\(stack.itemID.rawValue)")
        }
    }

    @ViewBuilder
    private var badge: some View {
        let pop = ChestOpeningTimeline.badgeScale(item: index, itemsAgeMS: age)
        if isNew, pop > 0 {
            Text("NEW")
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.darkLabel)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(IronroadStyle.levelUp, in: Capsule())
                .scaleEffect(pop)
                .offset(x: 18, y: -4)
        }
    }
}

/// The brief notice for everyday items, over the head of the panel or pane. It
/// takes no room of its own: nothing moves when it comes or goes.
struct PadRewardToast: ViewModifier {
    @State private var notice: SmallCelebrationNotice?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(PhoneRewardToastPreference.self) { notice = $0 }
            .overlay(alignment: .top) {
                if let notice {
                    PhoneSmallCelebrationToast(notice: notice)
                        .frame(maxWidth: 420)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: notice?.id)
    }
}
