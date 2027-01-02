import IronroadCore
import SwiftUI

/// The parchment page's own ink colours (review round 3): several of the
/// app-wide dark-background tokens read fine there but are close to
/// unreadable on the cream parchment (`IronroadStyle.cream`, #F2E6C9) — the
/// mint `IronroadStyle.progress` for evidence/strike-through/the completed
/// heading, and the bright `IronroadStyle.decayText` for the struck-out
/// note. Every colour below is checked at ≥4.5:1 against #F2E6C9.
enum ParchmentInk {
    /// Done evidence text, and the completed tier's heading/count. 5.0:1.
    static let doneGreen = Color(red: 0x3F / 255, green: 0x6B / 255, blue: 0x3A / 255)
    /// A done task's own (struck-through) sentence. 4.9:1.
    static let doneText = Color(red: 0x6E / 255, green: 0x60 / 255, blue: 0x48 / 255)
    /// Secondary text: counts, captions, the reward row, the motto. 6.9:1.
    static let secondaryText = Color(red: 0x5A / 255, green: 0x4A / 255, blue: 0x30 / 255)
    /// The struck-out note. 7.5:1.
    static let struckRed = Color(red: 0x8B / 255, green: 0x1A / 255, blue: 0x10 / 255)
}


/// Challenges opens achievements directly. Visitors has a permanent board;
/// its marker still belongs only to a current encounter.
struct PhoneNoticeBoardScreen<Board: View>: View {
    @ObservedObject var diaries: PhoneDiaryStore
    @Binding var presentation: ChallengesPresentation
    let place: ChallengesPlace
    var isActive: Bool
    /// nt-diary-notices: set when a tapped tier/diary push is already
    /// acknowledged (`PhoneDiaryCelebrationQueue.handlePushTap`'s
    /// `.openDiary` outcome) — shows Achievements and pushes this diary's
    /// own page, then clears itself. `.constant(nil)` elsewhere.
    var openDiaryID: Binding<DiaryID?> = .constant(nil)
    @ViewBuilder var board: () -> Board

