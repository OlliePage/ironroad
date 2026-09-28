import IronroadCore
import SwiftUI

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

    var body: some View {
        VStack(spacing: 0) {
            if diaries.showsAchievementsSwitch {
                StoneTwoWaySwitch(
                    tabs: [Tab.board, Tab.achievements], selection: $tab,
                    font: IronroadStyle.gameFont(size: 11),
                    label: { $0 == .board ? DiaryCopy.boardTab : DiaryCopy.achievementsTab },
                    identifier: { $0 == .board ? "notice-board.tab-switch.board" : "notice-board.tab-switch.achievements" },
                    seedBase: 3_400
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .background(IronroadStyle.background)
                .accessibilityIdentifier("notice-board.tab-switch")
            }
            switch tab {
            case .board:
                board()
            case .achievements:
                PhoneAchievementsScreen(diaries: diaries)
            }
        }
        .background(IronroadStyle.background)
        .task { await diaries.refresh() }
        .onChange(of: tab) { _, newValue in
            guard newValue == .achievements else { return }
            Task { await diaries.markNoticesSeen() }
        }
        .onChange(of: diaries.showsAchievementsSwitch) { _, shows in
            if !shows { tab = .board }
        }
    }
}

/// "ACHIEVEMENT DIARIES": the notices strip, then one stone row per diary
/// (`design/…/Main.dc.html`). Titled "Achievements" so a page pushed from
/// here gets a "‹ Achievements" back button, matching the drawing.
struct PhoneAchievementsScreen: View {
    @ObservedObject var diaries: PhoneDiaryStore
    // DEBUG-only: a full-shell review screenshot can push straight to a
    // diary page (and scroll it to a task or reward) with no simulator
    // interaction — `IRONROAD_DIARY_REVIEW_PUSH_ID` names the diary,
    // `IRONROAD_DIARY_REVIEW_SCROLL_ID` optionally a task or reward id on
    // that page.
    @State private var path: [DiaryID] = []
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
                VStack(alignment: .leading, spacing: 16) {
                    if let book = diaries.book {
                        if !book.notices.isEmpty {
                            noticesStrip(book.notices)
                        }
                        Text(DiaryCopy.screenTitle)
                            .font(IronroadStyle.gameFont(size: 18))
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
                    if let message = diaries.actionMessage {
                        Text(message).font(.caption).foregroundStyle(IronroadStyle.decayText)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(IronroadStyle.background)
            .navigationTitle(DiaryCopy.achievementsTab)
            .navigationBarTitleDisplayMode(.inline)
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

    private func noticesStrip(_ notices: [DiaryNoticePayload]) -> some View {
        let tierLines = Set(notices.compactMap(\.tierMessage))
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(DiaryCopy.noticeLines(notices).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(tierLines.contains(line) ? IronroadStyle.progress : IronroadStyle.cream)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IronroadStyle.well)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityIdentifier("notice-board.achievements.notices")
    }
}

/// One stone row (drawing layout): the icon, name and "N of M tasks" on the
/// first line; all four tier markers, each labelled with its tier word, in
/// a row of four equal columns beneath.
struct DiaryListRowView: View {
    let row: DiaryListRow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: DiarySymbol.name(for: row.icon))
                    .font(.title2)
                    .foregroundStyle(IronroadStyle.phoneBronze)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                    Text(row.countText).font(.caption).foregroundStyle(IronroadStyle.muted)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 4) {
                ForEach(row.markers) { marker in
                    DiaryTierMarkerView(marker: marker)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12)
        .background(IronroadStyle.phoneTile)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notice-board.diary-row.\(row.id.rawValue)")
    }
}

struct DiaryTierMarkerView: View {
    let marker: DiaryTierMarker

