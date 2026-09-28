import IronroadCore
import SwiftUI

/// The parchment page's own ink colours (review round 3): several of the
/// app-wide dark-background tokens read fine there but are close to
/// unreadable on the cream parchment (`IronroadStyle.cream`, #F2E6C9) — the
/// mint `IronroadStyle.progress` for evidence/strike-through/the completed
/// heading, and the bright `IronroadStyle.decayText` for the struck-out
/// note. Every colour below is checked at ≥4.5:1 against #F2E6C9.
private enum ParchmentInk {
    /// Done evidence text, and the completed tier's heading/count. 5.0:1.
    static let doneGreen = Color(red: 0x3F / 255, green: 0x6B / 255, blue: 0x3A / 255)
    /// A done task's own (struck-through) sentence. 4.9:1.
    static let doneText = Color(red: 0x6E / 255, green: 0x60 / 255, blue: 0x48 / 255)
    /// Secondary text: counts, captions, the reward row, the motto. 6.9:1.
    static let secondaryText = Color(red: 0x5A / 255, green: 0x4A / 255, blue: 0x30 / 255)
    /// A task's italic detail line. Darkened from the drawing's #7A6848
    /// (4.34:1, just under the 4.5:1 bar) to #736244 (4.76:1) so it still
    /// passes the bar the drawing itself asks every parchment colour to meet.
    static let detailText = Color(red: 0x73 / 255, green: 0x62 / 255, blue: 0x44 / 255)
    /// The struck-out note. 7.5:1.
    static let struckRed = Color(red: 0x8B / 255, green: 0x1A / 255, blue: 0x10 / 255)
}

/// The Achievements tab's icon for one of `ContentChecker.diaryIcons`
/// (`DiariesPresentation.icon` has already folded any unknown name to
/// `"book"`, so this always matches).
enum DiarySymbol {
    static func name(for icon: String) -> String {
        switch icon {
        case "barbell": "figure.strengthtraining.traditional"
        case "dumbbell": "dumbbell.fill"
        case "rings": "figure.gymnastics"
        case "road": "road.lanes"
        case "hills": "mountain.2.fill"
        case "water": "figure.pool.swim"
        case "lotus": "figure.mind.and.body"
        case "star": "star.fill"
        case "flame": "flame.fill"
        case "shield": "shield.fill"
        case "compass": "safari.fill"
        default: "book.closed.fill"
        }
    }
}

/// The Notice Board tab (`ShellDestination.quests`): master's existing
/// content stays the default "Board" view, unchanged; when the server has
/// diaries switched on, a Board | Achievements switch sits above it (owner
/// correction, 28 Sep 2026 — the tile keeps its "Notice Board" name; only
/// this internal switch is new). The switch itself is the same stone tile
/// control as the Log tab's "Workouts | Lifts" (`StoneTwoWaySwitch`,
/// factored out of `PhoneAdventureLogScreen` in review round 2), in the
/// game font per the drawing.
struct PhoneNoticeBoardScreen<Board: View>: View {
    @ObservedObject var diaries: PhoneDiaryStore
    @ObservedObject var strengthStandards: PhoneStrengthStandardsStore
    /// nt-diary-notices: set when a tapped tier/diary push is already
    /// acknowledged (`PhoneDiaryCelebrationQueue.handlePushTap`'s
    /// `.openDiary` outcome) — switches to Achievements and pushes this
    /// diary's own page, then clears itself. `.constant(nil)` elsewhere.
    var openDiaryID: Binding<DiaryID?> = .constant(nil)
    @ViewBuilder var board: () -> Board

    enum Tab: Hashable { case board, achievements }
    // DEBUG-only: a full-shell review screenshot can start on Achievements
    // with no simulator interaction (`--ironroad-diaries-review-achievements`).
    @State private var tab: Tab = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ironroad-diaries-review-achievements") ? .achievements : .board
        #else
        .board
        #endif
    }()

    /// The diary page open on top of the Achievements list, if any. Held
    /// here so tapping the Achievements tab (even when it is already
    /// selected) returns to the list: the diary page has no back button of
    /// its own (Ollie, 28 Sep 2026: the tab is the way home).
    @State private var achievementsPath: [DiaryID] = []
    private var showsAchievementsSwitch: Bool {
        diaries.showsAchievementsSwitch || strengthStandards.isConfigured
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsAchievementsSwitch {
                StoneTwoWaySwitch(
                    tabs: [Tab.board, Tab.achievements], selection: $tab,
                    font: IronroadStyle.gameFont(size: 11),
                    label: { $0 == .board ? DiaryCopy.boardTab : DiaryCopy.achievementsTab },
                    identifier: { $0 == .board ? "notice-board.tab-switch.board" : "notice-board.tab-switch.achievements" },
                    seedBase: 3_400,
                    onTap: { if $0 == .achievements { achievementsPath = [] } }
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .background(IronroadStyle.background)
                // `.contain` keeps each tab's own identifier and label
                // reachable (tests, VoiceOver); an identifier on the bare
                // container overrode both buttons'.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("notice-board.tab-switch")
            }
            switch tab {
            case .board:
                board()
            case .achievements:
                PhoneAchievementsScreen(diaries: diaries, strengthStandards: strengthStandards, path: $achievementsPath)
            }
        }
        .background(IronroadStyle.background)
        .task { await diaries.refresh() }
        // The 4-second mark-all-seen on opening Achievements used to live
        // here (review finding 3, superseded). Now that the diary
        // celebration (nt-diary-celebration) is the primary moment for a
        // notice, its own per-task acknowledgement on advance/close is the
        // only one — a second, timer-based acknowledgement racing it could
        // mark a notice seen before the celebration ever got to show it
        // (coordinator review 28 Sep, should-fix 6).
        .onChange(of: showsAchievementsSwitch) { _, shows in
            if !shows {
                tab = .board
                achievementsPath = []
            }
        }
        .onChange(of: openDiaryID.wrappedValue) { _, id in openDiaryPage(id) }
        // `.onChange` never fires for a value a view already carries on its
        // first appearance (review finding: this screen is only ever built
        // once `.quests` is first opened — `shell.retainedDestinations` — so
        // a push tap that opens it for the first time in the same update as
        // setting `openDiaryID` would otherwise never navigate).
        .onAppear { openDiaryPage(openDiaryID.wrappedValue) }
    }

    private func openDiaryPage(_ id: DiaryID?) {
        guard let id else { return }
        tab = .achievements
        achievementsPath = [id]
        openDiaryID.wrappedValue = nil
    }
}

