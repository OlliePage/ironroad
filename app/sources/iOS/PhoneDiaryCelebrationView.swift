import AudioToolbox
import IronroadCore
import SwiftUI

/// The diary celebration's full-screen cover (nt-diary-celebration,
/// DESIGN.md), drawn to match the approved pixel-art prototype
/// (`diary-celebration-design-0928/prototype.html`) element for element:
/// the pixel crest, the seamed tier bar, the parchment chat box, stone
/// tile buttons and the prototype's fireworks. The words are in the house
/// face (`IronroadStyle.font`), not the prototype's Pixelify Sans, whose 5
/// read as S and 0 as 8 (audit F37, F38).
/// One view handles all three page kinds — task checklist card,
/// tier/Elite/diary hero, and the more-than-three-tiers catch-up page —
/// since they share the dim, coin, fireworks and action-row layers
/// (DESIGN.md §1 "Layering"). `PhoneRootScreen` presents this as a
/// `fullScreenCover(isPresented: $queue.isPresenting)`.
///
/// On an iPhone, positions follow the prototype's 390 × 844 stage: the hero
/// body starts 100 pt from the top of the screen, the task card 148 pt, the
/// cross 50 pt, and every time below is a beat from the prototype's beat
/// sheets (0 ms = the dim starts). An iPad's window is arranged by
/// `DiaryCelebrationLayout` and drawn in `PadDiaryCelebration.swift`, to the
/// same beats. How far a page has got is the queue's to keep (`show`), so the
/// two can change places under a page that is still playing.
struct PhoneDiaryCelebrationView: View {
    @ObservedObject var queue: PhoneDiaryCelebrationQueue
    @ObservedObject var diaries: PhoneDiaryStore
    /// A fixed instant for DEBUG review screenshots; nil drives from real time.
    var previewElapsedMS: Int? = nil
    /// Review screens only: start on the chest screen, opened this long ago
    /// (or shut, when nil).
    var previewShowsChest = false
    var previewChestOpenedAgoMS: Int? = nil

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppSoundPreferenceStore.enabledKey) private var soundsEnabled = false

    /// The last arrangement, so a window dragged along the rail's edge does not
    /// flicker between two.
    @State private var style: ShellLayout.Style?
    @State private var hapticPlayer = DiaryCelebrationHapticPlayer()
    /// Where the coin, the ticking row's box and the reward wells actually
    /// sit, read from their live layout so the fireworks fire from them.
    @State var anchors = CelebrationAnchors()
    @State var fireworks = FireworksCache()
    /// Set once the page has nothing left to animate (the fireworks and
    /// embers are spent and the page has settled), so the timeline stops
    /// redrawing a still screen at 60 fps. A claim wakes it again.
    @State private var timelinePaused = false
    /// The task card checklist's natural height, so its scroll view hugs
    /// the rows instead of stretching.
    @State private var checklistHeight: CGFloat = 0

    var claimState: DiaryCelebrationShow.ClaimAll { queue.show.claimAll }
    /// A tap jumped the page to its settled state: the fireworks are gone.
    var skipped: Bool { queue.show.skipped }

    var body: some View {
        if let page = queue.currentPage {
            GeometryReader { safe in
                let safeTop = safe.safeAreaInsets.top
                GeometryReader { full in
                    let window = DiaryCelebrationLayout(size: full.size, safeTop: safeTop, previous: style)
                    ZStack(alignment: .topLeading) {
                        if window.isPad { PadGateBackdrop(isDimmed: true) } else { IronroadStyle.background }
                        TimelineView(.animation(minimumInterval: 1.0 / 60,
                                                paused: timelinePaused || previewElapsedMS != nil || scenePhase != .active)) { context in
                            let elapsed = elapsedMS(page, now: context.date)
                            pageBody(page, elapsed: elapsed, window: window)
                                .onChange(of: elapsed >= pauseAfterMS(page)) { _, done in
                                    if done { timelinePaused = true }
                                }
                        }
                        closeButton(window)
                    }
                    .frame(width: full.size.width, height: full.size.height)
                    // Reported with the crest and the box, from one layout, so
                    // the fireworks are never aimed with half of an old window.
                    .reportFrame(CelebrationAnchors.window)
                    .background { if window.isPad { keys(page) } }
                    .onChange(of: window.style, initial: true) { _, new in style = new }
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
                if phase != .active { hapticPlayer.stop(); queue.leave(page) }
            }
            .onChange(of: claimState) { before, after in
                if before == .claiming, after != .idle { hapticPlayer.play(DiaryCelebrationHaptics.claimBeats()) }
            }
            // The `phone.root` pattern (PhoneRootScreen.swift): without
            // `.contain`, XCUITest could not find `phone.diary.celebration
            // .close`/`.next` by identifier even though the screen rendered.
            .containerIdentifier("phone.diary.celebration")
        } else if style == .pad {
            // The last page has closed and the cover is on its way out.
            PadGateBackdrop(isDimmed: true)
                .overlay(CelebrationPalette.dim.opacity(0.93))
                .ignoresSafeArea()
        }
    }

    private func elapsedMS(_ page: DiaryCelebrationPage, now: Date) -> Double {
        if let previewElapsedMS { return Double(previewElapsedMS) }
        return queue.show.elapsedMS(on: page.id, at: now)
    }

    /// When the page has nothing left to move: the page has settled and its
    /// last ember has faded, and any claim animation has played out.
    private func pauseAfterMS(_ page: DiaryCelebrationPage) -> Double {
        let settle: Double
        switch page {
        case .task(let taskPage): settle = TaskTimes(later: taskPage.pageNumber > 1).actions + 400
        case .tier(let tierPage): settle = HeroTimes(tierPage).settled + 900
        case .catchUp: settle = 1_200
        }
        return max(settle, skipped ? 0 : fireworks.endMS)
    }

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
    func skipToSettled(_ page: DiaryCelebrationPage) -> Bool {
        guard previewElapsedMS == nil, queue.skip(page, toMS: settleMS(page)) else { return false }
        timelinePaused = false
        hapticPlayer.stop()
        return true
    }

    private func startPage(_ page: DiaryCelebrationPage) {
        let chest: DiaryCelebrationShow.Chest? = !previewShowsChest ? nil
            : previewChestOpenedAgoMS.map { .opened(Date().addingTimeInterval(-Double($0) / 1000)) } ?? .closed
        guard queue.begin(page, chest: chest) else { return }
        timelinePaused = false
        let beats: [DiaryCelebrationHapticBeat]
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
        guard soundsEnabled else { return }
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
    private func pageBody(_ page: DiaryCelebrationPage, elapsed: Double, window: DiaryCelebrationLayout) -> some View {
        let size = window.size, safeTop = window.safeTop
        switch page {
        case .task(let taskPage): taskCard(taskPage, elapsed: elapsed, window: window)
        case .tier(let tierPage) where queue.show.chest != nil:
            // One screen for both, so a lid on its way up does not start again
            // when the window changes.
            chestScreen(tierPage, window: window)
                .padding(.top, window.isPad ? 0 : safeTop)
                .frame(width: size.width, height: size.height)
        case .tier(let tierPage) where window.isPad: padTierHero(tierPage, elapsed: elapsed, window: window)
        case .tier(let tierPage): tierHero(tierPage, elapsed: elapsed, size: size, safeTop: safeTop)
        case .catchUp(let catchUpPage) where window.isPad: padCatchUp(catchUpPage, elapsed: elapsed, window: window)
        case .catchUp(let catchUpPage): catchUpHero(catchUpPage, elapsed: elapsed, size: size, safeTop: safeTop)
        }
    }

    /// Over the iPad's gate, which is a little dark already, the dim falls once.
    /// Falling again on each page would flash the whole painting at the player.
    func dim(_ target: Double, elapsed: Double) -> some View {
        let fallen = Motion.linear(elapsed, from: 0, duration: 220)
        return CelebrationPalette.dim.opacity(style == .pad ? (1 - (1 - target) / 0.7) * (queue.index > 0 ? 1 : fallen)
                                              : target * fallen)
    }

    /// `.el` reveal: opacity over 220 ms, rising 8 pt with a small overshoot.
    func reveal(_ elapsed: Double, at start: Double, group: Int = 2) -> (opacity: Double, offset: CGFloat) {
        let opacity = Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: start, duration: 220))
        let rise = Motion.bezier(0.2, 0.9, 0.3, 1.25, Motion.linear(elapsed, from: start, duration: 260))
        return (opacity, CGFloat(8 * (1 - rise)))
    }

    func shown(_ elapsed: Double, at start: Double) -> Bool { elapsed >= start }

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

    private func taskCard(_ page: DiaryCelebrationTaskPage, elapsed: Double, window: DiaryCelebrationLayout) -> some View {
        let size = window.size, safeTop = window.safeTop
        let look = window.isPad ? DiaryTaskCardLook.pad : .phone
        let later = page.pageNumber > 1
        let times = TaskTimes(later: later)
        let current = page.rows.first { $0.id == page.tickedRowID } ?? page.rows.first
        let info = current.map { diaryInfo(forTaskID: $0.id) }
        let glyph = PixelSprite.glyph(forDiaryIcon: info?.icon ?? "book")
        let cardReveal = later ? (opacity: 1.0, offset: CGFloat(0)) : cardRise(elapsed, at: times.card)
        let listReveal = later ? (opacity: 1.0, offset: CGFloat(0)) : reveal(elapsed, at: times.list, group: 1)
        let top = max(148, safeTop + 86)
        let room = window.isPad ? size.height
            : max(200, size.height - top - max(20, safeBottom(size: size, safeTop: safeTop)))
        return ZStack(alignment: .topLeading) {
            dim(0.88, elapsed: elapsed)
            VStack(spacing: look.spacing) {
                workoutHeader(page, look: look)
                    .opacity(listReveal.opacity).offset(y: listReveal.offset)
                HStack(spacing: look.crestGap) {
                    crest(glyph: glyph, gold: false, scale: 2, elapsed: elapsed, at: times.coin, drop: false)
                        .frame(width: 72, height: 72)
                        .reportFrame(CelebrationAnchors.coin)
                    VStack(alignment: .leading, spacing: look.barGap) {
                        if let current {
                            Text("\(current.diaryName.uppercased()) DIARY · \(DiaryCopy.tierName(current.tier).uppercased())")
                                .font(IronroadStyle.font(.label, size: 16)).tracking(1.5)
                                .foregroundStyle(CelebrationPalette.cream)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .opacity(later ? 1 : reveal(elapsed, at: times.coin, group: 0).opacity)
                                .accessibilityIdentifier("phone.diary.celebration.kicker")
                            taskBar(page: page, row: current, info: info, elapsed: elapsed, times: times, look: look)
                                .opacity(later ? 1 : reveal(elapsed, at: times.coin, group: 1).opacity)
                        }
                    }
                    .frame(maxWidth: look.barWidth, alignment: .leading)
                }
                // The checklist scrolls inside the card when the card would
                // not otherwise fit (an SE-sized phone, large Dynamic Type,
                // a collapsed visit of more than three tasks), so Next and
                // Skip all stay on screen. It hugs its rows when they fit.
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: look.rowSpacing) {
                        ForEach(Array(page.rows.enumerated()), id: \.element.id) { index, row in
                            checklistRow(row, index: index, page: page, elapsed: elapsed, times: times, look: look)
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
                chatBox(lines: [(page.chatLine, times.chat)], minHeight: 0, elapsed: elapsed, revealAt: times.chat,
                        padding: look.chatPadding)
                if let summary = page.summaryLine {
                    let r = reveal(elapsed, at: times.summary)
                    Text(summary).font(IronroadStyle.font(.body, size: 17)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.greenHi)
                        .opacity(r.opacity).offset(y: r.offset)
                        .accessibilityIdentifier("phone.diary.celebration.summary")
                } else if !window.isPad {
                    Color.clear.frame(height: 0)
                }
                if !window.isPad { Color.clear.frame(height: 16) }
                taskActions(page: page, elapsed: elapsed, at: times.actions, look: look)
                    .padding(.top, look.actionsTop)
                if !page.isSession {
                    let r = reveal(elapsed, at: times.actions)
                    Text(DiaryCopy.taskCardHint.uppercased())
                        .font(IronroadStyle.font(.label, size: 15)).tracking(1)
                        .lineLimit(1)
                        .foregroundStyle(CelebrationPalette.hint)
                        .opacity(r.opacity).offset(y: r.offset)
                }
            }
            .padding(look.padding)
            .background(CelebrationPalette.card)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(CelebrationPalette.bronze, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .background(RoundedRectangle(cornerRadius: 8).fill(CelebrationPalette.outerRing).padding(-2))
            .shadow(color: .black.opacity(0.65), radius: 20, y: 14)
            .frame(width: look.width)
            .padding(.horizontal, 12)
            .padding(.vertical, look.verticalMargin)
            .frame(width: size.width)
            .frame(maxHeight: room, alignment: window.isPad ? .center : .top)
            .opacity(cardReveal.opacity)
            .offset(y: (window.isPad ? 0 : top) + cardReveal.offset)

            if !skipped, let script = taskScript(page, window: window) {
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
        let opacity = Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: start, duration: 220))
        let rise = Motion.bezier(0.2, 0.9, 0.3, 1.25, Motion.linear(elapsed, from: start, duration: 260))
        return (opacity, CGFloat(18 * (1 - rise)))
    }

    private func workoutHeader(_ page: DiaryCelebrationTaskPage, look: DiaryTaskCardLook) -> some View {
        HStack {
            Text(DiaryCopy.workoutHeader(page.workoutName))
                .font(IronroadStyle.font(.label, size: 15)).tracking(1.5)
                .foregroundStyle(CelebrationPalette.header)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            if page.isSession {
                HStack(spacing: look.pipGap) {
                    ForEach(1...page.pageCount, id: \.self) { number in
                        Rectangle()
                            .fill(number == page.pageNumber ? CelebrationPalette.gold
                                  : number < page.pageNumber ? CelebrationPalette.pipPast : CelebrationPalette.empty)
                            .frame(width: look.pip, height: look.pip)
                            .overlay(Rectangle().strokeBorder(CelebrationPalette.seam, lineWidth: 1))
                    }
                    Text("\(page.pageNumber) of \(page.pageCount)")
                        .font(IronroadStyle.font(.number, size: 15)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.cream)
                }
            }
        }
        .frame(minHeight: 16)
    }

    private func checklistRow(_ row: DiaryCelebrationChecklistRow, index: Int, page: DiaryCelebrationTaskPage,
                              elapsed: Double, times: TaskTimes, look: DiaryTaskCardLook) -> some View {
        let isTarget = row.id == page.tickedRowID
        let isDone = row.state == .done || (isTarget && shown(elapsed, at: times.tick))
        let showsProgress = row.state == .done || (isTarget && shown(elapsed, at: times.progress))
        let isCurrent = row.state == .current
        let info = diaryInfo(forTaskID: row.id)
        let tickAge = elapsed - times.tick
        let boxScale = isTarget && tickAge >= 0 && tickAge < 300
            ? Motion.keyframes(Motion.bezier(0, 0, 0.58, 1, tickAge / 300), [(0, 0.6), (0.55, 1.3), (1, 1)]) : 1
        let ringProgress = isTarget && tickAge >= 0 && tickAge < 500 ? tickAge / 500 : nil
        return VStack(alignment: .leading, spacing: look.progressGap) {
            HStack(alignment: .center, spacing: look.rowGap) {
                DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: info.icon), gold: false, scale: 1)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: look.rowTextGap) {
                    Text(row.taskText)
                        .font(IronroadStyle.font(.body, size: look.taskText))
                        .foregroundStyle(isDone ? CelebrationPalette.muted : CelebrationPalette.cream)
                        .strikethrough(isDone, color: CelebrationPalette.strike)
                        // CSS lines here are 18.5 pt apart (the row's
                        // 16 pt strut sets the line box, not the 14 pt text).
                        .lineSpacing(2.6)
                        .padding(.vertical, 1)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.rowLabel)
                        .font(IronroadStyle.font(.label, size: look.rowLabel)).tracking(0.5)
                        .foregroundStyle(CelebrationPalette.header)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                tickBox(done: isDone, side: look.box)
                    .scaleEffect(boxScale)
                    .frame(width: 26)
                    .reportFrame(isTarget ? CelebrationAnchors.box : nil)
            }
            // The iPad's card stands in the middle of the window, so the line
            // about to appear has its room from the start: a card that grew
            // under the burst would move as the burst goes off.
            if showsProgress || (look.keepsProgressRoom && isTarget) {
                progressLine(row.progressLine)
                    .padding(.leading, 36 + look.rowGap)
                    .opacity(showsProgress ? 1 : 0)
            }
        }
        // CSS padding 7 × 8 inside a 1 pt border.
        .padding(.vertical, look.rowPadding.height).padding(.horizontal, look.rowPadding.width)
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
        return text.font(IronroadStyle.font(.body, size: 15))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `.box`: a 24 pt sunken box with a bronze border that fills green
    /// with a pixel tick when the row is done.
    private func tickBox(done: Bool, side: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(done ? CelebrationPalette.green : CelebrationPalette.box)
            Rectangle().strokeBorder(done ? CelebrationPalette.boxDoneBorder : CelebrationPalette.bronze, lineWidth: 2)
            if !done { Rectangle().strokeBorder(Color.black, lineWidth: 1).padding(2) }
            if done { PixelSpriteView(sprite: .tick, scale: 2) }
        }
        .frame(width: side, height: side)
    }

    private func taskBar(page: DiaryCelebrationTaskPage, row: DiaryCelebrationChecklistRow,
                         info: DiaryInfo?, elapsed: Double, times: TaskTimes, look: DiaryTaskCardLook) -> some View {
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
                let growth = Motion.bezier(0.3, 0.7, 0.3, 1, Motion.linear(elapsed, from: times.grow, duration: times.growDuration))
                segment.fill = (Double(before) + Double(now - before) * growth) / Double(total)
                segment.current = true
                let edgeAge = elapsed - times.grow - 200
                if edgeAge >= 0, edgeAge < 520 {
                    segment.edge = Motion.keyframes(edgeAge / 520, [(0, 0), (0.6, 1), (1, 0)])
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
            .frame(maxWidth: look.barWidth)
            .accessibilityIdentifier("phone.diary.celebration.bar")
    }

    private func taskActions(page: DiaryCelebrationTaskPage, elapsed: Double, at start: Double,
                             look: DiaryTaskCardLook) -> some View {
        let r = reveal(elapsed, at: start)
        let live = shown(elapsed, at: start)
        return Group {
            if page.isSession && !page.isLastPage {
                HStack(spacing: look.buttonGap) {
                    Button(DiaryCopy.skipAll, action: queue.closeAll)
                        .buttonStyle(CelebrationButtonStyle())
                        .padHover(cornerRadius: 4)
                        .accessibilityIdentifier("phone.diary.celebration.skip-all")
                    Button(DiaryCopy.nextAction, action: queue.advance)
                        .buttonStyle(CelebrationButtonStyle(kind: .primary))
                        .padHover(cornerRadius: 4)
                        .accessibilityIdentifier("phone.diary.celebration.next")
                }
            } else {
                Button(DiaryCopy.continueAction, action: queue.advance)
                    .buttonStyle(CelebrationButtonStyle(kind: .primary))
                    .padHover(cornerRadius: 4)
                    .accessibilityIdentifier("phone.diary.celebration.continue")
            }
        }
        .opacity(r.opacity).offset(y: r.offset)
        .allowsHitTesting(live)
    }

    private func taskScript(_ page: DiaryCelebrationTaskPage, window: DiaryCelebrationLayout) -> FireworksScript? {
        guard let box = anchors.frames[CelebrationAnchors.box], let coin = anchors.frames[CelebrationAnchors.coin] else { return nil }
        let key = "task.\(DiaryCelebrationPage.task(page).id).\(Int(box.midX)).\(Int(box.midY)).\(Int(coin.midX)).\(Int(coin.midY)).\(window.isPad)"
        return fireworks.script(for: key) {
            DiaryFireworksPlan.task(box: CGPoint(x: box.midX, y: box.midY), coin: CGPoint(x: coin.midX, y: coin.midY),
                                    rowIndex: page.pageNumber - 1, pageCount: page.pageCount,
                                    isLastOfSession: page.isSession && page.isLastPage,
                                    isLaterPage: page.pageNumber > 1, screen: window.size,
                                    reach: .init(scale: window.taskSpread))
        }
    }

    // MARK: - Tier / Elite / diary hero

    /// The hero's beats, from `DiaryCelebrationHeroTimeline`.
    struct HeroTimes {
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
        let wrap: CGFloat = diaryMode ? 120 : 144
        let top = max(100, safeTop + 40)
        let coin = anchors.frames[CelebrationAnchors.coin]
        return ZStack(alignment: .topLeading) {
            dim(diaryMode ? 0.95 : 0.93, elapsed: elapsed)
            if let coin {
                coinBackdrop(centre: CGPoint(x: coin.midX, y: coin.midY), glow: wrap + 92, rays: wrap + 220, elapsed: elapsed,
                             glowAt: times.glow, bounceGlow: !big)
            }
            if !skipped, let script = heroScript(page) {
                DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                    .frame(width: size.width, height: size.height)
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: diaryMode ? 8 : 10) {
                    heroKicker(page, elapsed: elapsed, at: times.kicker)
                    crest(glyph: PixelSprite.glyph(forDiaryIcon: page.icon), gold: page.isGold, scale: diaryMode ? 3 : 4,
                          elapsed: elapsed, at: times.crest, drop: true, dropDuration: times.crestDuration)
                        .frame(width: wrap, height: wrap)
                        .reportFrame(CelebrationAnchors.coin)
                    heroBar(page, elapsed: elapsed, times: times)
                    heroHeadline(page, elapsed: elapsed, at: times.headline)
                    heroChat(page, elapsed: elapsed, times: times)
                    if let lastTask = page.lastTaskText {
                        let r = reveal(elapsed, at: times.detail)
                        Text(lastTask)
                            .font(IronroadStyle.font(.body, size: 17))
                            .foregroundStyle(CelebrationPalette.muted)
                            .lineSpacing(1.6)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 330)
                            .fixedSize(horizontal: false, vertical: true)
                            .opacity(r.opacity).offset(y: r.offset)
                    }
                    if !page.rewardItems.isEmpty {
                        rewardChest(page, elapsed: elapsed, at: times.reward)
                    }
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
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { skipToSettled(.tier(page)) }
    }

    func heroScript(_ page: DiaryCelebrationTierPage) -> FireworksScript? {
        guard let coin = anchors.frames[CelebrationAnchors.coin],
              let size = anchors.frames[CelebrationAnchors.window]?.size else { return nil }
        let window = DiaryCelebrationLayout(size: size, safeTop: 0, previous: style)
        // Built once per page and window from the coin's first settled layout
        // (the hero lays every element out from the first frame, fading them
        // in by opacity), so scrolling the hero never rebuilds the show. An
        // iPad's crest is still on its way when a turn is first reported, so
        // there the show is built again until the crest has arrived.
        var key = "hero.\(DiaryCelebrationPage.tier(page).id).\(Int(size.width))x\(Int(size.height)).\(window.isPad)"
        if window.isPad { key += ".\(Int(coin.midX)).\(Int(coin.midY))" }
        return fireworks.script(for: key) {
            let centre = CGPoint(x: coin.midX, y: coin.midY)
            fireworks.centre = centre
            let timeline = HeroTimes(page).timeline
            let reach = DiaryFireworksPlan.Reach(scale: window.spread, acrossWindow: window.standsInHalves)
            return page.intensity == .eliteOrDiary
                ? DiaryFireworksPlan.eliteOrDiary(coin: centre, screen: size, timeline: timeline, reach: reach)
                : DiaryFireworksPlan.tier(coin: centre, screen: size, timeline: timeline, reach: reach)
        }
    }

    /// The iPad's one burst for several diaries, from behind the headline.
    func catchUpScript(_ page: DiaryCelebrationCatchUpPage) -> FireworksScript? {
        guard let headline = anchors.frames[CelebrationAnchors.coin],
              let size = anchors.frames[CelebrationAnchors.window]?.size else { return nil }
        let window = DiaryCelebrationLayout(size: size, safeTop: 0, previous: style)
        let place = "\(Int(size.width))x\(Int(size.height)).\(Int(headline.midX)).\(Int(headline.midY))"
        let key = "catchUp.\(DiaryCelebrationPage.catchUp(page).id).\(place)"
        return fireworks.script(for: key) {
            DiaryFireworksPlan.catchUp(centre: CGPoint(x: headline.midX, y: headline.midY), screen: size,
                                       reach: .init(scale: window.spread))
        }
    }

    func heroKicker(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double) -> some View {
        let r = reveal(elapsed, at: start, group: 0)
        return Text(page.kicker)
            .font(IronroadStyle.font(.label, size: 17)).tracking(2.5)
            .lineLimit(1)
            .foregroundStyle(CelebrationPalette.heroKicker)
            .opacity(r.opacity).offset(y: r.offset)
            .accessibilityIdentifier("phone.diary.celebration.kicker")
    }

    /// The pixel crest, dropping in with a thud on a hero (`crestIn(big)`)
    /// or popping on a task card.
    func crest(glyph: PixelSprite, gold: Bool, scale: CGFloat, elapsed: Double, at start: Double, drop: Bool,
               dropDuration: Double = 340) -> some View {
        var opacity = 1.0, offset = 0.0, zoom = 1.0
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
        return DiaryCrestView(glyph: glyph, gold: gold, scale: scale)
            .scaleEffect(zoom)
            .offset(y: offset)
            .opacity(opacity)
    }

    /// The coin's glow and slowly turning gold rays, on the layer under the
    /// fireworks (`#celbg`): the glow is the crest box plus 92 pt, the rays
    /// plus 220 pt.
    func coinBackdrop(centre: CGPoint, glow glowSize: CGFloat, rays raysSize: CGFloat, elapsed: Double, glowAt: Double,
                      bounceGlow: Bool) -> some View {
        let glowOpacity = Motion.linear(elapsed, from: glowAt, duration: 400)
        let glowScale = !bounceGlow ? 1
            : 1.5 - 0.5 * Motion.bezier(0, 0, 0.58, 1, Motion.linear(elapsed, from: glowAt, duration: 600))
        let raysOpacity = Motion.linear(elapsed, from: glowAt, duration: 500)
        let turn = max(0, elapsed - glowAt).truncatingRemainder(dividingBy: 24_000) / 24_000 * 360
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
    }

    /// The hero's own four-segment bar (`.cbar`): the finished tier opens
    /// one task short in orange, fills at 620 ms and turns green at 1,000 ms
    /// with a white flash, a gold ring and a bounce; a whole diary flashes
    /// every segment in turn and takes a gold rim at 1,480 ms.
    func heroBar(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes, width: CGFloat = 300) -> some View {
        let r = reveal(elapsed, at: times.bar, group: 1)
        var segments: [CelebrationTierBar.Segment] = []
        var labels: [CelebrationTierBar.Label] = []
        if let rank = page.rank {
            segments = (1...rank.count).map { number in
                number == rank.number ? risingSegment(from: 0.8, elapsed: elapsed, times: times)
                    : .init(fill: number < rank.number ? 1 : 0, done: number < rank.number)
            }
        }
        for (index, tier) in DiaryTier.allCases.enumerated() where page.rank == nil {
            let marker = page.tierMarkers.first { $0.id == tier }
            let total = marker?.taskCount ?? 0
            var segment = CelebrationTierBar.Segment()
            var labelState: CelebrationTierBar.Label.State = (marker?.kind == .done) ? .done : .plain
            if tier == page.tier {
                segment = risingSegment(from: total > 0 ? Double(max(0, total - 1)) / Double(total) : 0,
                                        elapsed: elapsed, times: times)
                labelState = segment.done ? .done : .current
            } else {
                segment.done = marker?.kind == .done
                segment.fill = marker?.fillFraction ?? 0
            }
            if page.isDiaryComplete {
                let age = elapsed - times.sweep - Double(index) * times.sweepStep
                if age >= 0, age < 300 { segment.flash = max(segment.flash, Motion.keyframes(age / 300, [(0, 0), (0.5, 0.95), (1, 0)])) }
                if age >= 0, age < 260 { segment.lift = -4 * Motion.keyframes((age / 260 * 3).rounded(.down) / 3, [(0, 0), (0.5, 1), (1, 0)]) }
            }
            segments.append(segment)
            labels.append(.init(text: DiaryCopy.tierName(tier), state: labelState))
        }
        let goldRim = page.isDiaryComplete && shown(elapsed, at: times.goldRim)
        return CelebrationTierBar(segments: segments, labels: labels, height: 18, gold: goldRim, centredLabels: true)
            .frame(maxWidth: width)
            .opacity(r.opacity).offset(y: r.offset)
            .accessibilityIdentifier("phone.diary.celebration.bar")
    }

    /// The part of the bar that this page finishes, filling from `almost`.
    private func risingSegment(from almost: Double, elapsed: Double, times: HeroTimes) -> CelebrationTierBar.Segment {
        var segment = CelebrationTierBar.Segment()
        let growth = Motion.bezier(0.3, 0.7, 0.3, 1, Motion.linear(elapsed, from: times.grow, duration: times.growDuration))
        segment.fill = almost + (1 - almost) * growth
        segment.current = true
        segment.done = shown(elapsed, at: times.complete)
        let edgeAge = elapsed - times.grow - 200
        if edgeAge >= 0, edgeAge < 520 { segment.edge = Motion.keyframes(edgeAge / 520, [(0, 0), (0.6, 1), (1, 0)]) }
        let age = elapsed - times.complete
        if age >= 0, age < 260 {
            segment.flash = 1 - Motion.bezier(0, 0, 0.58, 1, age / 260)
            segment.scaleY = 1.5 - 0.5 * Motion.bezier(0.3, 1.6, 0.5, 1, age / 260)
        }
        if age >= 0, age < 700 { segment.ring = Motion.bezier(0, 0, 0.58, 1, age / 700) }
        return segment
    }

    func heroHeadline(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double) -> some View {
        var zoom = 1.0, opacity = 1.0
        let age = elapsed - start
        if age < 0 { opacity = 0 } else if age < 300 {
            let p = Motion.bezier(0, 0, 0.58, 1, age / 300)
            zoom = Motion.keyframes(p, [(0, 0.5), (0.6, 1.12), (1, 1)])
            opacity = Motion.keyframes(p, [(0, 0), (0.6, 1), (1, 1)])
        }
        let diary = page.isDiaryComplete
        return Text(page.headline)
            .font(IronroadStyle.font(.title, size: diary ? 48 : 45)).tracking(1)
            .foregroundStyle(diary ? CelebrationPalette.diaryHeadline : CelebrationPalette.gold)
            .lineLimit(1).minimumScaleFactor(0.6)
            // CSS `line-height: 1`: the line box is exactly the font size,
            // tighter than the face's natural 1.2.
            .padding(.vertical, diary ? -3.8 : -3.6)
            .shadow(color: diary ? Color(celebrationHex: 0xFFE93F, opacity: 0.45) : .clear, radius: diary ? 9 : 0)
            .shadow(color: diary ? CelebrationPalette.diaryHeadlineShadow : CelebrationPalette.headlineShadow, radius: 0, x: 3, y: 3)
            .scaleEffect(zoom)
            .opacity(opacity)
            .accessibilityIdentifier("phone.diary.celebration.headline")
    }

    func heroChat(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes,
                  padding: CGSize = DiaryTaskCardLook.phone.chatPadding) -> some View {
        var lines: [(String, Double)] = [(page.chatLine, times.typing)]
        if let second = page.secondChatLine { lines.append((second, times.secondLine)) }
        return chatBox(lines: lines, minHeight: 68, elapsed: elapsed, revealAt: times.chat, padding: padding)
    }

    // MARK: - Chat box

    /// The OSRS chat box (`.chat`): parchment, ink, a 3 pt bronze border
    /// with a lighter inner line, "Well done!"/"Congratulations!" and the
    /// diary's name in red-brown, typed out ten milliseconds a letter with a
    /// blinking caret. The whole sentence is laid out from the start and
    /// revealed by colour, so the box never grows line by line.
    private func chatBox(lines: [(String, Double)], minHeight: CGFloat, elapsed: Double, revealAt: Double,
                         padding: CGSize) -> some View {
        let r = reveal(elapsed, at: revealAt)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                typedLine(line.0, startAt: line.1, elapsed: elapsed)
            }
        }
        .font(IronroadStyle.font(.body, size: 20))
        .lineSpacing(1.3)
        .frame(maxWidth: .infinity, minHeight: max(0, minHeight - 22), alignment: .topLeading)
        // CSS padding 8 × 10 inside a 3 pt border.
        .padding(.vertical, padding.height).padding(.horizontal, padding.width)
        .background(CelebrationPalette.parchment)
        .overlay(RoundedRectangle(cornerRadius: 1).strokeBorder(CelebrationPalette.chatInnerLine, lineWidth: 1).padding(3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(CelebrationPalette.bronze, lineWidth: 3))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .background(RoundedRectangle(cornerRadius: 4).fill(CelebrationPalette.outerRing).padding(-1))
        .opacity(r.opacity).offset(y: r.offset)
        .accessibilityIdentifier("phone.diary.celebration.chat")
    }

    private func typedLine(_ full: String, startAt: Double, elapsed: Double) -> Text {
        let characters = Array(full)
        let count = max(0, min(characters.count, Int((elapsed - startAt) / Double(DiaryCelebrationHeroTimeline.msPerCharacter))))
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

    /// The reward on the celebration page is only a small closed chest with
    /// a gentle glint (Ollie, 28 Sep 2026: "chest only. click continue.
    /// chest opens with items out of chest"). Continue takes the player to
    /// the chest screen (`PhoneDiaryRewardChestScreen`), which reuses the
    /// Roadwarden casket reveal; nothing opens here.
    private static let miniChestSize: CGFloat = 132

    func rewardChest(_ page: DiaryCelebrationTierPage, elapsed: Double, at start: Double,
                     size: CGFloat = miniChestSize) -> some View {
        let p = Motion.linear(elapsed, from: start, duration: 450)
        let arrival = Motion.bezier(0, 0, 0.58, 1, p)
        let rise = 24 * (1 - Motion.bezier(0.2, 0.9, 0.3, 1.2, p))
        let bob = 2 * sin(max(0, elapsed - start - 450) / 1_000 * 2 * .pi / 2.4)
        return VStack(spacing: 4) {
            Text(DiaryCopy.rewardChestLabel.uppercased())
                .font(IronroadStyle.font(.label, size: 15)).tracking(2)
                .lineLimit(1)
                .foregroundStyle(CelebrationPalette.header)
            ZStack {
                Image(RoadwardenCasketRig.closedImageName).resizable().scaledToFit()
                chestGlint(elapsed: elapsed, from: start + 700, size: size)
            }
            .frame(width: size, height: size)
            .offset(y: bob)
        }
        .offset(y: rise)
        .opacity(arrival)
        .accessibilityIdentifier("phone.diary.celebration.chest")
    }

    /// A glint sweeping across the shut chest every 2.6 s.
    private func chestGlint(elapsed: Double, from start: Double, size: CGFloat) -> some View {
        let cycle = max(0, elapsed - start).truncatingRemainder(dividingBy: 2_600) / 600
        return LinearGradient(stops: [
            .init(color: .clear, location: 0.42), .init(color: .white.opacity(0.38), location: 0.5),
            .init(color: .clear, location: 0.58)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
        .frame(width: size * 0.8, height: size * 1.6)
        .rotationEffect(.degrees(20))
        .offset(x: size * (-1.1 + 2.2 * min(1, cycle)))
        .opacity(cycle < 1 ? 1 : 0)
        .blendMode(.plusLighter)
        .mask(Image(RoadwardenCasketRig.closedImageName).resizable().scaledToFit())
        .allowsHitTesting(false)
    }

    /// The chest screen for this tier's rewards, shown in place of the hero
    /// after Continue.
    private func chestScreen(_ page: DiaryCelebrationTierPage, window: DiaryCelebrationLayout) -> some View {
        PhoneDiaryRewardChestScreen(
            diaryName: page.diaryName, tier: page.tier, items: page.rewardItems,
            phase: queue.show.chest ?? .closed, window: window,
            open: { queue.openChest(page) }, done: queue.advance, haptics: hapticPlayer,
            previewOpenedAgoMS: previewChestOpenedAgoMS)
    }

    /// The reward's pixel sprite: the prototype's lamp for every tier lamp,
    /// its hood for the Mountain Hood. The other Elite cosmetics have no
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

    /// `.msg`: the catch-up page's line after Claim all, or its failure.
    @ViewBuilder
    func claimMessage(landed: Bool) -> some View {
        switch claimState {
        case .claimed:
            Text(DiaryCopy.claimedIntoInventory).foregroundStyle(CelebrationPalette.greenHi)
                .font(IronroadStyle.font(.body, size: 16))
        case .failed:
            Text(DiaryCopy.claimOfflineMessage).foregroundStyle(CelebrationPalette.error)
                .font(IronroadStyle.font(.body, size: 16))
                .multilineTextAlignment(.center)
        default:
            EmptyView()
        }
    }

    static func opensChest(_ page: DiaryCelebrationTierPage) -> Bool { !page.alreadyClaimed && !page.rewardItems.isEmpty }

    /// Continue (to the chest screen, or straight on for a tier already
    /// claimed) and the quiet See diary, which leaves the chest unopened: its
    /// reward waits in the diary.
    func heroActions(_ page: DiaryCelebrationTierPage, elapsed: Double, times: HeroTimes) -> some View {
        let r = reveal(elapsed, at: times.actions)
        let live = shown(elapsed, at: times.actions)
        let settled = shown(elapsed, at: times.settled)
        var pulseScale = 1.0, pulseRing = 0.0
        let age = elapsed - times.settled
        if age >= 0, age < 900 {
            let p = Motion.bezier(0.42, 0, 0.58, 1, age / 900)
            pulseScale = Motion.keyframes(p, [(0, 1), (0.5, 1.045), (1, 1)])
            pulseRing = Motion.keyframes(p, [(0, 0), (0.5, 1), (1, 0)])
        }
        let opensChest = Self.opensChest(page)
        return VStack(spacing: 8) {
            Button(DiaryCopy.continueAction) {
                if opensChest { queue.showChest() } else { queue.advance() }
            }
            .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true, pulse: settled && opensChest))
            .padHover(cornerRadius: 4)
            .background {
                if pulseRing > 0, opensChest {
                    RoundedRectangle(cornerRadius: 6 + 7 * pulseRing)
                        .fill(CelebrationPalette.gold.opacity(1 - pulseRing))
                        .padding(-9 * pulseRing)
                }
            }
            .scaleEffect(opensChest ? pulseScale : 1)
            .accessibilityIdentifier("phone.diary.celebration.continue")
            if page.rank == nil {
                Button(DiaryCopy.seeDiary, action: queue.advance)
                    .buttonStyle(CelebrationButtonStyle(kind: .quiet))
                    .padHover(cornerRadius: 4)
                    .accessibilityIdentifier("phone.diary.celebration.see-diary")
            }
        }
        .opacity(r.opacity).offset(y: r.offset)
        .allowsHitTesting(live)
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
            DiaryFireworksLayer(script: script, elapsedMS: elapsed, front: false)
                .frame(width: size.width, height: size.height)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    Text(DiaryCopy.severalDiariesAdvanced)
                        .font(IronroadStyle.font(.title, size: 38)).tracking(1)
                        .foregroundStyle(CelebrationPalette.gold)
                        .shadow(color: CelebrationPalette.headlineShadow, radius: 0, x: 3, y: 3)
                        .multilineTextAlignment(.center)
                    ForEach(page.items) { item in
                        HStack {
                            Text("\(item.diaryName) · \(DiaryCopy.tierName(item.tier))")
                                .font(IronroadStyle.font(.body, size: 20)).foregroundStyle(CelebrationPalette.cream)
                            Spacer()
                            if item.alreadyClaimed || claimState == .claimed {
                                Text(DiaryCopy.claimed).font(IronroadStyle.font(.body, size: 16))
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
                            Button(DiaryCopy.claimAll) { queue.claimAll(page) }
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
    /// cross, 50 pt from the top and 12 pt from the right on an iPhone.
    private func closeButton(_ window: DiaryCelebrationLayout) -> some View {
        Button(action: queue.closeAll) {
            ZStack {
                StoneBevel(fill: CelebrationPalette.stone)
                PixelSpriteView(sprite: .cross, scale: 2)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 4)
        .accessibilityIdentifier("phone.diary.celebration.close")
        .offset(x: window.size.width - 44 - (window.isPad ? DiaryCelebrationLayout.crossInset : 12),
                y: window.isPad ? window.crossTop : max(50, window.safeTop + 3))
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
                        .font(IronroadStyle.font(.body, size: 15))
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
    static let window = "window"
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
    /// The crest's centre the script was built round.
    var centre = CGPoint.zero

    func script(for key: String, make: () -> FireworksScript) -> FireworksScript {
        if key == self.key, let cached { return cached }
        let script = make()
        self.key = key
        cached = script
        endMS = script.endMS
        return script
    }
}