    private var color: Color {
        switch marker.kind {
        case .done: IronroadStyle.progress
        case .partial: IronroadStyle.lagging
        case .notStarted: IronroadStyle.subdued
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            switch marker.kind {
            case .done:
                Image(systemName: "checkmark.circle.fill")
            case .partial:
                Image(systemName: "circle.lefthalf.filled")
            case .notStarted:
                Image(systemName: "circle")
            }
            Text(marker.label)
                .font(.system(size: 9))
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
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
        // No title of its own: the drawing's nav chrome here is only the
        // "‹ Achievements" back button, and the diary's own title lives on
        // the parchment below.
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("notice-board.diary-page.\(page.id.rawValue)")
        .alert(diaries.actionMessage ?? "", isPresented: Binding(
            get: { diaries.actionMessage != nil },
            set: { if !$0 { diaries.actionMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: DiarySymbol.name(for: page.icon))
                    .font(.largeTitle)
                    .foregroundStyle(IronroadStyle.phoneBronze)
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.name).font(.system(.title, design: .serif).bold())
                    Text(page.motto).font(.subheadline.italic())
                }
            }
            Text(page.countText).font(.subheadline)
        }
        .foregroundStyle(IronroadStyle.darkLabel)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    private func tierBlock(_ tier: DiaryTierSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(tier.name).font(.system(.headline, design: .serif))
                if tier.isComplete {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(IronroadStyle.progress)
                }
                Spacer()
                Text(tier.countText).font(.subheadline)
            }
            .foregroundStyle(tier.isComplete ? IronroadStyle.progress : IronroadStyle.darkLabel)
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
                Text(DiaryCopy.rewardLabel).font(.caption).foregroundStyle(IronroadStyle.darkLabel.opacity(0.7))
                Text(tier.reward.items.map(\.text).joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(IronroadStyle.darkLabel)
            }
            Spacer()
            if let claimedText = tier.reward.claimedText {
                Text(claimedText).font(.caption).foregroundStyle(IronroadStyle.darkLabel.opacity(0.7))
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
                .foregroundStyle(task.isDone ? IronroadStyle.progress : IronroadStyle.darkLabel.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.text)
                    .font(.body)
                    .strikethrough(task.isDone, color: IronroadStyle.progress)
                    .foregroundStyle(IronroadStyle.darkLabel)
                if !task.isDone, let detail = task.detail {
                    Text(detail).font(.caption).foregroundStyle(IronroadStyle.darkLabel.opacity(0.7))
                }
                if let evidenceLine = task.evidenceLine {
                    Text(evidenceLine).font(.caption).foregroundStyle(IronroadStyle.progress)
                } else if let struckNote = task.struckNote {
                    Text(struckNote).font(.caption).foregroundStyle(IronroadStyle.decayText)
                } else if let progressText = task.progressText {
                    ProgressView(value: task.progressFraction ?? 0).tint(IronroadStyle.phoneBronze)
                    Text(progressText).font(.caption).foregroundStyle(IronroadStyle.darkLabel.opacity(0.7))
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
    @GestureState private var dragTranslation: CGFloat = 0
    private let actionWidth: CGFloat = 96

    private var edge: HorizontalAlignment { task.swipeAction == .restore ? .leading : .trailing }

    var body: some View {
        ZStack(alignment: task.swipeAction == .restore ? .leading : .trailing) {
            actionButton.frame(width: actionWidth)
            DiaryTaskContentView(task: task, isPending: isPending)
                .background(IronroadStyle.cream)
                .offset(x: offset + dragTranslation)
                .gesture(
                    DragGesture(minimumDistance: 12)
                        .updating($dragTranslation) { value, state, _ in
                            state = clamp(offset + value.translation.width) - offset
                        }
                        .onEnded { value in
                            let proposed = clamp(offset + value.translation.width)
                            withAnimation(.easeOut(duration: 0.2)) {
                                offset = abs(proposed) > actionWidth / 2 ? (proposed > 0 ? actionWidth : -actionWidth) : 0
                            }
                        }
                )
        }
        .clipped()
        .accessibilityIdentifier("notice-board.diary-task.\(task.id)")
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
            Button {
                untick()
                withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
            } label: {
                Text(DiaryCopy.untick)
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IronroadStyle.decay)
            }
            .buttonStyle(.plain)
        case .restore:
            Button {
                restore()
                withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
            } label: {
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