    private var selection: Binding<ChallengesPresentation.Section> {
        Binding(get: { presentation.selectedSection }, set: { presentation.select($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            StoneTwoWaySwitch(
                tabs: [ChallengesPresentation.Section.achievements, .visitor], selection: selection,
                font: IronroadStyle.gameFont(size: 15),
                label: { $0 == .visitor ? RandomEventPresentationCopy.visitorsTab : DiaryCopy.achievementsTab },
                identifier: { $0 == .visitor ? "notice-board.tab-switch.visitor" : "notice-board.tab-switch.achievements" },
                seedBase: 3_400,
                onTap: { if $0 == .achievements { place.close() } }
            )
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background(IronroadStyle.background)
            .containerIdentifier("notice-board.tab-switch")
            if presentation.showsVisitor {
                board()
            } else {
                PhoneAchievementsScreen(diaries: diaries, place: place)
            }
        }
        .background(IronroadStyle.background)
        .task { await diaries.refresh() }
        // The timed mark-all-seen on a visible Achievements list (review
        // finding 3) is superseded on this branch: the diary celebration
        // (nt-diary-celebration) is the primary moment for a notice and
        // acknowledges each task itself on advance or close. A second,
        // timer-based acknowledgement racing it could mark a notice seen
        // before the celebration ever got to show it (coordinator review
        // 28 Sep, should-fix 6).
        .onChange(of: openDiaryID.wrappedValue) { place.land(on: openDiaryID, in: $presentation) }
        // `.onChange` never fires for a value a view already carries on its
        // first appearance (this screen is only built once `.quests` is
        // first opened), so a push tap that opens it in the same update
        // would otherwise never navigate.
        .onAppear { place.land(on: openDiaryID, in: $presentation) }
        #if DEBUG
        .task(id: diaries.book != nil) { await place.start(in: diaries.book, showing: $presentation) }
        #endif
    }
}

/// "ACHIEVEMENT DIARIES": the notices strip, then one stone row per diary
/// (`design/…/Main.dc.html`). A diary page pushed from here is left by
/// tapping Achievements in the temporary switch or the contextual return control.
struct PhoneAchievementsScreen: View {
    @ObservedObject var diaries: PhoneDiaryStore
    @Bindable var place: ChallengesPlace
    @Environment(\.pageIsInFront) private var isInFront
    // DEBUG-only: a full-shell review screenshot can push straight to a
    // diary page (and scroll it to a task or reward) with no simulator
    // interaction — `IRONROAD_DIARY_REVIEW_PUSH_ID` names the diary,
    // `IRONROAD_DIARY_REVIEW_SCROLL_ID` optionally a task or reward id on
    // that page.
    private var reviewPushDiaryID: DiaryID? {
        #if DEBUG
        ProcessInfo.processInfo.environment["IRONROAD_DIARY_REVIEW_PUSH_ID"].flatMap(DiaryID.init(rawValue:))
        #else
        nil
        #endif
    }
    private var reviewScrollID: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["IRONROAD_DIARY_REVIEW_SCROLL_ID"]
        #else
        nil
        #endif
    }

    var body: some View {
        NavigationStack(path: place.path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let book = diaries.book {
                        if !book.notices.isEmpty {
                            noticesStrip(book.notices)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(DiaryCopy.screenTitle)
                                .textCase(.uppercase)
                                .lineLimit(2)
                                .foregroundStyle(IronroadStyle.header)
                            Spacer(minLength: 6)
                            Text(DiariesPresentation.total(book))
                                .foregroundStyle(IronroadStyle.figure)
                                .accessibilityIdentifier("notice-board.achievements.total")
                        }
                        .font(IronroadStyle.gameFont(size: 15))
                        .padding(.trailing, 8)
                        if let score = DiariesPresentation.score(book) {
                            AchievementScoreView(row: score, size: 13, small: 13)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(IronroadStyle.phoneTile)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        ForEach(DiariesPresentation.listRows(book)) { row in
                            NavigationLink(value: row.id) {
                                DiaryListRowView(row: row)
                            }
                            .buttonStyle(.plain)
                            .phoneLinkIndicatorHidden()
                        }
                        lastFinished(DiariesPresentation.lastFinished(book))
                    } else if diaries.isLoading {
                        ProgressView().tint(IronroadStyle.cream).padding(.top, 40)
                    } else if diaries.emptyState == .notConnected {
                        PhoneConnectPrompt()
                            .padding(.top, 24)
                    } else {
                        Text(diaries.emptyState == .switchedOff ? DiaryCopy.switchedOff : DiaryCopy.refreshFailed)
                            .font(.subheadline)
                            .foregroundStyle(IronroadStyle.muted)
                            .padding(.top, 40)
                    }
                    if let message = diaries.actionMessage {
                        Text(message).font(.caption).foregroundStyle(IronroadStyle.decayText)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(IronroadStyle.background)
            // No title of its own (review round 3, fix 3a): the drawing has
            // none here and the switch above already reads "Achievements".
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DiaryID.self) { id in
                if let diary = diaries.book?.diaries.first(where: { $0.id == id }) {
                    PhoneDiaryPageScreen(
                        diary: diary, diaries: diaries, openedTask: $place.task.waiting(unless: isInFront), example: $place.example,
                        scrollToTaskID: id == reviewPushDiaryID ? reviewScrollID : nil
                    )
                }
            }
        }
        .accessibilityIdentifier("notice-board.achievements")
        .onAppear {
            guard place.shelf.chosen == nil, let reviewPushDiaryID else { return }
            place.open(reviewPushDiaryID)
        }
    }

    /// What was finished last. Each opens its diary.
    @ViewBuilder private func lastFinished(_ rows: [DiaryFinishedRow]) -> some View {
        if !rows.isEmpty {
            SectionLabel(DiaryCopy.lastFinishedHeading).padding(.top, 8)
            ForEach(rows) { row in
                NavigationLink(value: row.diary) {
                    VStack(alignment: .leading, spacing: 3) {
                        IronroadStyle.numberText(row.text, size: 15)
                            .foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.leading)
                        IronroadStyle.numberText(row.whenText, size: 13)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(IronroadStyle.phoneTile)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityIdentifier("notice-board.last-finished.\(row.id)")
            }
        }
    }

    /// The latest three notices only (fix 3b): enough to greet the player
    /// without pushing the diary list below the fold.
    private func noticesStrip(_ notices: [DiaryNoticePayload]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(DiariesPresentation.latestNotices(notices).enumerated()), id: \.offset) { _, line in
                Text(line.text)
                    .font(IronroadStyle.gameFont(size: 15))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(line.finishesTier ? IronroadStyle.progress : IronroadStyle.cream)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityIdentifier("notice-board.achievements.notices")
    }
}

/// One bordered stone row, OSRS achievement-diary style (Ollie, 28 Sep
/// 2026, from his phone with diaries live, screenshots attached): the diary
/// name on the left and its compact "done/total" count on the right, game
/// font, yellow; underneath one bar split into four equal tier segments
/// with thin dark gaps (`DiaryProgressBarView`). Once every tier is
/// complete the name and count both turn the same green a finished
/// segment uses. Compact height, so more diaries fit on screen than the
/// old "✓ Easy / ◐ Medium 4/5 / ○ Hard" word markers did.
struct DiaryListRowView: View {
    let row: DiaryListRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                // The diary's pixel crest, as the celebration draws it, not
                // an outline system symbol (audit F44). Two thirds of a
                // point per cell keeps the row compact.
                DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: row.icon), gold: row.isComplete,
                               scale: 2.0 / 3.0)
                Text(row.name)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(row.isComplete ? IronroadStyle.progress : IronroadStyle.cream)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if row.rewardWaiting {
                    Text(DiaryCopy.rewardWaitingTag).ironroadText(.label, size: 12)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .foregroundStyle(IronroadStyle.darkLabel)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(IronroadStyle.levelUp, in: Capsule())
                        .accessibilityIdentifier("notice-board.diary-reward-tag.\(row.id.rawValue)")
                }
                Text(row.fractionText)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(row.isComplete ? IronroadStyle.progress : IronroadStyle.figure)
            }
            DiaryProgressBarView(markers: row.markers)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(IronroadStyle.phoneTile)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .containerIdentifier("notice-board.diary-row.\(row.id.rawValue)")
    }
}

