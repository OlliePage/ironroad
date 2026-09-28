import AudioToolbox
import IronroadCore
import SwiftUI

/// The diary celebration's full-screen cover (nt-diary-celebration,
/// DESIGN.md), drawn to match the approved pixel-art prototype
/// (`diary-celebration-design-0928/prototype.html`) element for element:
/// the pixel crest, the seamed tier bar, the parchment chat box, stone
/// tile buttons, Pixelify Sans throughout, and the prototype's fireworks.
/// One view handles all three page kinds — task checklist card,
/// tier/Elite/diary hero, and the more-than-three-tiers catch-up page —
/// since they share the dim, coin, fireworks and action-row layers
/// (DESIGN.md §1 "Layering"). `PhoneRootScreen` presents this as a
/// `fullScreenCover(isPresented: $queue.isPresenting)`.
///
/// Positions follow the prototype's 390 × 844 stage: the hero body starts
/// 100 pt from the top of the screen, the task card 148 pt, the cross 50 pt,
/// and every time below is a beat from the prototype's beat sheets
/// (0 ms = the dim starts).
struct PhoneDiaryCelebrationView: View {
    @ObservedObject var queue: PhoneDiaryCelebrationQueue
    @ObservedObject var diaries: PhoneDiaryStore
    var reduceMotionOverride: Bool? = nil
    /// A fixed instant for DEBUG review screenshots; nil drives from real time.
    var previewElapsedMS: Int? = nil
    /// Review screens only: stands in for the diary claim so the chest's
    /// full open can be seen without a server.
    var claimOverride: ((DiaryID, DiaryTier) async -> PhoneDiaryStore.CelebrationClaimOutcome)? = nil
    /// Review screens only: the chest shows as opened this long ago.
    var previewChestOpenedAgoMS: Int? = nil

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("diaryCelebrationSoundsEnabled") private var soundsEnabled = false

    @State private var began: Date?
    @State private var claimState: ClaimState = .idle
    /// The celebration-clock instant the claim succeeded, which starts the
    /// lamp's hop into the Inventory satchel.
    @State private var claimedAtMS: Double?
    /// When a claim failed, for the shut chest's small shake.
    @State private var failedAtMS: Double?
    /// A tap jumped the page to its settled state: the fireworks are gone.
    @State private var skipped = false
    @State private var hapticPlayer = DiaryCelebrationHapticPlayer()
    /// DESIGN.md §5: "The celebration is a modal: focus lands on its title
    /// and one announcement is made." Set once per page in `startPage`.
    @AccessibilityFocusState private var chatFocused: Bool
    /// Where the coin, the ticking row's box and the reward wells actually
    /// sit, read from their live layout so the fireworks fire from them.
    @State private var anchors = CelebrationAnchors()
    @State private var fireworks = FireworksCache()
    /// Set once the page has nothing left to animate (the fireworks and
    /// embers are spent and the page has settled), so the timeline stops
    /// redrawing a still screen at 60 fps. A claim wakes it again.
    @State private var timelinePaused = false
    /// The task card checklist's natural height, so its scroll view hugs
    /// the rows instead of stretching.
    @State private var checklistHeight: CGFloat = 0

