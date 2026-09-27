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
/// this internal switch is new).
struct PhoneNoticeBoardScreen<Board: View>: View {
    @ObservedObject var diaries: PhoneDiaryStore
    @ViewBuilder var board: () -> Board

    private enum Tab: Hashable { case board, achievements }
    @State private var tab: Tab = .board

    var body: some View {
        VStack(spacing: 0) {
            if diaries.showsAchievementsSwitch {
                Picker("", selection: $tab) {
                    Text(DiaryCopy.boardTab).tag(Tab.board)
                    Text(DiaryCopy.achievementsTab).tag(Tab.achievements)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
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
/// (`design/…/Main.dc.html`).
struct PhoneAchievementsScreen: View {
    @ObservedObject var diaries: PhoneDiaryStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let book = diaries.book {
                        if !book.notices.isEmpty {
                            noticesStrip(book.notices)
                        }
                        Text(DiaryCopy.screenTitle)
                            .font(.title2.bold())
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
            .navigationDestination(for: DiaryID.self) { id in
                if let diary = diaries.book?.diaries.first(where: { $0.id == id }) {
                    PhoneDiaryPageScreen(diary: diary, diaries: diaries)
                }
            }
        }
        .accessibilityIdentifier("notice-board.achievements")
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

/// One stone row: name, "N of M tasks", and four tier markers.
struct DiaryListRowView: View {
    let row: DiaryListRow

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: DiarySymbol.name(for: row.icon))
                .font(.title2)
                .foregroundStyle(IronroadStyle.phoneBronze)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.headline).foregroundStyle(IronroadStyle.cream)
                Text(row.countText).font(.caption).foregroundStyle(IronroadStyle.muted)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(row.markers) { marker in
                    DiaryTierMarkerView(marker: marker)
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

    var body: some View {
        VStack(spacing: 1) {
            switch marker.kind {
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(IronroadStyle.progress)
            case .partial:
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(IronroadStyle.lagging)
            case .notStarted:
                Image(systemName: "circle").foregroundStyle(IronroadStyle.subdued)
            }
            if let text = marker.compactText {
                Text(text).font(.system(size: 9)).foregroundStyle(IronroadStyle.lagging)
            }
        }
        .accessibilityLabel(marker.compactText ?? "")
    }
}

/// A journal page: title, motto, overall count, then per tier a heading, its
/// tasks and a reward row (`design/…/Barbell.dc.html`, `Calisthenics.dc.html`).
struct PhoneDiaryPageScreen: View {
    let diary: DiaryPayload
    @ObservedObject var diaries: PhoneDiaryStore
    /// Scrolls to this task once on appear. Never set in production; the
    /// no-network review harness uses it so one static screenshot can show
    /// a done task, an open one and a reward row together with no simulator
    /// interaction (`xcrun simctl` takes screenshots, never taps or swipes).
    var scrollToTaskID: String?

    private var page: DiaryPageRow { DiariesPresentation.page(diary) }

    var body: some View {
        ScrollViewReader { proxy in
            listContent
                .onAppear {
                    guard let scrollToTaskID else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        proxy.scrollTo(scrollToTaskID, anchor: .center)
                    }
                }
        }
    }

    private var listContent: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: DiarySymbol.name(for: page.icon))
                            .font(.largeTitle)
                            .foregroundStyle(IronroadStyle.phoneBronze)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(page.name).font(.system(.title2, design: .serif).bold())
                            Text(page.motto).font(.subheadline.italic())
                        }
                    }
                    Text(page.countText).font(.subheadline)
                }
                .foregroundStyle(IronroadStyle.darkLabel)
                .listRowBackground(IronroadStyle.cream)
            }
            ForEach(page.tiers) { tier in
                Section {
                    ForEach(tier.tasks) { task in
                        DiaryTaskRowView(
                            task: task, isPending: diaries.pendingTaskIDs.contains(task.id),
                            untick: { Task { await diaries.untick(task.id) } },
                            restore: { Task { await diaries.restoreTask(task.id) } }
                        )
                        .listRowBackground(IronroadStyle.cream)
                        .id(task.id)
                    }
                    rewardRow(tier)
                        .listRowBackground(IronroadStyle.cream.opacity(0.85))
                        .id("reward-\(tier.id.rawValue)")
                } header: {
                    HStack(spacing: 6) {
                        Text(tier.name).font(.headline)
                        if tier.isComplete {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(IronroadStyle.progress)
                        }
                        Spacer()
                        Text(tier.countText)
                    }
                    .foregroundStyle(tier.isComplete ? IronroadStyle.progress : IronroadStyle.header)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(IronroadStyle.background)
        .navigationTitle(page.name)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("notice-board.diary-page.\(page.id.rawValue)")
        .alert(diaries.actionMessage ?? "", isPresented: Binding(
            get: { diaries.actionMessage != nil },
            set: { if !$0 { diaries.actionMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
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
                Button(DiaryCopy.claim) { Task { await diaries.claim(diary: page.id, tier: tier.id) } }
                    .buttonStyle(.borderedProminent)
                    .tint(IronroadStyle.phoneBronze)
                    .disabled(diaries.pendingClaimKeys.contains(claimKey))
            }
        }
        .accessibilityIdentifier("notice-board.diary-reward.\(claimKey)")
    }
}

/// One task row: a checkbox, its text and detail, then whichever of done /
/// open-with-progress / struck applies, with the matching swipe action.
struct DiaryTaskRowView: View {
    let task: DiaryTaskRow
    let isPending: Bool
    let untick: () -> Void
    let restore: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: task.isDone ? "checkmark.square.fill" : "square")
                .foregroundStyle(task.isDone ? IronroadStyle.progress : IronroadStyle.darkLabel.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.text)
                    .font(.body)
                    .strikethrough(task.isDone, color: IronroadStyle.progress)
                    .foregroundStyle(IronroadStyle.darkLabel)
                if let detail = task.detail {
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
            if isPending {
                Spacer(minLength: 4)
                ProgressView().scaleEffect(0.6)
            }
        }
        .opacity(isPending ? 0.6 : 1)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if task.swipeAction == .untick {
                Button(role: .destructive, action: untick) { Text(DiaryCopy.untick) }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if task.swipeAction == .restore {
                Button(action: restore) { Text(DiaryCopy.restore) }.tint(IronroadStyle.progress)
            }
        }
        .accessibilityIdentifier("notice-board.diary-task.\(task.id)")
    }
}
