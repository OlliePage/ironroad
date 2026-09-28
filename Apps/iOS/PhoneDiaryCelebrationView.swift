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
    /// The tier/Elite/diary hero's coin, in the hero's own coordinate space
    /// — read live from the coin's real layout via `HeroCoinFrameKey`
    /// (coordinator review, 28 Sep) so the fireworks aim at wherever the
    /// coin actually sits, not a guessed fixed point, regardless of how the
    /// surrounding content (bar, chat banner, reward slot) has grown.
    @State private var heroCoinFrame: CGRect = .zero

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
            // The `phone.root` pattern (PhoneRootScreen.swift): without
            // `.contain`, XCUITest could not find `phone.diary.celebration
            // .close`/`.next` by identifier even though the screen rendered
            // correctly (unresolved at the time, coordinator review 28 Sep
            // point 10 — since fixed here rather than left as a known
            // XCUITest-harness quirk).
            .accessibilityElement(children: .contain)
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
        heroCoinFrame = .zero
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

    private func tierHero(_ page: DiaryCelebrationTierPage, elapsed: Int, size: CGSize) -> some View {
        let dim = page.isDiaryComplete ? 0.95 : 0.93
        let buttonsAt = reduceMotion ? 320 : (page.intensity == .eliteOrDiary ? 3_200 : 2_700)
        // DESIGN.md §1 "Layering": "the bursts are aimed at the empty space
        // between the kicker ... and the tier bar" — anchored on the coin's
        // own live position (coordinator review, 28 Sep), read via
        // `HeroCoinFrameKey` below, not a guessed fixed point. Falls back to
        // a reasonable fraction of the screen only for the one frame before
        // the coin has reported its layout.
        let coinCenter = heroCoinFrame == .zero
            ? CGPoint(x: size.width / 2, y: size.height * 0.34)
            : CGPoint(x: heroCoinFrame.midX, y: heroCoinFrame.midY)
        return ZStack {
            Color.black.opacity(dimOpacity(dim, elapsed: elapsed))

            if !reduceMotion {
                DiaryFireworksView(bursts: DiaryFireworksPlan.bursts(for: page.intensity), anchor: coinCenter,
                                   previewElapsedMS: elapsed)
                    .frame(width: size.width, height: size.height)
            } else {
                staticStars(around: coinCenter)
            }

            VStack(spacing: 12) {
                Text(page.diaryName.uppercased())
                    .font(.system(size: 11, weight: .heavy)).tracking(1.1).foregroundStyle(IronroadStyle.header)
                    .accessibilityIdentifier("phone.diary.celebration.kicker")

                coinEmblem(page: page, elapsed: elapsed)
                    .frame(width: 84, height: 84)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: HeroCoinFrameKey.self,
                                               value: proxy.frame(in: .named("diaryCelebrationHero")))
                    })

                if reduceMotion || elapsed >= 420 {
                    tierBar(page: page, elapsed: elapsed)
                }
                if reduceMotion || elapsed >= 1_150 {
                    Text(page.headline).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("phone.diary.celebration.headline")
                }
                if reduceMotion || elapsed >= 1_250 {
                    chatBanner(page: page, elapsed: elapsed)
                }
                if let lastTask = page.lastTaskText, reduceMotion || elapsed >= 2_150 {
                    Text(lastTask).font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.center)
                }
                if reduceMotion || elapsed >= 2_350 {
                    rewardSlot(items: page.rewardItems, claimed: claimState == .claimed || page.alreadyClaimed,
                              goldEdge: page.intensity == .eliteOrDiary)
                }
                if reduceMotion || elapsed >= buttonsAt {
                    heroActions(diary: page.diaryID, tier: page.tier, alreadyClaimed: page.alreadyClaimed)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 420)
        }
        .coordinateSpace(name: "diaryCelebrationHero")
        .onPreferenceChange(HeroCoinFrameKey.self) { frame in
            guard let frame, frame != .zero else { return }
            heroCoinFrame = frame
        }
    }

    private func coinEmblem(page: DiaryCelebrationTierPage, elapsed: Int) -> some View {
        let gold = page.tier == .elite || page.isDiaryComplete
        let glowOn = reduceMotion || elapsed >= 1_010
        return ZStack {
            if glowOn {
                rays(gold: gold, elapsed: elapsed)
                Ellipse()
                    .fill(RadialGradient(colors: [IronroadStyle.levelUp.opacity(0.55), .clear],
                                         center: .center, startRadius: 4, endRadius: 62))
                    .blendMode(.plusLighter)
            }
            Circle().fill(gold ? IronroadStyle.levelUp : IronroadStyle.phoneBronze)
            Circle().stroke(gold ? IronroadStyle.figure : IronroadStyle.cream.opacity(0.55), lineWidth: gold ? 3 : 2)
            Image(systemName: DiarySymbol.name(for: page.icon))
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(IronroadStyle.darkLabel)
        }
        .scaleEffect(reduceMotion || elapsed >= 180 ? 1 : 0.4)
        .accessibilityHidden(true)
    }

    /// Slowly turning gold rays behind the coin (DESIGN.md §3, "1010 Glow
    /// and slowly turning gold rays behind the coin"). Driven by the same
    /// `elapsed` the parent's own `TimelineView` already computes, rather
    /// than owning a second independent one — the celebration screen had
    /// three running at once (this, the parent, `RewardLightView`'s), which
    /// was the single biggest avoidable cost once particles were addressed
    /// (coordinator review 28 Sep, should-fix 9).
    private func rays(gold: Bool, elapsed: Int) -> some View {
        let turn = reduceMotion ? 0 : Double(elapsed).truncatingRemainder(dividingBy: 24_000) / 24_000
        return ZStack {
            ForEach(0..<8, id: \.self) { index in
                Rectangle()
                    .fill((gold ? IronroadStyle.levelUp : IronroadStyle.phoneBronze).opacity(0.35))
                    .frame(width: 3, height: 130)
                    .rotationEffect(.degrees(Double(index) * 45))
            }
        }
        .rotationEffect(.degrees(turn * 360))
        .blendMode(.plusLighter)
    }

    /// The diary's own four-segment tier bar, reused from the Achievements
    /// list (`DiaryProgressBarView`, coordinator review 28 Sep): the just-
    /// finished tier shows one task short of done (orange) until the 1000 ms
    /// beat, then flips to done (green); a whole diary's rim turns gold at
    /// 1480 ms (DESIGN.md §3).
    private func tierBar(page: DiaryCelebrationTierPage, elapsed: Int) -> some View {
        let segmentDone = reduceMotion || elapsed >= 1_000
        let markers = page.tierMarkers.map { marker -> DiaryTierMarker in
            guard marker.id == page.tier, !segmentDone else { return marker }
            let almost = max(0, marker.taskCount - 1)
            return DiaryTierMarker(id: marker.id, kind: almost > 0 ? .partial : .notStarted,
                                   label: marker.label, completedCount: almost, taskCount: marker.taskCount)
        }
        let goldRim = page.isDiaryComplete && (reduceMotion || elapsed >= 1_480)
        return DiaryProgressBarView(markers: markers, height: 14)
            .frame(maxWidth: 260)
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(goldRim ? IronroadStyle.levelUp : .clear, lineWidth: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(barAccessibilityLabel(page: page, markers: markers))
            .accessibilityIdentifier("phone.diary.celebration.bar")
    }

    private func barAccessibilityLabel(page: DiaryCelebrationTierPage, markers: [DiaryTierMarker]) -> String {
        let phrases = markers.map {
            DiaryCopy.tierPhrase($0.id, isComplete: $0.kind == .done, completed: $0.completedCount, total: $0.taskCount)
        }
        return "\(page.diaryName) Diary progress: " + phrases.joined(separator: ", ")
    }

    /// The OSRS-style chat banner: a bordered parchment box with the line
    /// typed out a letter at a time (DESIGN.md §3, "~10 ms a letter"),
    /// matching the prototype rather than plain centred text (coordinator
    /// review, 28 Sep).
    private func chatBanner(page: DiaryCelebrationTierPage, elapsed: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(typedText(page.chatLine, startAt: 1_250, elapsed: elapsed))
                .font(IronroadStyle.gameFont(size: 16))
            if let second = page.secondChatLine {
                Text(typedText(second, startAt: 2_150, elapsed: elapsed))
                    .font(IronroadStyle.gameFont(size: 14))
            }
        }
        .foregroundStyle(Self.chatInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 4).fill(Self.chatParchment)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(IronroadStyle.phoneBronze, lineWidth: 3))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.chatLine + (page.secondChatLine.map { " " + $0 } ?? ""))
        .accessibilityFocused($chatFocused)
        .accessibilityIdentifier("phone.diary.celebration.chat")
    }

    private static let chatParchment = Color(red: 0.86, green: 0.78, blue: 0.58)
    private static let chatInk = Color(red: 0.16, green: 0.12, blue: 0.08)

    private func typedText(_ full: String, startAt: Int, elapsed: Int) -> String {
        guard !reduceMotion else { return full }
        let charsElapsed = max(0, (elapsed - startAt) / 10)
        guard charsElapsed < full.count else { return full }
        return String(full.prefix(charsElapsed))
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
                Text(DiaryCopy.severalDiariesAdvanced).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure)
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
                    Button(DiaryCopy.claimAll) {
                        claimState = .claiming
                        Task { await claimAll(page) }
                    }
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

    private func rewardSlot(items: [DiaryRewardItemPayload], claimed: Bool, goldEdge: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    VStack(spacing: 2) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6).fill(IronroadStyle.well)
                            if claimed { RewardLightView(isOpen: true, reduceMotion: reduceMotion) }
                            ItemArtwork(itemID: ItemID(rawValue: item.itemID)).padding(9)
                        }
                        .frame(width: 54, height: 54)
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(goldEdge ? IronroadStyle.levelUp : IronroadStyle.phoneBronze, lineWidth: goldEdge ? 2 : 1))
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
                    // Set synchronously, in the tap's own closure, not
                    // inside the awaited `claim` — a `Task { await ... }`
                    // does not run its first line until the next MainActor
                    // turn, so two fast taps could both read `claimState`
                    // as not-yet-`.claiming` and both call the claim
                    // (coordinator review 28 Sep, should-fix 7).
                    claimState = .claiming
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

    /// `attempt` bounds the quiet retry when another claim of the same
    /// tier is already in flight (should-fix 7: "treat already in flight as
    /// in-flight, never as offline") — capped rather than recursing forever
    /// if the in-flight call never resolves.
    private func claim(diary: DiaryID, tier: DiaryTier, attempt: Int = 0) async {
        claimState = .claiming
        switch await diaries.claimForCelebration(diary: diary, tier: tier) {
        case .succeeded:
            hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
            claimState = .claimed
        case .failed:
            hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
            claimState = .failed
        case .inFlight where attempt < 5:
            try? await Task.sleep(for: .milliseconds(600))
            await claim(diary: diary, tier: tier, attempt: attempt + 1)
        case .inFlight:
            hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
            claimState = .failed
        }
    }

    private func claimAll(_ page: DiaryCelebrationCatchUpPage) async {
        claimState = .claiming
        var allSucceeded = true
        for item in page.items where !item.alreadyClaimed {
            var outcome = await diaries.claimForCelebration(diary: item.diaryID, tier: item.tier)
            var attempt = 0
            while outcome == .inFlight, attempt < 5 {
                try? await Task.sleep(for: .milliseconds(600))
                outcome = await diaries.claimForCelebration(diary: item.diaryID, tier: item.tier)
                attempt += 1
            }
            allSucceeded = allSucceeded && outcome == .succeeded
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

/// The tier/Elite/diary hero's coin reports its own frame here (in the
/// `"diaryCelebrationHero"` named coordinate space), read back via
/// `.onPreferenceChange` into `heroCoinFrame` rather than an
/// `overlayPreferenceValue`/`backgroundPreferenceValue`, since the fireworks
/// must render behind the coin/text (DESIGN.md §1) while the coin itself
/// renders in front — two different z-positions no single preference-value
/// insertion point can produce, but plain `@State` can.
private struct HeroCoinFrameKey: PreferenceKey {
    static var defaultValue: CGRect? { nil }
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}
