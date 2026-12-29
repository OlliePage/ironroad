import IronroadCore
import SwiftUI

/// Achievements and Visitors on iPad: beside the title where it fits, else on
/// a line of its own.
struct PadChallengesSwitch: View {
    @Environment(\.shellLayout) private var shell
    @Binding var presentation: ChallengesPresentation

    var body: some View {
        StoneTwoWaySwitch(
            tabs: [ChallengesPresentation.Section.achievements, .visitor],
            selection: Binding(get: { presentation.selectedSection }, set: { presentation.select($0) }),
            font: IronroadStyle.gameFont(size: PadPanes.Size.body),
            label: { $0 == .visitor ? RandomEventPresentationCopy.visitorsTab : DiaryCopy.achievementsTab },
            identifier: { $0 == .visitor ? "notice-board.tab-switch.visitor" : "notice-board.tab-switch.achievements" },
            seedBase: 3_400,
            tileHeight: 44
        )
        .frame(width: shell.titleHoldsSwitch && shell.panel.width < 1_200 ? 312 : 340)
        .containerIdentifier("notice-board.tab-switch")
    }
}

/// Challenges on iPad: the diaries beside the open one, or the visitors' board.
struct PadChallengesPage: View {
    @Environment(\.shellLayout) private var shell
    @ObservedObject var diaries: PhoneDiaryStore
    @Binding var presentation: ChallengesPresentation
    let place: ChallengesPlace
    let isActive: Bool
    @Binding var openDiaryID: DiaryID?
    let notice: RandomEventNotice?
    let stage: RandomEventPresentationStage
    let continueVisit: () -> Void
    var record = RandomEventRecordPage()

    private var rows: [DiaryListRow] { diaries.book.map(DiariesPresentation.listRows) ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !shell.titleHoldsSwitch { PadChallengesSwitch(presentation: $presentation) }
            ZStack {
                // Kept while the visitors' board is up, so the diary is where it was left.
                achievements
                    .opacity(presentation.showsVisitor ? 0 : 1)
                    .allowsHitTesting(!presentation.showsVisitor)
                if presentation.showsVisitor {
                    PadVisitorsBoard(notice: notice, stage: stage, isActive: isActive, continueVisit: continueVisit,
                                     record: record)
                        // The foot of every page fades out; a frame stops above that.
                        .padding(.bottom, ShellChrome.fadeHeight)
                }
            }
        }
        .padPageKeys(isActive) { keys }
        .task { await diaries.refresh() }
        .onAppear { place.land(on: $openDiaryID, in: $presentation) }
        .onChange(of: openDiaryID) { place.land(on: $openDiaryID, in: $presentation) }
        .onChange(of: rows, initial: true) { _, rows in place.settle(in: rows) }
        .alert(diaries.actionMessage ?? "", isPresented: Binding(
            get: { isActive && diaries.actionMessage != nil },
            set: { if !$0 { diaries.actionMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
        #if DEBUG
        .task(id: diaries.book != nil) { await place.start(in: diaries.book, showing: $presentation) }
        #endif
    }

    // MARK: - Achievements

    private enum Phase {
        case book(DiariesPayload), loading, notConnected, message(String)
    }

    private var phase: Phase {
        #if DEBUG
        switch place.startingState {
        case "loading": return .loading
        case "disconnected": return .notConnected
        case "off": return .message(DiaryCopy.switchedOff)
        case "failed": return .message(DiaryCopy.refreshFailed)
        default: break
        }
        #endif
        if let book = diaries.book { return .book(book) }
        if diaries.isLoading { return .loading }
        switch diaries.emptyState {
        case .notConnected: return .notConnected
        case .switchedOff: return .message(DiaryCopy.switchedOff)
        case .unavailable: return .message(DiaryCopy.refreshFailed)
        }
    }

    private var achievements: some View {
        Group {
            switch phase {
            case .book(let book):
                PadDiaryShelfPage(book: book, diaries: diaries, place: place)
            case .loading:
                whole { ProgressView().controlSize(.large).tint(IronroadStyle.cream) }
            case .notConnected:
                whole { PhoneConnectPrompt().frame(maxWidth: 420) }
            case .message(let words):
                whole {
                    Text(words)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(6)
                        .frame(maxWidth: 420)
                }
            }
        }
        .containerIdentifier("notice-board.achievements")
    }

    /// One message in the middle of the page, never an empty list beside an
    /// empty diary. It pulls down like a list, to try again.
    private func whole(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        GeometryReader { page in
            ScrollView {
                content()
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: max(0, page.size.height - shell.pageBottomMargin))
            }
            .refreshable { await diaries.refresh() }
        }
    }

    // MARK: - Keys

    /// The arrows walk down the diaries and across the switch; Escape puts an
    /// open task away. Only while this page is the one in front.
    private var keys: some View {
        Group {
            key(DiaryCopy.achievementsTab, .leftArrow) { presentation.select(.achievements) }
            key(RandomEventPresentationCopy.visitorsTab, .rightArrow) { presentation.select(.visitor) }
            if !presentation.showsVisitor {
                ForEach([-1, 1], id: \.self) { step in
                    if let id = place.shelf.neighbour(step, in: rows), let row = rows.first(where: { $0.id == id }) {
                        key(row.name, step < 0 ? .upArrow : .downArrow) { place.open(id) }
                    }
                }
                if let task = place.task { key(task.text, .escape) { place.task = nil } }
            }
        }
    }

    private func key(_ name: String, _ key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button(name, action: action).keyboardShortcut(key, modifiers: [])
    }
}
