import IronroadCore
import SwiftUI

/// The diary celebration's presentation coordinator (nt-diary-celebration,
/// DESIGN.md §2), modelled on `PhoneLevelUpSequence`: it turns
/// `PhoneDiaryStore`'s unseen notices into an ordered session with
/// `DiaryCelebrationPlan`, tracks which page is showing, and acknowledges
/// each page's task ids on advance or close — never on appearance, so a
/// session interrupted by backgrounding or a relaunch is offered again
/// unchanged next time (its pages are derived fresh from the store's own
/// unseen notices, never cached across launches).
@MainActor
final class PhoneDiaryCelebrationQueue: ObservableObject {
    enum PushRouteOutcome: Equatable {
        case openedCelebration
        case openDiary(DiaryID)
        /// The push's `diary` string failed `DiaryID`'s shape validation —
        /// malformed wire data. Nothing to open; the caller does nothing.
        case ignored
    }

    @Published private(set) var pages: [DiaryCelebrationPage] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var isPresenting = false

    private let diaries: PhoneDiaryStore
    /// Task ids acknowledged but not yet confirmed by the server, and those
    /// whose acknowledgement failed this foreground session (coordinator
    /// review 28 Sep, should-fix 4: "offline reopen loop"). `close()`/
    /// `closeAll()` fire the acknowledgement without waiting for it, so the
    /// ids are held back from the moment it is sent: otherwise the next safe
    /// moment, arriving before the seen route answers (or after it fails),
    /// rebuilt the same session from the still-unseen notice.
    /// `presentIfNeeded` excludes both sets; each safe moment quietly
    /// retries the failed ones.
    private var inFlightTaskIDs: Set<String> = []
    private var failedTaskIDs: Set<String> = []
    private var suppressedTaskIDs: Set<String> { inFlightTaskIDs.union(failedTaskIDs) }

    init(diaries: PhoneDiaryStore) {
        self.diaries = diaries
    }

    var currentPage: DiaryCelebrationPage? {
        guard isPresenting, pages.indices.contains(index) else { return nil }
        return pages[index]
    }

    var isSession: Bool { pages.count > 1 }
    var pageNumber: Int { index + 1 }
    var pageCount: Int { pages.count }

    /// DESIGN.md §2: "the next safe foreground moment" — the caller (the
    /// root screen) decides when nothing else holds the screen and calls
    /// this; it is a no-op with nothing unseen or something already showing.
    func presentIfNeeded(workoutName: String = "Today") {
        guard !isPresenting else { return }
        retrySuppressedAcknowledgements()
        guard let book = diaries.book, !book.notices.isEmpty else { return }
        let notices = book.notices.filter { !suppressedTaskIDs.contains($0.taskID) }
        guard !notices.isEmpty else { return }
        let built = DiaryCelebrationPlan.pages(notices: notices, book: book, workoutName: workoutName)
        guard !built.isEmpty else { return }
        // Another device may have played these, and opened the chest, since
        // the book was read. The answer brings the root screen back here; if
        // none comes, they wait for the next safe moment.
        guard diaries.bookIsFromMomentsAgo else { diaries.askForNotices(); return }
        pages = built
        index = 0
        isPresenting = true
    }

    /// Rule 3: a notice arriving mid-session joins its end if its page has
    /// not been reached yet; otherwise it waits for the next safe moment
    /// (it simply is not folded in here, and `presentIfNeeded` picks it up
    /// once this session closes).
    func refreshIfPossible(workoutName: String = "Today") {
        guard isPresenting, let book = diaries.book else { return }
        let built = DiaryCelebrationPlan.pages(notices: book.notices, book: book, workoutName: workoutName)
        let shown = Array(pages.prefix(index))
        let shownIDs = Set(shown.map(\.id))
        let remaining = built.filter { !shownIDs.contains($0.id) }
        guard remaining.count + shown.count > pages.count else { return }
        pages = shown + remaining
    }

    /// Advances past the current page, acknowledging its task ids. Closes
    /// the session once the last page is passed.
    func advance() {
        guard let page = currentPage else { return }
        acknowledge(page)
        guard index + 1 < pages.count else {
            close()
            return
        }
        index += 1
    }

    /// The cross, at any instant, or the session's "Skip all": acknowledges
    /// every page not yet passed, then closes (DESIGN.md §2 rule 5, §3:
    /// "the cross closes at any instant from 0 ms, and in a session it
    /// closes every remaining page").
    func closeAll() {
        guard isPresenting else { return }
        for page in pages[index...] { acknowledge(page) }
        close()
    }

    private func acknowledge(_ page: DiaryCelebrationPage) {
        let ids = page.acknowledgedTaskIDs
        guard !ids.isEmpty else { return }
        send(ids)
    }

    /// Holds `ids` back from the moment the acknowledgement is sent; on
    /// success they are released (the notices have left the book), on
    /// failure they wait for the next safe moment's retry.
    private func send(_ ids: [String]) {
        inFlightTaskIDs.formUnion(ids)
        failedTaskIDs.subtract(ids)
        Task { [weak self, diaries] in
            let succeeded = await diaries.markNoticesSeen(taskIDs: ids)
            guard let self else { return }
            self.inFlightTaskIDs.subtract(ids)
            if !succeeded { self.failedTaskIDs.formUnion(ids) }
        }
    }

    /// Quietly retries acknowledgements that failed offline, instead of
    /// looping the same session back open (should-fix 4). Fire-and-forget,
    /// same as `acknowledge` itself — the next safe moment retries again if
    /// this one also fails.
    private func retrySuppressedAcknowledgements() {
        guard !failedTaskIDs.isEmpty else { return }
        send(Array(failedTaskIDs))
    }

    private func close() {
        isPresenting = false
        pages = []
        index = 0
    }

    // MARK: - Notification tap (nt-diary-notices)

    /// Refreshes the book, then opens straight into the tapped push's tier
    /// page if it is still unseen there; otherwise the caller should open
    /// that diary's own page instead (DESIGN.md §6: "tapping it opens that
    /// tier's celebration ... if already acknowledged, open that diary's
    /// page instead").
    func handlePushTap(_ push: DiaryTierPushPayload, workoutName: String = "Today") async -> PushRouteOutcome {
        let previous = diaries.answeredAt
        await diaries.refresh()
        guard let diaryID = DiaryID(rawValue: push.diary) else { return .ignored }
        // Without an answer the tier may have been celebrated on another
        // device, so its diary opens and the celebration waits.
        guard let book = diaries.book, diaries.answeredAt != previous else { return .openDiary(diaryID) }
        let built = DiaryCelebrationPlan.pages(notices: book.notices, book: book, workoutName: workoutName)
        guard let matchIndex = built.firstIndex(where: { page in
            guard case .tier(let tierPage) = page else { return false }
            // `push.diary`/`push.tier` are the wire's raw strings (Core's
            // `DiaryTierPushPayload` post-merge, PR #240); compare raw
            // values rather than the typed `DiaryID`/`DiaryTier` (coordinator
            // review, 28 Sep).
            return tierPage.diaryID.rawValue == push.diary && tierPage.tier.rawValue == push.tier
        }) else {
            return .openDiary(diaryID)
        }
        pages = built
        index = matchIndex
        isPresenting = true
        return .openedCelebration
    }
}
