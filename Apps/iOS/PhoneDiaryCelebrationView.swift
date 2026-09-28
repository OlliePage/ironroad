import AudioToolbox
import IronroadCore
import SwiftUI

/// The diary celebration's full-screen cover (nt-diary-celebration,
/// DESIGN.md). One view handles all three page kinds — task checklist,
/// tier/Elite/diary hero, and the more-than-three-tiers catch-up page —
/// since they share the dim, coin, fireworks and action-row layers
/// (DESIGN.md §1 "Layering"). `PhoneRootScreen` presents this as a
/// `fullScreenCover(isPresented: $queue.isPresenting)`.
struct PhoneDiaryCelebrationView: View {
    @ObservedObject var queue: PhoneDiaryCelebrationQueue
    @ObservedObject var diaries: PhoneDiaryStore
    var reduceMotionOverride: Bool? = nil
    /// A fixed instant for DEBUG review screenshots; nil drives from real time.
    var previewElapsedMS: Int? = nil

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("diaryCelebrationSoundsEnabled") private var soundsEnabled = false

    @State private var began: Date?
    @State private var claimState: ClaimState = .idle
    @State private var hapticPlayer = DiaryCelebrationHapticPlayer()
    /// DESIGN.md §5: "The celebration is a modal: focus lands on its title
    /// and one announcement is made." Set once per page in `startPage`.
    @AccessibilityFocusState private var chatFocused: Bool