/// The player's rank and points, over the same bar the diaries have, with a
/// part for each rank.
struct AchievementScoreView: View {
    let row: AchievementScoreRow
    let size: CGFloat
    let small: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.rankText)
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("notice-board.achievements.rank")
                Spacer(minLength: 6)
                IronroadStyle.numberText(row.pointsText, size: size)
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("notice-board.achievements.points")
            }
            .font(IronroadStyle.gameFont(size: size))
            .lineLimit(1)
            DiaryProgressBarView(fills: row.fills)
            IronroadStyle.numberText(row.nextText, size: small)
                .foregroundStyle(IronroadStyle.muted)
                .accessibilityIdentifier("notice-board.achievements.next-rank")
        }
    }
}

/// The segmented OSRS bar, one segment per `DiaryTier` or rank: a finished one
/// is solid green, a started one is dark with an orange fill in proportion
/// to its own fraction, an untouched one stays dark and empty.
struct DiaryProgressBarView: View {
    let fills: [Double]
    var height: CGFloat = 7

    init(markers: [DiaryTierMarker], height: CGFloat = 7) {
        self.init(fills: markers.map(\.fillFraction), height: height)
    }

    init(fills: [Double], height: CGFloat = 7) {
        self.fills = fills
        self.height = height
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(fills.enumerated()), id: \.offset) { _, fill in
                DiarySegmentView(fill: fill)
            }
        }
        .frame(height: height)
    }
}