    enum ClaimState: Equatable { case idle, claiming, claimed, failed }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion || dynamicType.isAccessibilitySize }

    var body: some View {
        if let page = queue.currentPage {
            GeometryReader { safe in
                let safeTop = safe.safeAreaInsets.top
                GeometryReader { full in
                    ZStack(alignment: .topLeading) {
                        IronroadStyle.background
                        TimelineView(.animation(minimumInterval: 1.0 / 60,
                                                paused: timelinePaused || previewElapsedMS != nil || scenePhase != .active)) { context in
                            let elapsed = elapsedMS(now: context.date)
                            pageBody(page, elapsed: elapsed, size: full.size, safeTop: safeTop)
                                .onChange(of: elapsed >= pauseAfterMS(page)) { _, done in
                                    if done { timelinePaused = true }
                                }
                        }
                        closeButton(safeTop: safeTop, width: full.size.width)
                    }
                    .frame(width: full.size.width, height: full.size.height)
                    .coordinateSpace(name: CelebrationAnchors.space)
                    .onPreferenceChange(CelebrationAnchorKey.self) { value in
                        if value != anchors.frames { anchors.frames = value }
                    }
                }
                .ignoresSafeArea()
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
            // .close`/`.next` by identifier even though the screen rendered.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("phone.diary.celebration")
            .accessibilityAddTraits(.isModal)
        }
    }

    private func elapsedMS(now: Date) -> Double {
        if let previewElapsedMS { return Double(previewElapsedMS) }
        guard let began, began != .distantPast else { return 100_000 }
        return max(0, now.timeIntervalSince(began) * 1000)
    }

    /// When the page has nothing left to move: Reduce Motion's three fades
    /// are done by 320 ms; otherwise the page has settled and its last
    /// ember has faded, and any claim animation has played out.
    private func pauseAfterMS(_ page: DiaryCelebrationPage) -> Double {
        if reduceMotion { return 400 + (claimedAtMS.map { $0 + 100 } ?? 0) }
        let settle: Double
        switch page {
        case .task(let taskPage): settle = TaskTimes(later: taskPage.pageNumber > 1).actions + 400
        case .tier(let tierPage): settle = HeroTimes(tierPage).settled + 900
        case .catchUp: settle = 1_200
        }
        return max(settle, skipped ? 0 : fireworks.endMS, (claimedAtMS ?? 0) + 3_000, (failedAtMS ?? 0) + 600)
    }

    private func currentElapsed() -> Double { elapsedMS(now: Date()) }

    /// When the page has finished arriving.
    private func settleMS(_ page: DiaryCelebrationPage) -> Double {
        switch page {
        case .task(let taskPage): TaskTimes(later: taskPage.pageNumber > 1).actions
        case .tier(let tierPage): HeroTimes(tierPage).settled
        case .catchUp: 800
        }
    }

    /// A tap anywhere during the animation jumps to the settled state at
    /// once (DESIGN.md §2): the fireworks and the rest of the haptic
    /// pattern stop. Returns false when there was nothing to skip.
    @discardableResult
    private func skipToSettled(_ page: DiaryCelebrationPage) -> Bool {
        guard previewElapsedMS == nil, !reduceMotion else { return false }
        let settle = settleMS(page)
        guard currentElapsed() < settle else { return false }
        began = Date().addingTimeInterval(-settle / 1000)
        skipped = true
        timelinePaused = false
        hapticPlayer.stop()
        return true
    }

    private func startPage(_ page: DiaryCelebrationPage) {
        began = Date()
        claimState = .idle
        claimedAtMS = nil
        failedAtMS = nil
        skipped = false
        timelinePaused = false
        if let previewChestOpenedAgoMS, let previewElapsedMS {
            claimState = .claimed
            claimedAtMS = Double(previewElapsedMS - previewChestOpenedAgoMS)
        }
        chatFocused = true
        let beats: [DiaryCelebrationHapticBeat]
        if reduceMotion {
            beats = DiaryCelebrationHaptics.reduceMotionBeats()
        } else {
            switch page {
            case .task(let taskPage):
                beats = DiaryCelebrationHaptics.taskBeats(
                    rowIndex: taskPage.pageNumber - 1, pageCount: taskPage.pageCount,
                    isLastOfSession: taskPage.isSession && taskPage.isLastPage,
                    startMS: Int(TaskTimes(later: taskPage.pageNumber > 1).pop))
            case .tier(let tierPage):
                beats = DiaryCelebrationHaptics.beats(for: tierPage.intensity, timeline: HeroTimes(tierPage).timeline)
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
    /// which already respects the silent switch.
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
    private func pageBody(_ page: DiaryCelebrationPage, elapsed: Double, size: CGSize, safeTop: CGFloat) -> some View {
        switch page {
        case .task(let taskPage): taskCard(taskPage, elapsed: elapsed, size: size, safeTop: safeTop)
        case .tier(let tierPage): tierHero(tierPage, elapsed: elapsed, size: size, safeTop: safeTop)
        case .catchUp(let catchUpPage): catchUpHero(catchUpPage, elapsed: elapsed, size: size, safeTop: safeTop)
        }
    }

    private func dim(_ target: Double, elapsed: Double) -> some View {
        CelebrationPalette.dim.opacity(target * Motion.linear(elapsed, from: 0, duration: reduceMotion ? 100 : 220))
    }

    /// Reduce Motion (DESIGN.md §5): opacity fades only, in three steps
    /// inside 320 ms — group 0 the kicker and coin, group 1 the bar and
    /// headline, group 2 everything else.
    private func fade(_ elapsed: Double, group: Int) -> Double {
        Motion.linear(elapsed, from: Double(group) * 110, duration: 100)
    }

    /// `.el` reveal: opacity over 220 ms, rising 8 pt with a small overshoot.
    private func reveal(_ elapsed: Double, at start: Double, group: Int = 2) -> (opacity: Double, offset: CGFloat) {
        if reduceMotion { return (fade(elapsed, group: group), 0) }
        let opacity = Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: start, duration: 220))
        let rise = Motion.bezier(0.2, 0.9, 0.3, 1.25, Motion.linear(elapsed, from: start, duration: 260))
        return (opacity, CGFloat(8 * (1 - rise)))
    }

    private func shown(_ elapsed: Double, at start: Double) -> Bool { reduceMotion || elapsed >= start }

    // MARK: - Task checklist card

    /// The card's beats, from `DiaryCelebrationTaskTimeline`.
    private struct TaskTimes {
        let timeline: DiaryCelebrationTaskTimeline
        init(later: Bool) { timeline = .init(isLaterPage: later) }
        var card: Double { Double(timeline.card) }
        var list: Double { Double(timeline.list) }
        var coin: Double { Double(timeline.coin) }
        var grow: Double { Double(timeline.grow) }
        var growDuration: Double { Double(timeline.growDuration) }
        var chat: Double { Double(timeline.chat) }
        var tick: Double { Double(timeline.tick) }
        var pop: Double { Double(timeline.pop) }
        var progress: Double { Double(timeline.progress) }
        var summary: Double { Double(timeline.summary) }
        var actions: Double { Double(timeline.actions) }
    }

    private func taskCard(_ page: DiaryCelebrationTaskPage, elapsed: Double, size: CGSize, safeTop: CGFloat) -> some View {
        let later = page.pageNumber > 1
        let times = TaskTimes(later: later)
        let current = page.rows.first { $0.id == page.tickedRowID } ?? page.rows.first
        let info = current.map { diaryInfo(forTaskID: $0.id) }
        let glyph = PixelSprite.glyph(forDiaryIcon: info?.icon ?? "book")
        let cardReveal = later ? (opacity: 1.0, offset: CGFloat(0)) : cardRise(elapsed, at: times.card)
        let listReveal = later ? (opacity: 1.0, offset: CGFloat(0)) : reveal(elapsed, at: times.list, group: 1)
        let top = max(148, safeTop + 86)
        return ZStack(alignment: .topLeading) {
            dim(0.88, elapsed: elapsed)
            VStack(spacing: 10) {
                workoutHeader(page)
                    .opacity(listReveal.opacity).offset(y: listReveal.offset)
                HStack(spacing: 12) {
                    crest(glyph: glyph, gold: false, scale: 2, elapsed: elapsed, at: times.coin, drop: false)
                        .opacity(later || !reduceMotion ? 1 : fade(elapsed, group: 0))
                        .frame(width: 72, height: 72)
                        .overlay { if reduceMotion { staticStars(wrap: 72).opacity(fade(elapsed, group: 0)) } }
                        .reportFrame(CelebrationAnchors.coin)
                    VStack(alignment: .leading, spacing: 7) {
                        if let current {
                            Text("\(current.diaryName.uppercased()) DIARY · \(DiaryCopy.tierName(current.tier).uppercased())")
                                .font(IronroadStyle.celebrationFont(size: 13)).tracking(1.5)
                                .foregroundStyle(CelebrationPalette.cream)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .opacity(later ? 1 : reveal(elapsed, at: times.coin, group: 0).opacity)
                                .accessibilityIdentifier("phone.diary.celebration.kicker")
                            taskBar(page: page, row: current, info: info, elapsed: elapsed, times: times)
                                .opacity(later ? 1 : reveal(elapsed, at: times.coin, group: 1).opacity)
                        }
                    }
                    .frame(maxWidth: 320, alignment: .leading)
                }
                // The checklist scrolls inside the card when the card would
                // not otherwise fit (an SE-sized phone, large Dynamic Type,
                // a collapsed visit of more than three tasks), so Next and
                // Skip all stay on screen. It hugs its rows when they fit.
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 6) {
                        ForEach(Array(page.rows.enumerated()), id: \.element.id) { index, row in
                            checklistRow(row, index: index, page: page, elapsed: elapsed, times: times)
                        }
                    }
                    .padding(6)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: ChecklistHeightKey.self, value: proxy.size.height)
                    })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: checklistHeight > 0 ? checklistHeight : nil)
                .padding(-6)
                .layoutPriority(-1)
                .onPreferenceChange(ChecklistHeightKey.self) { height in
                    if abs(height - checklistHeight) > 0.5 { checklistHeight = height }
                }
                .opacity(listReveal.opacity).offset(y: listReveal.offset)
                chatBox(lines: [(page.chatLine, times.chat)], minHeight: 0, elapsed: elapsed, revealAt: times.chat)
                if let summary = page.summaryLine {
                    let r = reveal(elapsed, at: times.summary)
                    Text(summary).font(IronroadStyle.celebrationFont(size: 14)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.greenHi)
                        .opacity(r.opacity).offset(y: r.offset)
                        .accessibilityIdentifier("phone.diary.celebration.summary")
                } else {
                    Color.clear.frame(height: 0)
                }
                Color.clear.frame(height: 16)
                taskActions(page: page, elapsed: elapsed, at: times.actions)
                    .padding(.top, 2)
                if !page.isSession {
                    let r = reveal(elapsed, at: times.actions)
                    Text(DiaryCopy.taskCardHint.uppercased())
                        .font(IronroadStyle.celebrationFont(size: 12)).tracking(1)
                        .foregroundStyle(CelebrationPalette.hint)
                        .opacity(r.opacity).offset(y: r.offset)
                }
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 14)
            .background(CelebrationPalette.card)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(CelebrationPalette.bronze, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .background(RoundedRectangle(cornerRadius: 8).fill(CelebrationPalette.outerRing).padding(-2))
            .shadow(color: .black.opacity(0.65), radius: 20, y: 14)
            .padding(.horizontal, 12)
            .frame(width: size.width)
            .frame(maxHeight: max(200, size.height - top - max(20, safeBottom(size: size, safeTop: safeTop))), alignment: .top)
            .opacity(cardReveal.opacity)
            .offset(y: top + cardReveal.offset)

            if !reduceMotion, !skipped, let script = taskScript(page, size: size) {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: true)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !skipToSettled(.task(page)), !page.isSession { queue.advance() }
        }
    }

    /// Room kept under the card: the home indicator on Face ID phones.
    private func safeBottom(size: CGSize, safeTop: CGFloat) -> CGFloat { safeTop > 24 ? 34 : 16 }

    /// The card rises 18 pt into place (`#body.card.el`).
    private func cardRise(_ elapsed: Double, at start: Double) -> (opacity: Double, offset: CGFloat) {
        if reduceMotion { return (fade(elapsed, group: 0), 0) }
        let opacity = Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: start, duration: 220))
        let rise = Motion.bezier(0.2, 0.9, 0.3, 1.25, Motion.linear(elapsed, from: start, duration: 260))
        return (opacity, CGFloat(18 * (1 - rise)))
    }

    private func workoutHeader(_ page: DiaryCelebrationTaskPage) -> some View {
        HStack {
            Text(DiaryCopy.workoutHeader(page.workoutName))
                .font(IronroadStyle.celebrationFont(size: 12)).tracking(1.5)
                .foregroundStyle(CelebrationPalette.header)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            if page.isSession {
                HStack(spacing: 6) {
                    ForEach(1...page.pageCount, id: \.self) { number in
                        Rectangle()
                            .fill(number == page.pageNumber ? CelebrationPalette.gold
                                  : number < page.pageNumber ? CelebrationPalette.pipPast : CelebrationPalette.empty)
                            .frame(width: 9, height: 9)
                            .overlay(Rectangle().strokeBorder(CelebrationPalette.seam, lineWidth: 1))
                    }
                    Text("\(page.pageNumber) of \(page.pageCount)")
                        .font(IronroadStyle.celebrationFont(size: 12)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.cream)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(minHeight: 16)
    }

    private func checklistRow(_ row: DiaryCelebrationChecklistRow, index: Int, page: DiaryCelebrationTaskPage,
                              elapsed: Double, times: TaskTimes) -> some View {
        let isTarget = row.id == page.tickedRowID
        let isDone = row.state == .done || (isTarget && shown(elapsed, at: times.tick))
        let showsProgress = row.state == .done || (isTarget && shown(elapsed, at: times.progress))
        let isCurrent = row.state == .current
        let info = diaryInfo(forTaskID: row.id)
        let tickAge = elapsed - times.tick
        let boxScale = isTarget && !reduceMotion && tickAge >= 0 && tickAge < 300
            ? Motion.keyframes(Motion.bezier(0, 0, 0.58, 1, tickAge / 300), [(0, 0.6), (0.55, 1.3), (1, 1)]) : 1
        let ringProgress = isTarget && !reduceMotion && tickAge >= 0 && tickAge < 500 ? tickAge / 500 : nil
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 9) {
                DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: info.icon), gold: false, scale: 1)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.taskText)
                        .font(IronroadStyle.celebrationFont(size: 14))
                        .foregroundStyle(isDone ? CelebrationPalette.muted : CelebrationPalette.cream)
                        .strikethrough(isDone, color: CelebrationPalette.strike)
                        // CSS lines here are 18.5 pt apart (the row's
                        // 16 pt strut sets the line box, not the 14 pt text).
                        .lineSpacing(2.6)
                        .padding(.vertical, 1)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.rowLabel)
                        .font(IronroadStyle.celebrationFont(size: 11)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.header)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                tickBox(done: isDone)
                    .scaleEffect(boxScale)
                    .frame(width: 26)
                    .reportFrame(isTarget ? CelebrationAnchors.box : nil)
            }
            if showsProgress {
                progressLine(row.progressLine)
                    .padding(.leading, 45)
            }
        }
        // CSS padding 7 × 8 inside a 1 pt border.
        .padding(.vertical, 8).padding(.horizontal, 9)
        .background(isCurrent ? CelebrationPalette.rowCurrent : CelebrationPalette.row)
        .overlay(RoundedRectangle(cornerRadius: 4)
            .strokeBorder(isCurrent ? CelebrationPalette.gold : CelebrationPalette.rowBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .background {
            if let ringProgress {
                RoundedRectangle(cornerRadius: 4 + 6 * ringProgress)
                    .fill(CelebrationPalette.greenHi.opacity(0.9 * (1 - ringProgress)))
                    .padding(-6 * ringProgress)
            }
        }
        .opacity(row.state == .upcoming ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel(justTicked: isTarget))
        .accessibilityIdentifier("phone.diary.celebration.row.\(row.id)")
    }

    /// "4 of 6 medium · 2 more for the Standard Lamp": the count in muted
    /// text, the chase after the dot in gold (`.tp .chase`).
    private func progressLine(_ line: String) -> some View {
        let parts = line.components(separatedBy: " · ")
        let text: Text
        if parts.count >= 2 {
            text = Text(parts[0] + " · ").foregroundColor(CelebrationPalette.muted)
                + Text(parts.dropFirst().joined(separator: " · ")).foregroundColor(CelebrationPalette.gold)
        } else {
            text = Text(line).foregroundColor(CelebrationPalette.gold)
        }
        return text.font(IronroadStyle.celebrationFont(size: 12))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `.box`: a 24 pt sunken box with a bronze border that fills green
    /// with a pixel tick when the row is done.
    private func tickBox(done: Bool) -> some View {
        ZStack {
            Rectangle().fill(done ? CelebrationPalette.green : CelebrationPalette.box)
            Rectangle().strokeBorder(done ? CelebrationPalette.boxDoneBorder : CelebrationPalette.bronze, lineWidth: 2)
            if !done { Rectangle().strokeBorder(Color.black, lineWidth: 1).padding(2) }
            if done { PixelSpriteView(sprite: .tick, scale: 2) }
        }
        .frame(width: 24, height: 24)
    }

    private func taskBar(page: DiaryCelebrationTaskPage, row: DiaryCelebrationChecklistRow,
                         info: DiaryInfo?, elapsed: Double, times: TaskTimes) -> some View {
        let markers = info?.markers ?? []
        // The book is the after-state of the whole visit; rows still to
        // tick on later pages come off first, so the bar opens at the
        // before-state of this page and grows by one at the grow beat.
        let later = page.rows.filter { $0.tier == row.tier && $0.diaryName == row.diaryName }
        let currentIndex = page.rows.firstIndex { $0.id == row.id } ?? 0
        let remaining = later.filter { candidate in (page.rows.firstIndex { $0.id == candidate.id } ?? 0) >= currentIndex }.count
        var segments: [CelebrationTierBar.Segment] = []
        var labels: [CelebrationTierBar.Label] = []
        for tier in DiaryTier.allCases {
            let marker = markers.first { $0.id == tier }
            let total = max(0, marker?.taskCount ?? 0)
            let after = marker?.kind == .done ? total : (marker?.completedCount ?? 0)
            var segment = CelebrationTierBar.Segment()
            if tier == row.tier, total > 0, page.isCollapsed {
                // A collapsed visit arrives already ticked: the bar shows
                // where the whole visit left the tier.
                segment.fill = Double(after) / Double(total)
                segment.current = true
                segment.done = after >= total
            } else if tier == row.tier, total > 0 {
                let before = max(0, after - remaining)
                let now = before + 1
                let growth = reduceMotion ? 1 : Motion.bezier(0.3, 0.7, 0.3, 1, Motion.linear(elapsed, from: times.grow, duration: times.growDuration))
                segment.fill = (Double(before) + Double(now - before) * growth) / Double(total)
                segment.current = true
                if !reduceMotion {
                    let edgeAge = elapsed - times.grow - 200
                    if edgeAge >= 0, edgeAge < 520 {
                        segment.edge = Motion.keyframes(edgeAge / 520, [(0, 0), (0.6, 1), (1, 0)])
                    }
                }
            } else {
                segment.done = total > 0 && after >= total
                segment.fill = total > 0 ? Double(after) / Double(total) : 0
            }
            segments.append(segment)
            labels.append(.init(text: DiaryCopy.tierName(tier),
                                state: tier == row.tier ? .current : (total > 0 && after >= total ? .done : .plain)))
        }
        return CelebrationTierBar(segments: segments, labels: labels, height: 14, gold: false, centredLabels: false)
            .frame(maxWidth: 320)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(row.diaryName) Diary progress: " + markers.map {
                DiaryCopy.tierPhrase($0.id, isComplete: $0.kind == .done, completed: $0.completedCount, total: $0.taskCount)
            }.joined(separator: ", "))
            .accessibilityIdentifier("phone.diary.celebration.bar")
    }

    private func taskActions(page: DiaryCelebrationTaskPage, elapsed: Double, at start: Double) -> some View {
        let r = reveal(elapsed, at: start)
        let live = shown(elapsed, at: start)
        return Group {
            if page.isSession && !page.isLastPage {
                HStack(spacing: 8) {
                    Button(DiaryCopy.skipAll, action: queue.closeAll)
                        .buttonStyle(CelebrationButtonStyle())
                        .accessibilityIdentifier("phone.diary.celebration.skip-all")
                    Button(DiaryCopy.nextAction, action: queue.advance)
                        .buttonStyle(CelebrationButtonStyle(kind: .primary))
                        .accessibilityIdentifier("phone.diary.celebration.next")
                }
            } else {
                Button(DiaryCopy.continueAction, action: queue.advance)
                    .buttonStyle(CelebrationButtonStyle(kind: .primary))
                    .accessibilityIdentifier("phone.diary.celebration.continue")
            }
        }
        .opacity(r.opacity).offset(y: r.offset)
        .allowsHitTesting(live)
        .accessibilityHidden(!live)
    }

    private func taskScript(_ page: DiaryCelebrationTaskPage, size: CGSize) -> FireworksScript? {
        guard let box = anchors.frames[CelebrationAnchors.box], let coin = anchors.frames[CelebrationAnchors.coin] else { return nil }
        let key = "task.\(DiaryCelebrationPage.task(page).id).\(Int(box.midX)).\(Int(box.midY)).\(Int(coin.midX)).\(Int(coin.midY))"
        return fireworks.script(for: key) {
            DiaryFireworksPlan.task(box: CGPoint(x: box.midX, y: box.midY), coin: CGPoint(x: coin.midX, y: coin.midY),
                                    rowIndex: page.pageNumber - 1, pageCount: page.pageCount,
                                    isLastOfSession: page.isSession && page.isLastPage,
                                    isLaterPage: page.pageNumber > 1, screen: size)
        }
    }

    // MARK: - Tier / Elite / diary hero

    /// The hero's beats, from `DiaryCelebrationHeroTimeline`.
    private struct HeroTimes {
        let timeline: DiaryCelebrationHeroTimeline
        init(_ page: DiaryCelebrationTierPage) {
            timeline = .init(isBig: page.intensity == .eliteOrDiary, chatCharacters: page.chatLine.count,
                             secondLineCharacters: page.secondChatLine?.count ?? 0)
        }
        var big: Bool { timeline.isBig }
        var kicker: Double { Double(timeline.kicker) }
        var crest: Double { Double(timeline.crest) }
        var crestDuration: Double { Double(timeline.crestDuration) }
        var bar: Double { Double(timeline.bar) }
        var grow: Double { Double(timeline.grow) }
        var growDuration: Double { Double(timeline.growDuration) }
        var complete: Double { Double(timeline.complete) }
        var glow: Double { Double(timeline.glow) }
        var sweep: Double { Double(timeline.sweep) }
        var sweepStep: Double { Double(timeline.sweepStep) }
        var chat: Double { Double(timeline.chat) }
        var typing: Double { Double(timeline.typing) }
        var goldRim: Double { Double(timeline.goldRim) }
        var headline: Double { Double(timeline.headline) }
        var secondLine: Double { Double(timeline.secondLine) }
        var detail: Double { Double(timeline.detail) }
        var reward: Double { Double(timeline.reward) }
        var actions: Double { Double(timeline.actions) }
        var settled: Double { Double(timeline.settled) }
    }

    private func tierHero(_ page: DiaryCelebrationTierPage, elapsed: Double, size: CGSize, safeTop: CGFloat) -> some View {
        let times = HeroTimes(page)
        let big = times.big
        let diaryMode = page.isDiaryComplete
        let gold = page.tier == .elite || page.isDiaryComplete
        let wrap: CGFloat = diaryMode ? 120 : 144
        let top = max(100, safeTop + 40)
        let coin = anchors.frames[CelebrationAnchors.coin]
        return ZStack(alignment: .topLeading) {
            dim(diaryMode ? 0.95 : 0.93, elapsed: elapsed)
            if let coin {
                coinBackdrop(centre: CGPoint(x: coin.midX, y: coin.midY), wrap: wrap, elapsed: elapsed,
                             glowAt: times.glow, bounceGlow: !big)
            }
            if !reduceMotion, !skipped, let script = heroScript(page, size: size) {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                    .frame(width: size.width, height: size.height)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: diaryMode ? 8 : 10) {
                    heroKicker(page, elapsed: elapsed, at: times.kicker)
                    crest(glyph: PixelSprite.glyph(forDiaryIcon: page.icon), gold: gold, scale: diaryMode ? 3 : 4,
                          elapsed: elapsed, at: times.crest, drop: true, dropDuration: times.crestDuration)
                        .frame(width: wrap, height: wrap)
                        .overlay { if reduceMotion { staticStars(wrap: wrap).opacity(fade(elapsed, group: 0)) } }
                        .reportFrame(CelebrationAnchors.coin)
                    heroBar(page, elapsed: elapsed, times: times)
                    heroHeadline(page, elapsed: elapsed, at: times.headline)
                    heroChat(page, elapsed: elapsed, times: times)
                    if let lastTask = page.lastTaskText {
                        let r = reveal(elapsed, at: times.detail)
                        Text(lastTask)
                            .font(IronroadStyle.celebrationFont(size: 14))
                            .foregroundStyle(CelebrationPalette.muted)
                            .lineSpacing(1.6)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 330)
                            .fixedSize(horizontal: false, vertical: true)
                            .opacity(r.opacity).offset(y: r.offset)
                    }
                    rewardChest(page, elapsed: elapsed, at: times.reward)
                    claimMessage(landed: rewardsLanded(page, elapsed: elapsed))
                    Spacer(minLength: 0)
                    heroActions(page, elapsed: elapsed, times: times)
                }
                .padding(.horizontal, 22)
                .padding(.top, top)
                .padding(.bottom, 40)
                .frame(width: size.width)
                .frame(minHeight: size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            chestFlights(page, elapsed: elapsed, size: size)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { skipToSettled(.tier(page)) }
    }

    private func heroScript(_ page: DiaryCelebrationTierPage, size: CGSize) -> FireworksScript? {
        guard let coin = anchors.frames[CelebrationAnchors.coin] else { return nil }
        // Built once per page from the coin's first settled layout (the
        // hero lays every element out from the first frame, fading them in
        // by opacity), so scrolling the hero never rebuilds the show.
        let key = "hero.\(DiaryCelebrationPage.tier(page).id)"
        return fireworks.script(for: key) {
            let centre = CGPoint(x: coin.midX, y: coin.midY)
            let timeline = HeroTimes(page).timeline
            return page.intensity == .eliteOrDiary
                ? DiaryFireworksPlan.eliteOrDiary(coin: centre, screen: size, timeline: timeline)
                : DiaryFireworksPlan.tier(coin: centre, screen: size, timeline: timeline)
        }
    }

    private func heroKicker(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double) -> some View {
        let r = reveal(elapsed, at: start, group: 0)
        return Text("\(page.diaryName.uppercased()) DIARY")
            .font(IronroadStyle.celebrationFont(size: 14)).tracking(2.5)
            .foregroundStyle(CelebrationPalette.heroKicker)
            .opacity(r.opacity).offset(y: r.offset)
            .accessibilityIdentifier("phone.diary.celebration.kicker")
    }

    /// The pixel crest, dropping in with a thud on a hero (`crestIn(big)`)
    /// or popping on a task card.
    private func crest(glyph: PixelSprite, gold: Bool, scale: CGFloat, elapsed: Double, at start: Double, drop: Bool,
                       dropDuration: Double = 340) -> some View {
        var opacity = reduceMotion ? fade(elapsed, group: 0) : 1.0, offset = 0.0, zoom = 1.0
        if !reduceMotion {
            let age = elapsed - start
            if age < 0 {
                opacity = 0
            } else if drop, age < dropDuration {
                let p = Motion.bezier(0.3, 0.9, 0.4, 1, age / dropDuration)
                offset = Motion.keyframes(p, [(0, -30), (0.7, 4), (1, 0)])
                zoom = Motion.keyframes(p, [(0, 1.45), (0.7, 0.96), (1, 1)])
                opacity = Motion.keyframes(p, [(0, 0), (0.7, 1), (1, 1)])
            } else if !drop, age < 280 {
                let p = Motion.bezier(0, 0, 0.58, 1, age / 280)
                zoom = Motion.keyframes(p, [(0, 0.4), (0.65, 1.12), (1, 1)])
                opacity = Motion.keyframes(p, [(0, 0), (0.65, 1), (1, 1)])
            }
        }
        return DiaryCrestView(glyph: glyph, gold: gold, scale: scale)
            .scaleEffect(zoom)
            .offset(y: offset)
            .opacity(opacity)
    }

    /// The coin's glow and slowly turning gold rays, on the layer under the
    /// fireworks (`#celbg`): the glow is the crest box plus 92 pt, the rays
    /// plus 220 pt. Reduce Motion keeps a still glow and no rays.
    private func coinBackdrop(centre: CGPoint, wrap: CGFloat, elapsed: Double, glowAt: Double, bounceGlow: Bool) -> some View {
        let glowOpacity = reduceMotion ? fade(elapsed, group: 0) : Motion.linear(elapsed, from: glowAt, duration: 400)
        let glowScale = reduceMotion || !bounceGlow ? 1
            : 1.5 - 0.5 * Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: glowAt, duration: 600))
        let raysOpacity = reduceMotion ? 0 : Motion.linear(elapsed, from: glowAt, duration: 500)
        let turn = max(0, elapsed - glowAt).truncatingRemainder(dividingBy: 24_000) / 24_000 * 360
        let glowSize = wrap + 92, raysSize = wrap + 220
        return ZStack {
            if raysOpacity > 0 {
                CelebrationRays()
                    .frame(width: raysSize, height: raysSize)
                    .rotationEffect(.degrees(turn))
                    .opacity(raysOpacity)
                    .position(centre)
            }
            if glowOpacity > 0 {
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: Color(celebrationHex: 0xFFE93F, opacity: 0.5), location: 0),
                        .init(color: Color(celebrationHex: 0xE08A1E, opacity: 0.2), location: 0.38),
                        .init(color: Color(celebrationHex: 0xE08A1E, opacity: 0), location: 0.66)
                    ], center: .center, startRadius: 0, endRadius: glowSize * 0.7071))
                    .frame(width: glowSize, height: glowSize)
                    .scaleEffect(glowScale)
                    .opacity(glowOpacity)
                    .position(centre)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Reduce Motion's six static gold pixel stars round the coin
    /// (`.stars`, at the prototype's positions).
    private func staticStars(wrap: CGFloat) -> some View {
        let width = wrap + 92, height = wrap + 12
        let spots: [CGPoint] = [
            CGPoint(x: 6, y: 30), CGPoint(x: width - 4 - 12, y: 18), CGPoint(x: 22, y: height - 6 - 12),
            CGPoint(x: width - 18 - 12, y: height - 14 - 12), CGPoint(x: width / 2, y: -6),
            CGPoint(x: width + 8 - 12, y: height * 0.52)
        ]
        return ZStack(alignment: .topLeading) {
            ForEach(Array(spots.enumerated()), id: \.offset) { _, spot in
                PixelStar().offset(x: spot.x, y: spot.y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        // The prototype's star box runs 22 pt above the crest and stops
        // 10 pt short of its foot.
        .offset(y: -16)
        .allowsHitTesting(false)
    }

    /// The hero's own four-segment bar (`.cbar`): the finished tier opens
    /// one task short in orange, fills at 620 ms and turns green at 1,000 ms
    /// with a white flash, a gold ring and a bounce; a whole diary flashes
    /// every segment in turn and takes a gold rim at 1,480 ms.
    private func heroBar(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes) -> some View {
        let r = reveal(elapsed, at: times.bar, group: 1)
        var segments: [CelebrationTierBar.Segment] = []
        var labels: [CelebrationTierBar.Label] = []
        for (index, tier) in DiaryTier.allCases.enumerated() {
            let marker = page.tierMarkers.first { $0.id == tier }
            let total = marker?.taskCount ?? 0
            var segment = CelebrationTierBar.Segment()
            var labelState: CelebrationTierBar.Label.State = (marker?.kind == .done) ? .done : .plain
            if tier == page.tier {
                let complete = shown(elapsed, at: times.complete)
                let almost = total > 0 ? Double(max(0, total - 1)) / Double(total) : 0
                let growth = reduceMotion ? 1 : Motion.bezier(0.3, 0.7, 0.3, 1, Motion.linear(elapsed, from: times.grow, duration: times.growDuration))
                segment.fill = almost + (1 - almost) * growth
                segment.current = true
                segment.done = complete
                labelState = complete ? .done : .current
                if !reduceMotion {
                    let edgeAge = elapsed - times.grow - 200
                    if edgeAge >= 0, edgeAge < 520 { segment.edge = Motion.keyframes(edgeAge / 520, [(0, 0), (0.6, 1), (1, 0)]) }
                    let age = elapsed - times.complete
                    if age >= 0, age < 260 { segment.flash = 1 - Motion.bezier(0, 0, 0.58, 1, age / 260) }
                    if age >= 0, age < 700 { segment.ring = Motion.bezier(0, 0, 0.58, 1, age / 700) }
                    if age >= 0, age < 260 {
                        segment.scaleY = 1.5 - 0.5 * Motion.bezier(0.3, 1.6, 0.5, 1, age / 260)
                    }
                }
            } else {
                segment.done = marker?.kind == .done
                segment.fill = marker?.fillFraction ?? 0
            }
            if page.isDiaryComplete, !reduceMotion {
                let age = elapsed - times.sweep - Double(index) * times.sweepStep
                if age >= 0, age < 300 { segment.flash = max(segment.flash, Motion.keyframes(age / 300, [(0, 0), (0.5, 0.95), (1, 0)])) }
                if age >= 0, age < 260 { segment.lift = -4 * Motion.keyframes((age / 260 * 3).rounded(.down) / 3, [(0, 0), (0.5, 1), (1, 0)]) }
            }
            segments.append(segment)
            labels.append(.init(text: DiaryCopy.tierName(tier), state: labelState))
        }
        let goldRim = page.isDiaryComplete && shown(elapsed, at: times.goldRim)
        let spoken = page.tierMarkers.map {
            DiaryCopy.tierPhrase($0.id, isComplete: $0.kind == .done, completed: $0.completedCount, total: $0.taskCount)
        }
        return CelebrationTierBar(segments: segments, labels: labels, height: 18, gold: goldRim, centredLabels: true)
            .frame(maxWidth: 300)
            .opacity(r.opacity).offset(y: r.offset)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(page.diaryName) Diary progress: " + spoken.joined(separator: ", "))
            .accessibilityIdentifier("phone.diary.celebration.bar")
    }

    private func heroHeadline(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double) -> some View {
        var zoom = 1.0, opacity = reduceMotion ? fade(elapsed, group: 1) : 1.0
        if !reduceMotion {
            let age = elapsed - start
            if age < 0 { opacity = 0 } else if age < 300 {
                let p = Motion.bezier(0, 0, 0.58, 1, age / 300)
                zoom = Motion.keyframes(p, [(0, 0.5), (0.6, 1.12), (1, 1)])
                opacity = Motion.keyframes(p, [(0, 0), (0.6, 1), (1, 1)])
            }
        }
        let diary = page.isDiaryComplete
        return Text(page.headline)
            .font(IronroadStyle.celebrationFont(size: diary ? 38 : 36)).tracking(1)
            .foregroundStyle(diary ? CelebrationPalette.diaryHeadline : CelebrationPalette.gold)
            .lineLimit(1).minimumScaleFactor(0.6)
            // CSS `line-height: 1`: the line box is exactly the font size,
            // tighter than the face's natural 1.2.
            .padding(.vertical, diary ? -3.8 : -3.6)
            .shadow(color: diary ? Color(celebrationHex: 0xFFE93F, opacity: 0.45) : .clear, radius: diary ? 9 : 0)
            .shadow(color: diary ? CelebrationPalette.diaryHeadlineShadow : CelebrationPalette.headlineShadow, radius: 0, x: 3, y: 3)
            .scaleEffect(zoom)
            .opacity(opacity)
            .accessibilityHidden(opacity == 0)
            .accessibilityIdentifier("phone.diary.celebration.headline")
    }

    private func heroChat(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes) -> some View {
        var lines: [(String, Double)] = [(page.chatLine, times.typing)]
        if let second = page.secondChatLine { lines.append((second, times.secondLine)) }
        return chatBox(lines: lines, minHeight: 68, elapsed: elapsed, revealAt: times.chat)
    }

    // MARK: - Chat box

    /// The OSRS chat box (`.chat`): parchment, ink, a 3 pt bronze border
    /// with a lighter inner line, "Well done!"/"Congratulations!" and the
    /// diary's name in red-brown, typed out ten milliseconds a letter with a
    /// blinking caret. The whole sentence is laid out from the start and
    /// revealed by colour, so the box never grows line by line.
    private func chatBox(lines: [(String, Double)], minHeight: CGFloat, elapsed: Double, revealAt: Double) -> some View {
        let r = reveal(elapsed, at: revealAt)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                typedLine(line.0, startAt: line.1, elapsed: elapsed)
            }
        }
        .font(IronroadStyle.celebrationFont(size: 16))
        .lineSpacing(1.3)
        .frame(maxWidth: .infinity, minHeight: max(0, minHeight - 22), alignment: .topLeading)
        // CSS padding 8 × 10 inside a 3 pt border.
        .padding(.vertical, 11).padding(.horizontal, 13)
        .background(CelebrationPalette.parchment)
        .overlay(RoundedRectangle(cornerRadius: 1).strokeBorder(CelebrationPalette.chatInnerLine, lineWidth: 1).padding(3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(CelebrationPalette.bronze, lineWidth: 3))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .background(RoundedRectangle(cornerRadius: 4).fill(CelebrationPalette.outerRing).padding(-1))
        .opacity(r.opacity).offset(y: r.offset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.map(\.0).joined(separator: " "))
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($chatFocused)
        .accessibilityIdentifier("phone.diary.celebration.chat")
    }

    private func typedLine(_ full: String, startAt: Double, elapsed: Double) -> Text {
        let characters = Array(full)
        let count = reduceMotion ? characters.count : max(0, min(characters.count, Int((elapsed - startAt) / Double(DiaryCelebrationHeroTimeline.msPerCharacter))))
        let leadLength = ["Well done!", "Congratulations!"].first { full.hasPrefix($0) }?.count ?? 0
        var highlight = 0..<0
        if let match = full.range(of: #"the [A-Z][a-z]+ Diary"#, options: .regularExpression) {
            let lower = full.distance(from: full.startIndex, to: match.lowerBound) + 4
            highlight = lower..<full.distance(from: full.startIndex, to: match.upperBound)
        }
        func colour(_ index: Int) -> Color {
            guard index < count else { return .clear }
            return index < leadLength || highlight.contains(index) ? CelebrationPalette.chatLead : CelebrationPalette.ink
        }
        var text = Text("")
        var start = 0
        while start < characters.count {
            if start == count, count > 0 {
                // `.caret`: an 8 × 15 ink block, 1 pt after the last
                // letter, blinking every 200 ms.
                let blink = Int(elapsed / 200) % 2 == 0
                let caret = Image(size: CGSize(width: 9, height: 15)) { context in
                    context.fill(Path(CGRect(x: 1, y: 0, width: 8, height: 15)),
                                 with: .color(blink ? CelebrationPalette.ink : .clear))
                }
                text = text + Text(caret).baselineOffset(-2)
            }
            var end = start + 1
            while end < characters.count, end != count, colour(end) == colour(start) { end += 1 }
            text = text + Text(String(characters[start..<end])).foregroundColor(colour(start))
            start = end
        }
        return text
    }

    // MARK: - Reward chest

    /// Ollie, 28 Sep 2026: "have a chest as the reward, and then when you
    /// press 'Open Chest', you get the items coming out of the chest like
    /// you would conventionally." The Roadwarden casket rises in shut, bobs
    /// gently and catches a glint. Open chest claims through the diary's
    /// idempotent claim; then the lid swings open, gold light floods the
    /// opening, and the rewards rise out one at a time — the lamp, then the
    /// Elite cosmetic — each arcing into its well beside the chest with its
    /// name, sub-label and a light tap. A failed claim leaves the chest shut
    /// with a small shake. Reduce Motion opens the lid at once and fades the
    /// rewards into their wells.
    private enum Chest {
        static let size: CGFloat = 124
        static let lidMS = 600.0
        static let firstRiseMS = 650.0
        static let flightMS = 700.0
        static let spacingMS = 700.0
        /// Where the opening sits in the casket's square art.
        static let opening = UnitPoint(x: 0.47, y: 0.5)

        static func landing(_ index: Int) -> Double { firstRiseMS + Double(index) * spacingMS + flightMS }
        static func allLanded(count: Int) -> Double { landing(max(0, count - 1)) + 150 }
    }

    /// How long ago the chest was opened, if it has been; an
    /// already-claimed tier (a replay) shows it long open.
    private func chestAge(_ page: DiaryCelebrationTierPage, elapsed: Double) -> Double? {
        if page.alreadyClaimed { return 100_000 }
        guard claimState == .claimed else { return nil }
        guard let claimedAtMS else { return 100_000 }
        return reduceMotion ? 100_000 : elapsed - claimedAtMS
    }

    private func rewardsLanded(_ page: DiaryCelebrationTierPage, elapsed: Double) -> Bool {
        guard let age = chestAge(page, elapsed: elapsed) else { return false }
        return age >= Chest.allLanded(count: page.rewardItems.count)
    }

    private func slotWidth(_ page: DiaryCelebrationTierPage) -> CGFloat { page.rewardItems.count > 1 ? 100 : 124 }
    private func wellSize(_ page: DiaryCelebrationTierPage) -> CGSize {
        page.rewardItems.count > 1 ? CGSize(width: 80, height: 72) : CGSize(width: 88, height: 80)
    }

    private func rewardChest(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double) -> some View {
        let age = chestAge(page, elapsed: elapsed)
        let count = page.rewardItems.count
        let slotsWidth = CGFloat(count) * slotWidth(page) + CGFloat(max(0, count - 1)) * 8
        // Arrival: the chest rises 30 pt into place and fades in.
        var arrival = 1.0, rise = 0.0
        if reduceMotion {
            arrival = fade(elapsed, group: 2)
        } else {
            let p = Motion.linear(elapsed, from: start, duration: 450)
            arrival = Motion.bezier(0, 0, 0.58, 1, p)
            rise = 30 * (1 - Motion.bezier(0.2, 0.9, 0.3, 1.2, p))
        }
        let lid = age.map { reduceMotion ? 1 : Motion.bezier(0.25, 0.8, 0.3, 1, min(1, $0 / Chest.lidMS)) } ?? 0
        // The chest sits centred while shut and slides left as it opens to
        // make room for the wells.
        let shift = age.map { reduceMotion ? 1 : Motion.bezier(0.4, 0, 0.2, 1, min(1, $0 / 450)) } ?? 0
        let bob = age == nil && !reduceMotion ? 2.5 * sin(max(0, elapsed - start - 450) / 1_000 * 2 * .pi / 2.4) : 0
        var shake = 0.0
        if let failedAtMS, !reduceMotion {
            let failAge = elapsed - failedAtMS
            if failAge >= 0, failAge < 450 { shake = sin(failAge / 28) * 6 * (1 - failAge / 450) }
        }
        return VStack(spacing: 6) {
            Text((count > 1 ? DiaryCopy.rewardsLabel : DiaryCopy.rewardLabel).uppercased())
                .font(IronroadStyle.celebrationFont(size: 12)).tracking(2)
                .foregroundStyle(CelebrationPalette.header)
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoadwardenCasketRig(progress: lid, reduceMotion: reduceMotion)
                    if age == nil, !reduceMotion { chestGlint(elapsed: elapsed, from: start + 700) }
                }
                .frame(width: Chest.size, height: Chest.size)
                .reportFrame(CelebrationAnchors.chest)
                .offset(x: (slotsWidth + 14) / 2 * (1 - shift) + shake, y: bob)
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(page.rewardItems.enumerated()), id: \.element.id) { index, item in
                        rewardSlot(item, index: index, page: page, age: age, elapsed: elapsed)
                    }
                }
                .opacity(age.map { reduceMotion ? 1 : Motion.linear($0, from: 300, duration: 300) } ?? 0)
            }
            .offset(y: rise)
        }
        .opacity(arrival)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(page.rewardItems.map(\.name).joined(separator: ", "))
    }

    /// A glint sweeping across the shut chest every 2.6 s.
    private func chestGlint(elapsed: Double, from start: Double) -> some View {
        let cycle = max(0, elapsed - start).truncatingRemainder(dividingBy: 2_600) / 600
        return LinearGradient(stops: [
            .init(color: .clear, location: 0.42), .init(color: .white.opacity(0.38), location: 0.5),
            .init(color: .clear, location: 0.58)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
        .frame(width: Chest.size * 0.8, height: Chest.size * 1.6)
        .rotationEffect(.degrees(20))
        .offset(x: Chest.size * (-1.1 + 2.2 * min(1, cycle)))
        .opacity(cycle < 1 ? 1 : 0)
        .blendMode(.plusLighter)
        .mask(Image(RoadwardenCasketRig.closedImageName).resizable().scaledToFit())
        .allowsHitTesting(false)
    }

    private func rewardSlot(_ item: DiaryRewardItemPayload, index: Int, page: DiaryCelebrationTierPage,
                            age: Double?, elapsed: Double) -> some View {
        let cosmetic = !item.itemID.hasPrefix("lamp_")
        let landed = age.map { $0 >= Chest.landing(index) } ?? false
        let labelOpacity = age.map { reduceMotion ? 1 : Motion.linear($0, from: Chest.landing(index), duration: 250) } ?? 0
        let well = wellSize(page)
        return VStack(spacing: 5) {
            ZStack {
                StoneBevel(fill: CelebrationPalette.well, inverted: true, cornerRadius: 3)
                if landed {
                    rewardSprite(item, cosmetic: cosmetic)
                        .opacity(reduceMotion ? labelOpacity : 1)
                }
            }
            .frame(width: well.width, height: well.height)
            .background {
                if page.tier == .elite {
                    RoundedRectangle(cornerRadius: 4).fill(CelebrationPalette.gold).padding(-1)
                        .shadow(color: Color(celebrationHex: 0xFFE93F, opacity: 0.35), radius: 7)
                }
            }
            .reportFrame(CelebrationAnchors.well(index))
            Text(item.name)
                .font(IronroadStyle.celebrationFont(size: 14))
                .foregroundStyle(CelebrationPalette.cream)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
                .opacity(labelOpacity)
            Text(landed ? DiaryCopy.inYourInventory : DiaryCopy.rewardSubLabel(tier: page.tier, isCosmetic: cosmetic))
                .font(IronroadStyle.celebrationFont(size: 11))
                .foregroundStyle(CelebrationPalette.muted)
                .multilineTextAlignment(.center)
                .opacity(labelOpacity)
        }
        .frame(width: slotWidth(page))
    }

    /// The rewards in flight: each rises out of the chest's opening, then
    /// arcs down into its well, one at a time.
    private func chestFlights(_ page: DiaryCelebrationTierPage, elapsed: Double, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if !reduceMotion, let age = chestAge(page, elapsed: elapsed), age < Chest.allLanded(count: page.rewardItems.count),
               let chest = anchors.frames[CelebrationAnchors.chest] {
                ForEach(Array(page.rewardItems.enumerated()), id: \.element.id) { index, item in
                    let t = (age - Chest.firstRiseMS - Double(index) * Chest.spacingMS) / Chest.flightMS
                    if t >= 0, t < 1, let well = anchors.frames[CelebrationAnchors.well(index)] {
                        let from = CGPoint(x: chest.minX + chest.width * Chest.opening.x, y: chest.minY + chest.height * Chest.opening.y)
                        let top = CGPoint(x: from.x, y: from.y - 44)
                        let to = CGPoint(x: well.midX, y: well.midY)
                        let point: CGPoint = t < 0.4
                            ? { let q = Motion.bezier(0.2, 0.8, 0.4, 1, t / 0.4)
                                return CGPoint(x: from.x, y: from.y + (top.y - from.y) * q) }()
                            : { let q = Motion.bezier(0.4, 0, 0.6, 1, (t - 0.4) / 0.6)
                                let apex = CGPoint(x: (top.x + to.x) / 2, y: min(top.y, to.y) - 26)
                                let a = 1 - q
                                return CGPoint(x: a * a * top.x + 2 * a * q * apex.x + q * q * to.x,
                                               y: a * a * top.y + 2 * a * q * apex.y + q * q * to.y) }()
                        let scale = t < 0.4 ? 0.3 + 0.8 * Motion.bezier(0.2, 0.8, 0.4, 1, t / 0.4) : 1.1 - 0.1 * (t - 0.4) / 0.6
                        rewardSprite(item, cosmetic: !item.itemID.hasPrefix("lamp_"))
                            .scaleEffect(scale)
                            .position(point)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The reward's pixel sprite: the prototype's lamp for every tier lamp,
    /// its hood for the Summit Hood. The other Elite cosmetics have no
    /// prototype sprite yet, so they show their inventory art.
    @ViewBuilder
    private func rewardSprite(_ item: DiaryRewardItemPayload, cosmetic: Bool) -> some View {
        if !cosmetic {
            PixelSpriteView(sprite: .lamp, scale: 3)
        } else if item.itemID == "summit_hood" {
            PixelSpriteView(sprite: .hood, scale: 4)
        } else {
            ItemArtwork(itemID: ItemID(rawValue: item.itemID)).frame(width: 56, height: 56)
        }
    }

    /// `.msg`: the line under the rewards once they have landed, or the
    /// claim's failure.
    private func claimMessage(landed: Bool) -> some View {
        Group {
            switch claimState {
            case .claimed where landed:
                Text(DiaryCopy.claimedIntoInventory).foregroundStyle(CelebrationPalette.greenHi)
            case .failed:
                Text(DiaryCopy.claimOfflineMessage).foregroundStyle(CelebrationPalette.error)
                    .multilineTextAlignment(.center)
            default:
                Text(" ")
            }
        }
        .font(IronroadStyle.celebrationFont(size: 13))
        .frame(minHeight: 16)
    }

    private func heroActions(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes) -> some View {
        let r = reveal(elapsed, at: times.actions)
        let live = shown(elapsed, at: times.actions)
        let settled = shown(elapsed, at: times.settled)
        let landed = rewardsLanded(page, elapsed: elapsed)
        // Open chest's one gentle pulse as the show settles: a 4.5% swell
        // and a gold ring spreading out, over 900 ms.
        var pulseScale = 1.0, pulseRing = 0.0
        if !reduceMotion {
            let age = elapsed - times.settled
            if age >= 0, age < 900 {
                let p = Motion.bezier(0.42, 0, 0.58, 1, age / 900)
                pulseScale = Motion.keyframes(p, [(0, 1), (0.5, 1.045), (1, 1)])
                pulseRing = Motion.keyframes(p, [(0, 0), (0.5, 1), (1, 0)])
            }
        }
        return VStack(spacing: 8) {
            if (claimState == .claimed && landed) || page.alreadyClaimed || claimState == .failed {
                Button(DiaryCopy.continueAction, action: queue.advance)
                    .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true))
                    .accessibilityIdentifier("phone.diary.celebration.continue")
            } else {
                Button(claimState == .idle ? DiaryCopy.openChest : DiaryCopy.openingChest) {
                    // Set synchronously, in the tap's own closure, not
                    // inside the awaited `claim` — a `Task { await ... }`
                    // does not run its first line until the next MainActor
                    // turn, so two fast taps could both read `claimState`
                    // as not-yet-`.claiming` and both call the claim.
                    claimState = .claiming
                    Task { await claim(page: page) }
                }
                .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true, pulse: settled && claimState == .idle))
                .background {
                    if pulseRing > 0 {
                        RoundedRectangle(cornerRadius: 6 + 7 * pulseRing)
                            .fill(CelebrationPalette.gold.opacity(1 - pulseRing))
                            .padding(-9 * pulseRing)
                    }
                }
                .scaleEffect(pulseScale)
                .disabled(claimState != .idle)
                .accessibilityIdentifier("phone.diary.celebration.open-chest")
                Button(DiaryCopy.seeDiary, action: queue.advance)
                    .buttonStyle(CelebrationButtonStyle(kind: .quiet))
                    .opacity(claimState == .idle ? 1 : 0)
                    .disabled(claimState != .idle)
                    .accessibilityIdentifier("phone.diary.celebration.see-diary")
            }
        }
        .opacity(r.opacity).offset(y: r.offset)
        .allowsHitTesting(live)
        .accessibilityHidden(!live)
    }

    // MARK: - Catch-up page

    /// More than three tiers at once (DESIGN.md §2 rule 4). The prototype
    /// has no frame for it, so it borrows the hero's pieces: the headline,
    /// a stone row and small bar per diary, Claim all and a single burst.
    private func catchUpHero(_ page: DiaryCelebrationCatchUpPage, elapsed: Double, size: CGSize, safeTop: CGFloat) -> some View {
        let r = reveal(elapsed, at: 120)
        let centre = CGPoint(x: size.width / 2, y: max(100, safeTop + 40) + 40)
        let script = fireworks.script(for: "catchUp.\(DiaryCelebrationPage.catchUp(page).id).\(Int(size.width))") {
            DiaryFireworksPlan.catchUp(centre: centre, screen: size)
        }
        return ZStack(alignment: .topLeading) {
            dim(0.93, elapsed: elapsed)
            if !reduceMotion {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                    .frame(width: size.width, height: size.height)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    Text(DiaryCopy.severalDiariesAdvanced)
                        .font(IronroadStyle.celebrationFont(size: 30)).tracking(1)
                        .foregroundStyle(CelebrationPalette.gold)
                        .shadow(color: CelebrationPalette.headlineShadow, radius: 0, x: 3, y: 3)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($chatFocused)
                    ForEach(page.items) { item in
                        HStack {
                            Text("\(item.diaryName) · \(DiaryCopy.tierName(item.tier))")
                                .font(IronroadStyle.celebrationFont(size: 16)).foregroundStyle(CelebrationPalette.cream)
                            Spacer()
                            if item.alreadyClaimed || claimState == .claimed {
                                Text(DiaryCopy.claimed).font(IronroadStyle.celebrationFont(size: 13))
                                    .foregroundStyle(CelebrationPalette.greenHi)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(StoneBevel(fill: CelebrationPalette.stone, dark: IronroadStyle.skillEdge))
                    }
                    claimMessage(landed: true)
                    Spacer(minLength: 0)
                    if shown(elapsed, at: 800) {
                        VStack(spacing: 8) {
                            Button(DiaryCopy.claimAll) {
                                claimState = .claiming
                                Task { await claimAll(page) }
                            }
                            .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true))
                            .disabled(claimState == .claiming || claimState == .claimed)
                            .accessibilityIdentifier("phone.diary.celebration.claim-all")
                            Button(DiaryCopy.continueAction, action: queue.advance)
                                .buttonStyle(CelebrationButtonStyle(kind: .quiet))
                                .accessibilityIdentifier("phone.diary.celebration.continue")
                        }
                    }
                }
                .opacity(r.opacity)
                .padding(.horizontal, 22)
                .padding(.top, max(100, safeTop + 40))
                .padding(.bottom, 40)
                .frame(width: size.width)
                .frame(minHeight: size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    // MARK: - Close

    /// `.xbtn`: a 44 pt stone tile carrying the prototype's 8 × 8 pixel
    /// cross, 50 pt from the top and 12 pt from the right.
    private func closeButton(safeTop: CGFloat, width: CGFloat) -> some View {
        Button(action: queue.closeAll) {
            ZStack {
                StoneBevel(fill: CelebrationPalette.stone)
                PixelSpriteView(sprite: .cross, scale: 2)
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DiaryCopy.closeCelebration(isSession: queue.isSession))
        .accessibilityIdentifier("phone.diary.celebration.close")
        .offset(x: width - 12 - 44, y: max(50, safeTop + 3))
    }

    // MARK: - Book lookups

    private struct DiaryInfo {
        let icon: String
        let markers: [DiaryTierMarker]
    }

    /// The diary a task belongs to, read from the book for the row's
    /// emblem and the card's bar (the plan's rows carry names, not ids).
    private func diaryInfo(forTaskID id: String) -> DiaryInfo {
        guard let book = diaries.book,
              let diary = book.diaries.first(where: { $0.tiers.contains { $0.tasks.contains { $0.id == id } } }) else {
            return DiaryInfo(icon: "book", markers: [])
        }
        return DiaryInfo(icon: DiariesPresentation.icon(diary.icon), markers: DiariesPresentation.listRow(diary).markers)
    }

    // MARK: - Claim

    /// `attempt` bounds the quiet retry when another claim of the same
    /// tier is already in flight ("treat already in flight as in-flight,
    /// never as offline") — capped rather than recursing forever if the
    /// in-flight call never resolves.
    private func claim(page: DiaryCelebrationTierPage, attempt: Int = 0) async {
        claimState = .claiming
        let outcome: PhoneDiaryStore.CelebrationClaimOutcome
        if let claimOverride {
            outcome = await claimOverride(page.diaryID, page.tier)
        } else {
            outcome = await diaries.claimForCelebration(diary: page.diaryID, tier: page.tier)
        }
        switch outcome {
        case .succeeded:
            let landings = page.rewardItems.indices.map { Int(Chest.landing($0)) }
            hapticPlayer.play(reduceMotion ? DiaryCelebrationHaptics.claimBeats()
                                           : DiaryCelebrationHaptics.chestOpenBeats(landingsMS: landings))
            claimedAtMS = currentElapsed()
            timelinePaused = false
            claimState = .claimed
        case .failed:
            hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
            failedAtMS = currentElapsed()
            timelinePaused = false
            claimState = .failed
        case .inFlight where attempt < 5:
            try? await Task.sleep(for: .milliseconds(600))
            await claim(page: page, attempt: attempt + 1)
        case .inFlight:
            hapticPlayer.play(DiaryCelebrationHaptics.claimBeats())
            failedAtMS = currentElapsed()
            timelinePaused = false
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

// MARK: - Tier bar

/// `.cbar`: four segments 4 pt apart with 2 pt dark seams, an orange fill
/// while partly done and green once done, and the tier names beneath. A
/// whole diary's gold variant has bronze-gold seams and a 1 pt gold ring.
struct CelebrationTierBar: View {
    struct Segment {
        var fill = 0.0
        var done = false
        var current = false
        var flash = 0.0
        var ring: Double?
        var scaleY = 1.0
        var lift = 0.0
        var edge = 0.0
    }

    struct Label {
        enum State { case plain, current, done }
        let text: String
        let state: State
    }

    let segments: [Segment]
    let labels: [Label]
    let height: CGFloat
    let gold: Bool
    let centredLabels: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    segmentView(segment)
                }
            }
            HStack(spacing: 4) {
                ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                    Text(label.text)
                        .font(IronroadStyle.celebrationFont(size: 12))
                        .foregroundStyle(label.state == .current ? CelebrationPalette.cream
                                         : label.state == .done ? CelebrationPalette.greenHi : CelebrationPalette.hint)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: centredLabels ? .center : .leading)
                }
            }
        }
    }

    private func segmentView(_ segment: Segment) -> some View {
        GeometryReader { proxy in
            let inner = max(0, proxy.size.width - 4)
            let fillWidth = segment.done ? inner : inner * CGFloat(min(1, max(0, segment.fill)))
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2).fill(gold ? CelebrationPalette.goldSeam : CelebrationPalette.seam)
                Rectangle().fill(CelebrationPalette.empty)
                    .frame(width: inner, height: height - 4).offset(x: 2, y: 2)
                Rectangle().fill(segment.done ? CelebrationPalette.green : CelebrationPalette.orange)
                    .frame(width: fillWidth, height: height - 4).offset(x: 2, y: 2)
                if segment.edge > 0 {
                    Rectangle().fill(CelebrationPalette.segmentEdge)
                        .frame(width: 3, height: height - 4)
                        .offset(x: 2 + max(0, fillWidth - 3), y: 2)
                        .opacity(segment.edge)
                }
                if segment.flash > 0 {
                    Rectangle().fill(Color.white).opacity(segment.flash).padding(-1)
                }
            }
        }
        .frame(height: height)
        .background {
            if gold {
                RoundedRectangle(cornerRadius: 3).fill(CelebrationPalette.gold).padding(-1)
            } else if segment.current {
                RoundedRectangle(cornerRadius: 3).fill(CelebrationPalette.segmentCurrentRing).padding(-1)
            }
        }
        .background {
            if let ring = segment.ring {
                RoundedRectangle(cornerRadius: 2 + 10 * ring)
                    .fill(Color(celebrationHex: 0xFFE93F, opacity: 0.95 * (1 - ring)))
                    .padding(-10 * ring)
            }
        }
        .scaleEffect(x: 1, y: segment.scaleY)
        .offset(y: segment.lift)
    }
}

