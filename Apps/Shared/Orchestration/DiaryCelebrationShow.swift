import Foundation

/// How far the page on show has got, and since when. It is kept by the queue
/// and not by the view that draws it, so a celebration drawn afresh, because an
/// iPad was turned or its window resized, carries on from where it had got to:
/// no opening, sound or claim can happen twice.
public struct DiaryCelebrationShow: Sendable, Equatable {
    public enum Chest: Sendable, Equatable { case closed, claiming, opened(Date), failed(Date) }
    public enum ClaimAll: Sendable, Equatable { case idle, claiming, claimed, failed }

    public private(set) var start: DiaryCelebrationStart?
    /// A tap jumped the page to its end: the fireworks are gone.
    public private(set) var skipped = false
    /// Nil until Continue moves a finished tier on to its reward chest.
    public private(set) var chest: Chest?
    /// The several-diaries page's one claim for them all.
    public private(set) var claimAll = ClaimAll.idle

    public init() {}

    /// Starts a page from its first moment. False, and nothing changes, when
    /// that page is already on show.
    public mutating func begin(_ pageID: String, at now: Date, chest: Chest? = nil) -> Bool {
        guard start?.pageID != pageID else { return false }
        self = Self()
        start = .init(pageID: pageID, date: now)
        self.chest = chest
        return true
    }

    public func elapsedMS(on pageID: String, at now: Date) -> Double {
        DiaryCelebrationStart.elapsedMS(start, on: pageID, at: now)
    }

    /// Jumps to the moment the page has finished arriving. False when it
    /// already has.
    public mutating func skip(_ pageID: String, toMS settled: Double, at now: Date) -> Bool {
        guard elapsedMS(on: pageID, at: now) < settled else { return false }
        start = .init(pageID: pageID, date: now.addingTimeInterval(-settled / 1_000))
        skipped = true
        return true
    }

    /// The player left the app: the page is long over when they are back.
    public mutating func leave(_ pageID: String) {
        start = .init(pageID: pageID, date: .distantPast)
    }

    public mutating func showChest() {
        if chest == nil { chest = .closed }
    }

    /// True for the one caller who may claim. An answer still on its way, or a
    /// chest already open, sends every later one away.
    public mutating func beginChestClaim() -> Bool {
        guard chest == .closed else { return false }
        chest = .claiming
        return true
    }

    /// An answer that comes after the player has moved on changes nothing.
    public mutating func endChestClaim(on pageID: String, succeeded: Bool, at now: Date) {
        guard start?.pageID == pageID, chest == .claiming else { return }
        chest = succeeded ? .opened(now) : .failed(now)
    }

    public mutating func beginClaimAll() -> Bool {
        guard claimAll == .idle || claimAll == .failed else { return false }
        claimAll = .claiming
        return true
    }

    public mutating func endClaimAll(on pageID: String, succeeded: Bool) {
        guard start?.pageID == pageID, claimAll == .claiming else { return }
        claimAll = succeeded ? .claimed : .failed
    }
}