private struct DiarySegmentView: View {
    let fill: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(fill >= 1 ? IronroadStyle.progress : IronroadStyle.diaryBarEmpty)
                if fill > 0, fill < 1 {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(IronroadStyle.lagging)
                        .frame(width: max(0, geometry.size.width * CGFloat(fill)))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(IronroadStyle.diaryBarEmptyBorder, lineWidth: 0.75))
        }
    }
}

/// A journal page (`design/…/Barbell.dc.html`, `Calisthenics.dc.html`): one
/// continuous parchment card (cream, bronze border, serif) inside the dark
/// frame — title, motto and overall count, then each tier separated by a
/// thin rule, never a pinned List section header (review round 2: those
/// collided with the translucent nav bar at the top).
struct PhoneDiaryPageScreen: View {
    let diary: DiaryPayload
    @ObservedObject var diaries: PhoneDiaryStore
    @Binding var openedTask: DiaryTaskSheet?
    @Binding var example: DiaryExample?
    /// Scrolls to this task or reward once on appear. Never set in
    /// production; the no-network review harness uses it so one static
    /// screenshot can show a done task, an open one and a reward row
    /// together with no simulator interaction (`xcrun simctl` takes
    /// screenshots, never taps or swipes).
    var scrollToTaskID: String?

    private var page: DiaryPageRow { DiariesPresentation.page(diary) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    parchment
                }
                .padding(16)
            }
            .background(IronroadStyle.background)
            .onAppear {
                guard let scrollToTaskID else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation { proxy.scrollTo(scrollToTaskID, anchor: .center) }
                }
            }
        }
        // No back button: the Achievements tab above is the way back to
        // the list (Ollie, 28 Sep 2026). Hiding the system one also keeps
        // its chevron from floating over the parchment once scrolled.
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("notice-board.diary-page.\(page.id.rawValue)")
        .sheet(item: $openedTask) { task in
            PhoneDiaryTaskSheet(sheet: task, example: $example)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert(diaries.actionMessage ?? "", isPresented: Binding(
            get: { diaries.actionMessage != nil },
            set: { if !$0 { diaries.actionMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private var parchment: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ForEach(Array(page.tiers.enumerated()), id: \.element.id) { index, tier in
                if index > 0 {
                    Rectangle()
                        .fill(IronroadStyle.phoneBronze.opacity(0.5))
                        .frame(height: 1)
                        .padding(.horizontal, 20)
                }
                tierBlock(tier)
            }
        }
        .padding(.vertical, 20)
        .background(IronroadStyle.cream)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 2))
        .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                DiaryCrestView(glyph: PixelSprite.glyph(forDiaryIcon: page.icon),
                               gold: !page.tiers.isEmpty && page.tiers.allSatisfy(\.isComplete),
                               scale: 4.0 / 3.0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.name).font(.system(.title, design: .serif).bold())
                        .foregroundStyle(IronroadStyle.darkLabel)
                    Text(page.motto).font(.subheadline.italic())
                        .foregroundStyle(ParchmentInk.secondaryText)
                }
            }
            Text(page.countText).font(.subheadline).foregroundStyle(ParchmentInk.secondaryText)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    private func tierBlock(_ tier: DiaryTierSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(tier.name).font(.system(.headline, design: .serif))
                if tier.isComplete {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(ParchmentInk.doneGreen)
                }
                Spacer()
                Text(tier.countText).font(.subheadline)
            }
            .foregroundStyle(tier.isComplete ? ParchmentInk.doneGreen : IronroadStyle.darkLabel)
            .padding(.top, 14)

            ForEach(tier.tasks) { task in
                DiaryTaskSwipeRow(
                    task: task, isPending: diaries.pendingTaskIDs.contains(task.id), open: { open(task.id) },
                    untick: { Task { await diaries.untick(task.id) } },
                    restore: { Task { await diaries.restoreTask(task.id) } }
                )
                .id(task.id)
            }
            rewardRow(tier)
                .id("reward-\(tier.id.rawValue)")
        }
        .padding(.horizontal, 20)
    }

    private func open(_ taskID: String) {
        openedTask = DiariesPresentation.taskSheet(for: taskID, in: diary)
    }

    private func rewardRow(_ tier: DiaryTierSection) -> some View {
        let claimKey = "\(page.id.rawValue).\(tier.id.rawValue)"
        return HStack(spacing: 12) {
            if let first = tier.reward.items.first {
                ItemArtwork(itemID: ItemID(rawValue: first.id)).frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(DiaryCopy.rewardLabel).font(.caption).foregroundStyle(ParchmentInk.secondaryText)
                Text(tier.reward.items.map(\.text).joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(IronroadStyle.darkLabel)
            }
            Spacer()
            if let claimedText = tier.reward.claimedText {
                Text(claimedText).font(.caption).foregroundStyle(ParchmentInk.secondaryText)
            } else if tier.reward.claimable {
                DiaryClaimButton(seed: FNV1a64.hash(claimKey.utf8) % 5_000) {
                    Task { await diaries.claim(diary: page.id, tier: tier.id) }
                }
                .disabled(diaries.pendingClaimKeys.contains(claimKey))
            }
        }
        .padding(.vertical, 8)
        .accessibilityIdentifier("notice-board.diary-reward.\(claimKey)")
    }
}