// MARK: - Rays

/// `.rays`: a repeating conic gradient of 9° gold wedges every 22.5°,
/// faded out radially from 18% to 62% of the half-diagonal.
struct CelebrationRays: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, canvasSize in
                let centre = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let radius = max(canvasSize.width, canvasSize.height)
                var wedges = Path()
                for index in 0..<16 {
                    let start = Angle.degrees(-90 + Double(index) * 22.5)
                    wedges.move(to: centre)
                    wedges.addArc(center: centre, radius: radius, startAngle: start, endAngle: start + .degrees(9), clockwise: false)
                    wedges.closeSubpath()
                }
                context.fill(wedges, with: .color(Color(celebrationHex: 0xFFE93F, opacity: 0.13)))
            }
            .mask(RadialGradient(stops: [.init(color: .black, location: 0.18), .init(color: .clear, location: 0.62)],
                                 center: .center, startRadius: 0, endRadius: hypot(size.width, size.height) / 2))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Motion

/// The prototype's CSS easings and Web Animations keyframes, evaluated at
/// an instant so the celebration draws any moment from its clock alone.
enum Motion {
    static func linear(_ elapsed: Double, from start: Double, duration: Double) -> Double {
        min(1, max(0, (elapsed - start) / duration))
    }

    /// `cubic-bezier(x1, y1, x2, y2)` at progress `t`.
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ t: Double) -> Double {
        let t = min(1, max(0, t))
        if t == 0 || t == 1 { return t }
        func sample(_ a1: Double, _ a2: Double, _ s: Double) -> Double {
            let c = 3 * a1, b = 3 * (a2 - a1) - c, a = 1 - c - b
            return ((a * s + b) * s + c) * s
        }
        func slope(_ a1: Double, _ a2: Double, _ s: Double) -> Double {
            let c = 3 * a1, b = 3 * (a2 - a1) - c, a = 1 - c - b
            return (3 * a * s + 2 * b) * s + c
        }
        var s = t
        for _ in 0..<8 {
            let error = sample(x1, x2, s) - t
            let d = slope(x1, x2, s)
            if abs(error) < 1e-5 || abs(d) < 1e-6 { break }
            s -= error / d
        }
        return sample(y1, y2, min(1, max(0, s)))
    }

    /// Piecewise-linear keyframes: (offset, value) pairs in offset order.
    static func keyframes(_ p: Double, _ frames: [(Double, Double)]) -> Double {
        guard let first = frames.first else { return 0 }
        if p <= first.0 { return first.1 }
        for (lower, upper) in zip(frames, frames.dropFirst()) where p <= upper.0 {
            let span = upper.0 - lower.0
            return span <= 0 ? upper.1 : lower.1 + (upper.1 - lower.1) * (p - lower.0) / span
        }
        return frames.last?.1 ?? 0
    }
}

