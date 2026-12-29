import Foundation

/// One routine's changes on their way to the server. It holds no clock and no
/// network, so that every order of events can be tested, and it is written to
/// disk whole before the page moves on.
public struct RoutineSaves: Codable, Sendable, Equatable {
    /// Seconds after the last change, and after the first unsent one at most.
    static let pause = 1.0
    static let longest = 5.0
    static let retry = 15.0

    public enum Answer: Sendable, Equatable {
        case saved(revision: Int)
        /// Another device changed it since. This is the newest copy.
        case changedElsewhere(RoutineDocument)
        /// Deleted on another device.
        case gone
        case refused
        case noAnswer
    }

    private struct Sent: Codable, Sendable, Equatable {
        let document: RoutineDocument
        let baseRevision: Int
    }

    /// As the server last had it. Nil for one it has never kept.
    private var saved: RoutineDocument?
    /// Sent, and not answered yet.
    private var sent: Sent?
    private var unsent: RoutineDocument?
    /// Refused with nothing saved to go back to. Kept, and not sent as it is.
    private var held: RoutineDocument?
    private var firstChangedAt: Date?
    private var lastChangedAt: Date?
    public private(set) var isGone = false

    // How a request stands is not kept: after a restart none is under way, and
    // the one that was goes again at once.
    private var isWaiting = false
    private var retryAt: Date?

    private enum CodingKeys: String, CodingKey { case saved, sent, unsent, held, firstChangedAt, lastChangedAt, isGone }

    /// `saved` is the copy the server holds, if it holds one.
    public init(saved: RoutineDocument? = nil) { self.saved = saved }

    /// As the player sees it.
    public var document: RoutineDocument? { unsent ?? held ?? sent?.document ?? saved }
    public var hasUnsent: Bool { !isGone && (sent != nil || unsent != nil) }

    public mutating func changed(_ document: RoutineDocument, at date: Date) {
        guard !isGone else { return }
        held = nil
        unsent = document
        firstChangedAt = firstChangedAt ?? date
        lastChangedAt = date
    }

    /// When the next request should go. Nil while there is none to make.
    public func sendAt() -> Date? {
        guard !isGone, !isWaiting else { return nil }
        if sent != nil { return retryAt ?? .distantPast }
        guard unsent != nil, let firstChangedAt, let lastChangedAt else { return nil }
        return min(lastChangedAt.addingTimeInterval(Self.pause), firstChangedAt.addingTimeInterval(Self.longest))
    }

    /// What to send now. One that had no answer goes again just as it was,
    /// before anything newer: the server may have kept it, and would then take
    /// the newer one for another device's.
    public mutating func sending() -> (document: RoutineDocument, baseRevision: Int)? {
        guard !isGone, !isWaiting else { return nil }
        if sent == nil, let unsent {
            sent = Sent(document: unsent, baseRevision: saved?.revision ?? 0)
            self.unsent = nil
            firstChangedAt = nil
            lastChangedAt = nil
        }
        guard let sent else { return nil }
        isWaiting = true
        retryAt = nil
        return (sent.document, sent.baseRevision)
    }

    public mutating func answered(_ answer: Answer, at date: Date) {
        guard let sent else { return }
        isWaiting = false
        switch answer {
        case .noAnswer:
            retryAt = date.addingTimeInterval(Self.retry)
            return
        case .saved(let revision):
            var kept = sent.document
            kept.revision = revision
            saved = kept
        case .changedElsewhere(let newest):
            saved = newest
            unsent = nil
            firstChangedAt = nil
            lastChangedAt = nil
        case .gone:
            isGone = true
            unsent = nil
        case .refused:
            if saved == nil, unsent == nil { held = sent.document }
        }
        self.sent = nil
    }
}