/// The drawing's stone Claim button: game font, bronze-brown tile, bevelled
/// border — not a rounded system pill.
struct DiaryClaimButton: View {
    let seed: UInt64
    /// The iPad's, a full finger high.
    var isLarge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(DiaryCopy.claim)
                .font(IronroadStyle.gameFont(size: isLarge ? 18 : 13))
                .foregroundStyle(IronroadStyle.figure)
                .padding(.horizontal, isLarge ? 22 : 20)
                .padding(.vertical, 8)
                .frame(minHeight: isLarge ? 44 : nil)
                .stoneSurface(
                    IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                    cornerRadius: 3, seed: 4_100 &+ seed
                )
        }
        .buttonStyle(.plain)
    }
}

/// One task row's visual content: a checkbox, its text, and whichever of
/// done / open-with-progress / struck applies. An open task's workings are
/// on the sheet its row opens, not under its title (TestFlight
/// AKSrT0o4n0Z_iKlVtxNlBf0).
private struct DiaryTaskContentView: View {
    let task: DiaryTaskRow
    let isPending: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: task.isDone ? "checkmark.square.fill" : "square")
                .foregroundStyle(task.isDone ? ParchmentInk.doneGreen : IronroadStyle.darkLabel.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.text)
                    .font(.body)
                    .strikethrough(task.isDone, color: ParchmentInk.doneText)
                    .foregroundStyle(task.isDone ? ParchmentInk.doneText : IronroadStyle.darkLabel)
                if let evidenceLine = task.evidenceLine {
                    Text(evidenceLine).font(.caption).foregroundStyle(ParchmentInk.doneGreen)
                } else if let struckNote = task.struckNote {
                    Text(struckNote).font(.caption).foregroundStyle(ParchmentInk.struckRed)
                } else if let progressFraction = task.progressFraction {
                    ProgressView(value: progressFraction).tint(IronroadStyle.phoneBronze)
                }
            }
            Spacer(minLength: 4)
            if isPending {
                ProgressView().scaleEffect(0.6)
            } else if task.opensSheet {
                PhoneLinkChevron().foregroundStyle(ParchmentInk.secondaryText)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .opacity(isPending ? 0.6 : 1)
    }
}

/// A task row with the swipe actions the drawing's spec adds (spec §4):
/// swipe left on a ticked task reveals a red "Untick"; swipe right on a
/// struck task reveals "Restore". Built by hand (a `DragGesture`, not
/// `List.swipeActions`) because the page is a plain parchment `ScrollView`,
/// not a `List` — pinned `List` section headers were exactly what fix 1
/// removed.
struct DiaryTaskSwipeRow: View {
    let task: DiaryTaskRow
    let isPending: Bool
    let open: () -> Void
    let untick: () -> Void
    let restore: () -> Void

    @State private var offset: CGFloat = 0
    private let actionWidth: CGFloat = 96