    enum ClaimState: Equatable { case idle, claiming, claimed, failed }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion || dynamicType.isAccessibilitySize }

    var body: some View {
        if let page = queue.currentPage {
            GeometryReader { proxy in
                ZStack {
                    IronroadStyle.background.ignoresSafeArea()
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || scenePhase != .active)) { context in
                        let elapsed = elapsedMS(now: context.date)
                        pageBody(page, elapsed: elapsed, size: proxy.size)
                    }
                    closeButton(page)
                }
            }
            .transition(.opacity)
            .task(id: page.id) { startPage(page) }
            .onDisappear { hapticPlayer.shutdown() }
            .onChange(of: scenePhase) { _, phase in
                // Rule 6: backgrounding stops particles/haptics at once; on
                // return the page shows settled and does not replay.
                if phase != .active { hapticPlayer.stop(); began = .distantPast }
            }
            .accessibilityIdentifier("phone.diary.celebration")
            .accessibilityAddTraits(.isModal)
        }
    }

    private func elapsedMS(now: Date) -> Int {
        if let previewElapsedMS { return previewElapsedMS }
        guard let began, began != .distantPast else { return 100_000 }
        return max(0, Int(now.timeIntervalSince(began) * 1000))
    }

    private func startPage(_ page: DiaryCelebrationPage) {
        began = Date()
        claimState = .idle
        chatFocused = true
        let beats: [DiaryCelebrationHapticBeat]
        if reduceMotion {
            beats = DiaryCelebrationHaptics.reduceMotionBeats()
        } else {
            switch page {
            case .task(let taskPage):
                beats = DiaryCelebrationHaptics.taskBeats(
                    rowIndex: taskPage.pageNumber - 1, pageCount: taskPage.pageCount,
                    isLastOfSession: taskPage.isSession && taskPage.isLastPage)
            case .tier(let tierPage):
                beats = DiaryCelebrationHaptics.beats(for: tierPage.intensity)
            case .catchUp:
                beats = DiaryCelebrationHaptics.beats(for: .catchUp)
            }
        }
        hapticPlayer.start()
        hapticPlayer.play(beats)
        playCelebrationSound(for: page.intensity)
    }

    /// "Celebration sounds" (Settings, off by default; DESIGN.md §4):
    /// firework-style, never a melody, scaling with the display. A full
    /// recorded/synthesised set through `AVAudioEngine` on an ambient
    /// session is future work; this plays one system sound cue per event,
    /// louder-feeling ids for the bigger moments, which already respects
    /// the silent switch without any code here needing to check it.
    private func playCelebrationSound(for intensity: DiaryCelebrationIntensity) {
        guard soundsEnabled, !reduceMotion else { return }
        let soundID: SystemSoundID
        switch intensity {
        case .task: soundID = 1_057
        case .tier: soundID = 1_005
        case .eliteOrDiary: soundID = 1_025
        case .catchUp: soundID = 1_005
        }
        AudioServicesPlaySystemSound(soundID)
    }

    // MARK: - Page bodies

    @ViewBuilder
    private func pageBody(_ page: DiaryCelebrationPage, elapsed: Int, size: CGSize) -> some View {
        switch page {
        case .task(let taskPage): taskCard(taskPage, elapsed: elapsed, size: size)
        case .tier(let tierPage): tierHero(tierPage, elapsed: elapsed, size: size)
        case .catchUp(let catchUpPage): catchUpHero(catchUpPage, elapsed: elapsed, size: size)
        }
    }

    private func dimOpacity(_ target: Double, elapsed: Int) -> Double {
        reduceMotion ? target : min(target, target * Double(min(elapsed, 320)) / 320)
    }

    // MARK: - Task checklist card

    private func taskCard(_ page: DiaryCelebrationTaskPage, elapsed: Int, size: CGSize) -> some View {
        let buttonsAt = reduceMotion ? 320 : (page.pageNumber == 1 ? 1_250 : 1_100)
        let ticked = reduceMotion || elapsed >= 700
        return ZStack {
            Color.black.opacity(dimOpacity(0.88, elapsed: elapsed))
            VStack(spacing: 14) {
                HStack {
                    Text(DiaryCopy.workoutHeader(page.workoutName))
                        .font(.system(size: 9, weight: .heavy)).tracking(0.6)
                        .foregroundStyle(IronroadStyle.header)
                    Spacer()
                    if page.isSession {
                        Text("\(page.pageNumber) of \(page.pageCount)")
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(IronroadStyle.muted)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(page.rows) { row in
                        checklistRow(row, isTickTarget: row.id == page.tickedRowID, ticked: ticked, size: size)
                    }
                }
                Text(page.chatLine)
                    .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($chatFocused)
                    .accessibilityIdentifier("phone.diary.celebration.chat")
                if let summary = page.summaryLine, reduceMotion || elapsed >= 1_080 {
                    Text(summary).font(.system(size: 13, weight: .semibold)).foregroundStyle(IronroadStyle.levelUp)
                        .accessibilityIdentifier("phone.diary.celebration.summary")
                }
                if reduceMotion || elapsed >= buttonsAt {
                    actionRow(forTask: page)
                    Text(DiaryCopy.taskCardHint).font(.system(size: 11)).foregroundStyle(IronroadStyle.subdued)
                }
            }
            .padding(18)
            .frame(maxWidth: 420)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 10, seed: 9_701, shadow: true)
            .padding(.horizontal, 20)
            .offset(y: reduceMotion ? 0 : -min(18, Double(elapsed) / 100 * 18))

        }
        .contentShape(Rectangle())
        .onTapGesture { if !page.isSession { queue.advance() } }
        // DESIGN.md: "The pop origin is the box's frame, read with a
        // GeometryReader anchor preference" — the ticked row's own tick box
        // reports its centre here, so the pop fires from exactly that box
        // rather than a fixed guess at where the card usually sits.
        .overlayPreferenceValue(TickBoxAnchorKey.self) { anchor in
            if !reduceMotion, let target = page.tickedRowID, page.rows.first(where: { $0.id == target }) != nil {
                GeometryReader { proxy in
                    let origin = anchor.map { proxy[$0] } ?? CGPoint(x: size.width / 2, y: size.height * 0.42)
                    DiaryFireworksView(bursts: DiaryFireworksPlan.taskPop(
                        rowIndex: page.pageNumber - 1, pageCount: page.pageCount,
                        isLastOfSession: page.isSession && page.isLastPage, at: .zero),
                        anchor: origin, previewElapsedMS: elapsed - 700)
                        .frame(width: size.width, height: size.height)
                }
            }
        }
    }

    private func checklistRow(_ row: DiaryCelebrationChecklistRow, isTickTarget: Bool, ticked: Bool, size: CGSize) -> some View {
        let isDone = row.state == .done || (isTickTarget && ticked)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.taskText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(row.state == .upcoming ? IronroadStyle.subdued : IronroadStyle.cream)
                    .strikethrough(isDone, color: IronroadStyle.progress)
                Text(row.rowLabel).font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
                if isDone { Text(row.progressLine).font(.system(size: 10, weight: .semibold)).foregroundStyle(IronroadStyle.levelUp) }
            }
            Spacer(minLength: 4)
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(isDone ? IronroadStyle.progress : IronroadStyle.well)
                    .frame(width: 20, height: 20)
                if isDone {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(IronroadStyle.darkLabel)
                }
            }
            .anchorPreference(key: TickBoxAnchorKey.self, value: .center) { isTickTarget ? $0 : nil }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).stroke(row.state == .current ? IronroadStyle.levelUp : .clear, lineWidth: 2))
        .opacity(row.state == .upcoming ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel(justTicked: isTickTarget))
        .accessibilityIdentifier("phone.diary.celebration.row.\(row.id)")
    }

    private func actionRow(forTask page: DiaryCelebrationTaskPage) -> some View {
        HStack(spacing: 12) {
            if page.isSession && !page.isLastPage {
                Button(DiaryCopy.skipAll, action: queue.closeAll)
                    .buttonStyle(.bordered).tint(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.diary.celebration.skip-all")
                Button(DiaryCopy.nextAction, action: queue.advance)
                    .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                    .accessibilityIdentifier("phone.diary.celebration.next")
            } else {
                Button(DiaryCopy.continueAction, action: queue.advance)
                    .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("phone.diary.celebration.continue")
            }
        }
        .font(IronroadStyle.gameFont(size: 18))
        .frame(minHeight: 44)
    }

    // MARK: - Tier / Elite / diary hero

    /// Fixed distance from the safe area's top edge to the coin's own
    /// centre (kicker text + spacing + half the coin's 72 pt height) — the
    /// content below is pinned to the top rather than centred in the
    /// screen, so this stays true regardless of how much of the later
    /// content (headline, chat, reward, buttons) has appeared yet. DESIGN.md
    /// §1 "Layering": "the bursts are aimed at the empty space between the
    /// kicker ... and the tier bar", i.e. anchored on the coin, not a guess
    /// at the screen's vertical centre.
    private static let heroTopPadding: CGFloat = 64
    private static let heroCoinCenterY: CGFloat = heroTopPadding + 14 + 10 + 36

    private func tierHero(_ page: DiaryCelebrationTierPage, elapsed: Int, size: CGSize) -> some View {
        let dim = page.isDiaryComplete ? 0.95 : 0.93
        let buttonsAt = reduceMotion ? 320 : (page.intensity == .eliteOrDiary ? 3_200 : 2_700)
        let center = CGPoint(x: size.width / 2, y: Self.heroCoinCenterY)
        return ZStack {
            Color.black.opacity(dimOpacity(dim, elapsed: elapsed))

            if !reduceMotion {
                DiaryFireworksView(bursts: DiaryFireworksPlan.bursts(for: page.intensity), anchor: center,
                                   previewElapsedMS: elapsed)
                    .frame(width: size.width, height: size.height)
            } else {
                staticStars(around: center)
            }

            VStack(spacing: 10) {
                Text(page.diaryName.uppercased())
                    .font(.system(size: 11, weight: .heavy)).tracking(1.1).foregroundStyle(IronroadStyle.header)
                coinGlyph(gold: page.tier == .elite || page.isDiaryComplete)
                    .frame(width: 72, height: 72)
                    .scaleEffect(reduceMotion || elapsed >= 180 ? 1 : 0.4)
                if reduceMotion || elapsed >= 1_150 {
                    Text(page.headline).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("phone.diary.celebration.headline")
                }
                if reduceMotion || elapsed >= 1_250 {
                    VStack(spacing: 4) {
                        Text(page.chatLine).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.center)
                        if let second = page.secondChatLine { Text(second).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.cream) }
                    }
                    .accessibilityFocused($chatFocused)
                    .accessibilityIdentifier("phone.diary.celebration.chat")
                }
                if let lastTask = page.lastTaskText, reduceMotion || elapsed >= 2_150 {
                    Text(lastTask).font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
                }
                if reduceMotion || elapsed >= 2_350 {
                    rewardSlot(items: page.rewardItems, claimed: claimState == .claimed || page.alreadyClaimed)
                }
                if reduceMotion || elapsed >= buttonsAt {
                    heroActions(diary: page.diaryID, tier: page.tier, alreadyClaimed: page.alreadyClaimed)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, Self.heroTopPadding)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func catchUpHero(_ page: DiaryCelebrationCatchUpPage, elapsed: Int, size: CGSize) -> some View {
        ZStack {
            Color.black.opacity(dimOpacity(0.93, elapsed: elapsed))
            if !reduceMotion {
                DiaryFireworksView(bursts: DiaryFireworksPlan.bursts(for: .catchUp),
                                   anchor: CGPoint(x: size.width / 2, y: size.height * 0.3), previewElapsedMS: elapsed)
                    .frame(width: size.width, height: size.height)
            }
            VStack(spacing: 14) {
                Text("SEVERAL DIARIES ADVANCED").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($chatFocused)
                ForEach(page.items) { item in
                    HStack {
                        Text("\(item.diaryName) · \(DiaryCopy.tierName(item.tier))")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(IronroadStyle.cream)
                        Spacer()
                        if item.alreadyClaimed || claimState == .claimed {
                            Text(DiaryCopy.claimed).font(.system(size: 12)).foregroundStyle(IronroadStyle.levelUp)
                        }
                    }
                    .padding(8).stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5,
                                             seed: 4_820 + UInt64(abs(item.id.hashValue) % 5_000))
                }
                if reduceMotion || elapsed >= 800 {
                    Button(DiaryCopy.claimAll) { Task { await claimAll(page) } }
                        .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                        .accessibilityIdentifier("phone.diary.celebration.claim-all")
                    Button(DiaryCopy.continueAction, action: queue.advance)
                        .buttonStyle(.bordered).tint(IronroadStyle.muted)
                        .accessibilityIdentifier("phone.diary.celebration.continue")
                }
            }
            .padding(20).frame(maxWidth: 460)
        }
    }

    private func coinGlyph(gold: Bool) -> some View {
        Circle().fill(gold ? IronroadStyle.levelUp : IronroadStyle.phoneBronze)
            .overlay(Circle().stroke(IronroadStyle.cream.opacity(0.5), lineWidth: 2))
            .accessibilityHidden(true)
    }

    private func staticStars(around center: CGPoint) -> some View {
        ZStack {
            ForEach(0..<6, id: \.self) { index in
                let angle = Double(index) / 6 * 2 * .pi
                Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(IronroadStyle.levelUp)
                    .position(x: center.x + cos(angle) * 90, y: center.y + sin(angle) * 90)
            }
        }
        .accessibilityHidden(true)
    }

    private func rewardSlot(items: [DiaryRewardItemPayload], claimed: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 6).fill(IronroadStyle.well)
                            .frame(width: 46, height: 46)
                            .overlay { if claimed { RewardLightView(isOpen: true, reduceMotion: reduceMotion) } }
                        Text(item.name).font(.system(size: 9)).foregroundStyle(IronroadStyle.muted).lineLimit(1)
                    }
                }
            }
            switch claimState {
            case .claiming: Text(DiaryCopy.claiming).font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
            case .claimed: Text(claimed ? DiaryCopy.inYourInventory : "").font(.system(size: 11)).foregroundStyle(IronroadStyle.levelUp)
            case .failed: Text(DiaryCopy.claimOfflineMessage).font(.system(size: 11)).foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
            case .idle: if claimed { Text(DiaryCopy.inYourInventory).font(.system(size: 11)).foregroundStyle(IronroadStyle.levelUp) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func heroActions(diary: DiaryID, tier: DiaryTier, alreadyClaimed: Bool) -> some View {
        VStack(spacing: 8) {
            if claimState == .claimed || alreadyClaimed || claimState == .failed {
                Button(DiaryCopy.continueAction, action: queue.advance)
                    .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("phone.diary.celebration.continue")
            } else {
                Button(claimState == .claiming ? DiaryCopy.claiming : DiaryCopy.claimNow) {
                    Task { await claim(diary: diary, tier: tier) }
                }
                .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                .disabled(claimState == .claiming)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("phone.diary.celebration.claim-now")
                Button(DiaryCopy.seeDiary, action: queue.advance)
                    .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.diary.celebration.see-diary")
            }
        }
        .font(IronroadStyle.gameFont(size: 18))
        .frame(minHeight: 44)
    }

    private func closeButton(_ page: DiaryCelebrationPage) -> some View {
        VStack {
            HStack {
                Spacer()
                Button(action: queue.closeAll) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(IronroadStyle.cream)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(DiaryCopy.closeCelebration(isSession: queue.isSession))
                .accessibilityIdentifier("phone.diary.celebration.close")
            }
            Spacer()
        }
        .padding(.horizontal, 8).padding(.top, 4)
    }

    // MARK: - Claim

    private func claim(diary: DiaryID, tier: DiaryTier) async {
        claimState = .claiming
        let success = await diaries.claimForCelebration(diary: diary, tier: tier)
        hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
        claimState = success ? .claimed : .failed
    }

    private func claimAll(_ page: DiaryCelebrationCatchUpPage) async {
        claimState = .claiming
        var allSucceeded = true
        for item in page.items where !item.alreadyClaimed {
            let ok = await diaries.claimForCelebration(diary: item.diaryID, tier: item.tier)
            allSucceeded = allSucceeded && ok
        }
        hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
        claimState = allSucceeded ? .claimed : .failed
    }
}

/// The checklist's currently-ticking row reports its tick box's centre here,
/// so the task pop can fire from that exact point (DESIGN.md: "The pop
/// origin is the box's frame, read with a GeometryReader anchor preference").
private struct TickBoxAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGPoint>? { nil }
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = nextValue() ?? value
    }
}