// MARK: - Anchors

/// Named frames in the celebration's full-screen space.
struct CelebrationAnchors {
    static let space = "diaryCelebration"
    static let coin = "coin"
    static let box = "box"
    static let chest = "chest"
    static func well(_ index: Int) -> String { "well.\(index)" }

    var frames: [String: CGRect] = [:]

    var rewardCentres: [CGPoint] {
        (0..<4).compactMap { frames[Self.well($0)] }.map { CGPoint(x: $0.midX, y: $0.midY) }
    }
}

private struct ChecklistHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct CelebrationAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Publishes this view's frame, rounded to whole points, under `name`.
    func reportFrame(_ name: String?) -> some View {
        background {
            if let name {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .named(CelebrationAnchors.space))
                    Color.clear.preference(key: CelebrationAnchorKey.self, value: [name: CGRect(
                        x: frame.minX.rounded(), y: frame.minY.rounded(),
                        width: frame.width.rounded(), height: frame.height.rounded())])
                }
            }
        }
    }
}

/// Holds the page's generated fireworks, rebuilt only when the page or its
/// anchors change.
final class FireworksCache {
    private var key: String?
    private var cached: FireworksScript?
    private(set) var endMS: Double = 0

    func script(for key: String, make: () -> FireworksScript) -> FireworksScript {
        if key == self.key, let cached { return cached }
        let script = make()
        self.key = key
        cached = script
        endMS = script.endMS
        return script
    }
}