/// "ACHIEVEMENT DIARIES": the notices strip, then one stone row per diary
/// (`design/…/Main.dc.html`). A diary page pushed from here is left by
/// tapping the Achievements tab above, which clears `path`.
struct PhoneAchievementsScreen: View {
    @ObservedObject var diaries: PhoneDiaryStore
    @ObservedObject var strengthStandards: PhoneStrengthStandardsStore
    @Binding var path: [DiaryID]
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
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let book = diaries.book {
                        if !book.notices.isEmpty {
                            noticesStrip(book.notices)
                        }
                        Text(DiaryCopy.screenTitle)
                            .font(IronroadStyle.gameFont(size: 15))
                            .textCase(.uppercase)
                            .foregroundStyle(IronroadStyle.header)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(DiariesPresentation.listRows(book)) { row in
                            NavigationLink(value: row.id) {
                                DiaryListRowView(row: row)
                            }
                            .buttonStyle(.plain)
                        }
                    } else if diaries.isLoading {
                        ProgressView().tint(IronroadStyle.cream).padding(.top, 40)
                    } else {
                        Text(diaries.showsAchievementsSwitch ? DiaryCopy.notConnected : DiaryCopy.switchedOff)
                            .font(.subheadline)
                            .foregroundStyle(IronroadStyle.muted)
                            .padding(.top, 40)
                    }
                    PhoneStrengthStandardsView(store: strengthStandards)
                        .padding(.top, 16)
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
                        diary: diary, diaries: diaries,
                        scrollToTaskID: id == reviewPushDiaryID ? reviewScrollID : nil
                    )
                }
            }
        }
        .accessibilityIdentifier("notice-board.achievements")
        .onAppear {
            guard path.isEmpty, let reviewPushDiaryID else { return }
            path = [reviewPushDiaryID]
        }
    }

    /// The latest three notices only (fix 3b): enough to greet the player
    /// without pushing the diary list below the fold.
    private func noticesStrip(_ notices: [DiaryNoticePayload]) -> some View {
        // Capped at the latest three *lines* (fix 3b), not merely the
        // latest three notice objects: a notice that finishes a tier
        // contributes both its own line and a tier line, so capping the
        // input objects alone could still show more than three lines.
        let tierLines = Set(notices.compactMap(\.tierMessage))
        let lines = Array(DiaryCopy.noticeLines(notices).suffix(3))
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 13))
                    .foregroundStyle(tierLines.contains(line) ? IronroadStyle.progress : IronroadStyle.cream)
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
/// old "✓ Easy / ◐ Medium 4/5 / ○ Hard" word markers did. The whole row is
/// one VoiceOver element reading `row.accessibilityLabel`
/// ("Barbell, 12 of 21 tasks; Easy complete, Medium 3 of 5, …").
struct DiaryListRowView: View {
    let row: DiaryListRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: DiarySymbol.name(for: row.icon))
                    .font(.system(size: 13))
                    .foregroundStyle(IronroadStyle.phoneBronze)
                    .frame(width: 16)
                Text(row.name)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(row.isComplete ? IronroadStyle.progress : IronroadStyle.cream)
                    .lineLimit(1)
                Spacer(minLength: 6)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityIdentifier("notice-board.diary-row.\(row.id.rawValue)")
    }
}

/// The four-segment OSRS bar, one segment per `DiaryTier`: a finished tier
/// is solid green, a started one is dark with an orange fill in proportion
/// to its own fraction, an untouched one stays dark and empty. Hidden from
/// VoiceOver — the row above already speaks every tier's standing in its
/// own accessibility label, so the bar would only repeat it silently (it
/// carries no text of its own to read).
struct DiaryProgressBarView: View {
    let markers: [DiaryTierMarker]
    var height: CGFloat = 7