    var body: some View {
        ZStack(alignment: task.swipeAction == .restore ? .leading : .trailing) {
            if task.swipeAction != .none {
                actionButton.frame(width: actionWidth)
            }
            DiaryTaskContentView(task: task, isPending: isPending)
                .background(IronroadStyle.cream)
                .onTapGesture {
                    if offset != 0 {
                        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
                    } else if task.opensSheet {
                        open()
                    }
                }
                .modifier(DiarySwipeGestureModifier(
                    enabled: task.swipeAction != .none, offset: $offset,
                    actionWidth: actionWidth, clamp: { task.swipeAction.clamp($0, to: actionWidth) }
                ))
        }
        .clipped()
        .containerIdentifier("notice-board.diary-task.\(task.id)")
    }

    private func untickAndClose() {
        untick()
        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
    }

    private func restoreAndClose() {
        restore()
        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
    }

    private var actionButton: some View {
        DiarySwipeActionButton(action: task.swipeAction, untick: untickAndClose, restore: restoreAndClose)
    }
}

extension DiaryTaskSwipeAction {
    /// How far a drag may carry the row: a tick is taken off leftwards, and
    /// put back rightwards.
    func clamp(_ value: CGFloat, to width: CGFloat) -> CGFloat {
        switch self {
        case .untick: min(0, max(-width, value))
        case .restore: max(0, min(width, value))
        case .none: 0
        }
    }
}

/// What a swipe uncovers: a red "Untick" or a green "Restore".
struct DiarySwipeActionButton: View {
    let action: DiaryTaskSwipeAction
    var size: CGFloat = 12
    let untick: () -> Void
    let restore: () -> Void

    var body: some View {
        switch action {
        case .untick:
            Button(action: untick) {
                Text(DiaryCopy.untick)
                    .font(IronroadStyle.gameFont(size: size))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IronroadStyle.decay)
            }
            .buttonStyle(.plain)
        case .restore:
            Button(action: restore) {
                Text(DiaryCopy.restore)
                    .font(IronroadStyle.gameFont(size: size))
                    .foregroundStyle(IronroadStyle.darkLabel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IronroadStyle.progress)
            }
            .buttonStyle(.plain)
        case .none:
            EmptyView()
        }
    }
}

/// The row's drag gesture, engaged only once a clearly horizontal drag is
/// under way (review finding 4): attached with `.simultaneousGesture`
/// rather than `.gesture`, so the enclosing `ScrollView`'s own vertical pan
/// is never blocked — a vertical scroll that merely brushes sideways is
/// never read as a swipe, and never even updates `offset`. `enabled` gates
/// out the whole recognizer for a task with nothing to swipe. Owns its own
/// `@GestureState`, since that must live on whichever view attaches the
/// `.updating` gesture; the committed `offset` is a plain `Binding` so the
/// row's own action buttons can reset it after acting.
struct DiarySwipeGestureModifier: ViewModifier {
    let enabled: Bool
    @Binding var offset: CGFloat
    let actionWidth: CGFloat
    let clamp: (CGFloat) -> CGFloat

    @GestureState private var dragTranslation: CGFloat = 0

    func body(content: Content) -> some View {
        guard enabled else { return AnyView(content.offset(x: offset)) }
        return AnyView(
            content
                .offset(x: offset + dragTranslation)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16)
                        .updating($dragTranslation) { value, state, _ in
                            guard Self.isHorizontal(value.translation) else { state = 0; return }
                            state = clamp(offset + value.translation.width) - offset
                        }
                        .onEnded { value in
                            guard Self.isHorizontal(value.translation) else { return }
                            let proposed = clamp(offset + value.translation.width)
                            withAnimation(.easeOut(duration: 0.2)) {
                                offset = abs(proposed) > actionWidth / 2 ? (proposed > 0 ? actionWidth : -actionWidth) : 0
                            }
                        }
                )
        )
    }

    private static func isHorizontal(_ translation: CGSize) -> Bool {
        abs(translation.width) > abs(translation.height) * 1.5
    }
}
