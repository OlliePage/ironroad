import Foundation
import IronroadCore
import Observation

/// One sealed drop, opened on one screen. The workout result, the bag's clue
/// casket and the Adventure Log all open through this, so the same rules hold
/// on each: one request at a time, nothing shown or celebrated once the
/// connection has changed, and a celebration only for an opening the server
/// has just made while the player is still looking at it.
@MainActor
@Observable
public final class SealedRewardOpening {
    public private(set) var reveal: SealedRewardReveal
    /// First finds among the opened items, as the server's answer named them.
    public private(set) var newItemIDs: Set<String> = []
    /// The drop's id while this screen may play the opening it has just made.
    /// Nil for a drop opened before, unseen, or left since.
    public private(set) var freshOpenID: String?
    /// Opened with nobody looking, and not looked into since.
    public private(set) var isUnseen = false
    /// The opening itself, as far as it has got. It lives here, with the once
    /// that it may be played, and not in whichever view is drawing the chest.
    public private(set) var show = ChestOpeningShow()
    /// The brief notice an everyday drop has in place of a chest.
    public private(set) var notice: SmallCelebrationNotice?
    @ObservationIgnored public private(set) var noticeEndsAt: Date?
    @ObservationIgnored private let now: @MainActor () -> Date
    /// How often the player has left. An answer that arrives on a later visit
    /// than its tap cannot celebrate.
    @ObservationIgnored private var visit = 0
    /// The panel that has the chest on show.
    @ObservationIgnored private var panel: UUID?

    public static let noticeSeconds = 2.0

    public init(_ reveal: SealedRewardReveal, now: @escaping @MainActor () -> Date = { Date() }) {
        self.reveal = reveal
        self.now = now
    }

    /// The player left the screen, or the app. An opening still on its way
    /// keeps its receipt but has lost its celebration for good.
    public func leave() {
        visit &+= 1
        freshOpenID = nil
    }

    public var isOnShow: Bool { panel != nil }

    /// `panel` has the chest now. A window that changes its layout has another
    /// panel take the chest over from the first.
    public func shown(in panel: UUID) { self.panel = panel }

    /// `panel` is gone, and the player with it, unless another has the chest by
    /// the time the window is drawn.
    @discardableResult
    public func hidden(in panel: UUID) -> Task<Void, Never> {
        Task { @MainActor in
            guard self.panel == panel else { return }
            self.panel = nil
            leave()
        }
    }

    /// The player is looking at the chest as it now is.
    public func seen() { if isUnseen { isUnseen = false } }

    /// The chest is on the screen: for the first time, back after the player
    /// left, or drawn afresh because the window changed. Only the last still has
    /// an opening to carry on with.
    public func appeared() {
        if freshOpenID == nil { finishShow() }
    }

    /// The items have landed, or there is nobody to see them land. A lid lifted
    /// while the answer is still on its way stays up.
    public func finishShow() {
        if case .opened = reveal.state { show.finish() }
        dismissNotice()
    }

    /// Lets the notice go once its time is up. A chest drawn afresh waits only
    /// for what is left of it.
    public func dismissNoticeInTime() async {
        guard let noticeEndsAt else { return }
        let left = noticeEndsAt.timeIntervalSince(now())
        if left > 0 { do { try await Task.sleep(for: .seconds(left)) } catch { return } }
        if noticeEndsAt == self.noticeEndsAt { dismissNotice() }
    }

    private func dismissNotice() {
        notice = nil
        noticeEndsAt = nil
    }

    /// Runs once for each opening the player saw happen.
    private func play(configurationVersion: Int) {
        guard let notice = SmallCelebrationNotice.commonDrop(reveal: reveal, configurationVersion: configurationVersion)
        else { return show.answered(reveal.casket, at: now()) }
        self.notice = notice
        noticeEndsAt = now().addingTimeInterval(Self.noticeSeconds)
        show.finish()
    }

    /// Answers a tap on the chest. Returns nil and asks for nothing while the
    /// chest is already opening or open.
    ///
    /// - Parameters:
    ///   - connection: Who is being asked. An answer or an error that arrives
    ///     for anyone else is dropped whole.
    ///   - isOnScreen: Read when the answer arrives, never at the tap, and
    ///     before `answered`.
    ///   - answered: Runs once the answer, or the refusal, can be shown. A screen
    ///     the player has left may come back for it, without a celebration.
    ///   - opened: Runs for every opened drop, new or not, so whatever offered
    ///     it can let go of it.
    ///   - refreshItemLog: Runs last, after a failure too.
    ///   - configurationVersion: The connection the notice belongs to.
    @discardableResult
    public func open<Connection: Equatable & Sendable>(
        connection: @escaping @MainActor () -> Connection,
        request: @escaping @MainActor (String) async throws -> OpenDropsResponse,
        failureMessage: @escaping @MainActor (any Error) -> String,
        newItems: @escaping @MainActor (OpenDropsResponse, Connection) -> Set<String>,
        isOnScreen: @escaping @MainActor () -> Bool,
        celebrate: @escaping @MainActor (CelebrationSize) -> Void,
        answered: @escaping @MainActor () -> Void = {},
        opened: @escaping @MainActor () async -> Void,
        refreshItemLog: @escaping @MainActor () async -> Void,
        configurationVersion: @escaping @MainActor () -> Int = { 0 }
    ) -> Task<Void, Never>? {
        guard reveal.beginOpening() else { return nil }
        newItemIDs = []
        freshOpenID = nil
        show.began(reveal.casket, at: now())
        dismissNotice()
        let owner = connection()
        let visit = visit
        let dropID = reveal.dropID
        return Task { @MainActor in
            guard !Task.isCancelled, connection() == owner else { return }
            do {
                let response = try await request(dropID)
                guard !Task.isCancelled, connection() == owner else { return }
                reveal.finish(response)
                newItemIDs = newItems(response, owner)
            } catch {
                guard !Task.isCancelled, connection() == owner else { return }
                reveal.fail(message: failureMessage(error))
            }
            if case .failed = reveal.state { show.failed(at: now()) }
            let watching = visit == self.visit && isOnScreen()
            if case .opened = reveal.state { isUnseen = !watching }
            answered()
            // Only an open the server just performed; an already-opened or
            // empty answer is not a new reward.
            if watching, let event = OpenedDropCelebration.event(for: reveal) {
                freshOpenID = dropID
                play(configurationVersion: configurationVersion())
                celebrate(event.size)
            } else if case .opened = reveal.state {
                show.finish()
            }
            if case .opened = reveal.state { await opened() }
            await refreshItemLog()
        }
    }
}