    var body: some View {
        HStack(spacing: 2) {
            ForEach(markers) { marker in
                DiarySegmentView(marker: marker)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct DiarySegmentView: View {
    let marker: DiaryTierMarker

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(marker.kind == .done ? IronroadStyle.progress : IronroadStyle.diaryBarEmpty)
                if marker.kind == .partial {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(IronroadStyle.lagging)
                        .frame(width: max(0, geometry.size.width * CGFloat(marker.fillFraction)))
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
                Image(systemName: DiarySymbol.name(for: page.icon))
                    .font(.largeTitle)
                    .foregroundStyle(IronroadStyle.phoneBronze)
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
                    task: task, isPending: diaries.pendingTaskIDs.contains(task.id),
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
                DiaryClaimButton(seed: UInt64(abs(claimKey.hashValue)) % 5_000) {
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
private struct DiaryClaimButton: View {
    let seed: UInt64
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(DiaryCopy.claim)
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.figure)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .stoneSurface(
                    IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                    cornerRadius: 3, seed: 4_100 &+ seed
                )
        }
        .buttonStyle(.plain)
    }
}

/// One task row's visual content: a checkbox, its text, and whichever of
/// done / open-with-progress / struck applies. The italic detail line is an
/// instruction for what to still do, so it only shows on a task that is not
/// yet ticked done (review round 2, fix 6) — an open task keeps it, a
/// struck one keeps it too (it reads as not done), a done one does not.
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
                if !task.isDone, let detail = task.detail {
                    Text(detail).font(.caption).foregroundStyle(ParchmentInk.detailText)
                }
                if let evidenceLine = task.evidenceLine {
                    Text(evidenceLine).font(.caption).foregroundStyle(ParchmentInk.doneGreen)
                } else if let struckNote = task.struckNote {
                    Text(struckNote).font(.caption).foregroundStyle(ParchmentInk.struckRed)
                } else if let progressText = task.progressText {
                    ProgressView(value: task.progressFraction ?? 0).tint(IronroadStyle.phoneBronze)
                    Text(progressText).font(.caption).foregroundStyle(ParchmentInk.secondaryText)
                    if let countedLine = task.countedLine {
                        Text(countedLine).font(.caption2).foregroundStyle(ParchmentInk.detailText)
                    }
                }
            }
            Spacer(minLength: 4)
            if isPending {
                ProgressView().scaleEffect(0.6)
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
    let untick: () -> Void
    let restore: () -> Void

    @State private var offset: CGFloat = 0
    private let actionWidth: CGFloat = 96

    var body: some View {
        ZStack(alignment: task.swipeAction == .restore ? .leading : .trailing) {
            if task.swipeAction != .none {
                // Hidden from accessibility (review finding 5): VoiceOver
                // cannot drag to reveal it, so it would otherwise read as a
                // stray, unlabelled "Untick"/"Restore" button after every
                // row. The equivalent action is the named
                // `.accessibilityAction` below, on the row as a whole.
                actionButton.frame(width: actionWidth).accessibilityHidden(true)
            }
            DiaryTaskContentView(task: task, isPending: isPending)
                .background(IronroadStyle.cream)
                .modifier(DiarySwipeGestureModifier(
                    enabled: task.swipeAction != .none, offset: $offset,
                    actionWidth: actionWidth, clamp: clamp
                ))
        }
        .clipped()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notice-board.diary-task.\(task.id)")
        .modifier(DiaryTaskAccessibilityActions(swipeAction: task.swipeAction, taskText: task.text,
                                                untick: untickAndClose, restore: restoreAndClose))
    }

    private func untickAndClose() {
        untick()
        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
    }

    private func restoreAndClose() {
        restore()
        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        switch task.swipeAction {
        case .untick: min(0, max(-actionWidth, value))
        case .restore: max(0, min(actionWidth, value))
        case .none: 0
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch task.swipeAction {
        case .untick:
            Button(action: untickAndClose) {
                Text(DiaryCopy.untick)
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IronroadStyle.decay)
            }
            .buttonStyle(.plain)
        case .restore:
            Button(action: restoreAndClose) {
                Text(DiaryCopy.restore)
                    .font(IronroadStyle.gameFont(size: 12))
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

/// Named accessibility actions naming the task itself (review finding 5),
/// so VoiceOver reads "Untick: Log a working set…" rather than a bare
/// "Untick" with no idea which row it belongs to.
private struct DiaryTaskAccessibilityActions: ViewModifier {
    let swipeAction: DiaryTaskSwipeAction
    let taskText: String
    let untick: () -> Void
    let restore: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        switch swipeAction {
        case .untick:
            content.accessibilityAction(named: Text("\(DiaryCopy.untick): \(taskText)"), untick)
        case .restore:
            content.accessibilityAction(named: Text("\(DiaryCopy.restore): \(taskText)"), restore)
        case .none:
            content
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
private struct DiarySwipeGestureModifier: ViewModifier {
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
