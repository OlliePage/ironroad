import IronroadCore

/// The open clue scroll as one item in the phone's 28-slot bag (Ollie,
/// 2026-09-14; `docs/product/2026-09-14-clue-scrolls-in-the-bag.md`). The
/// phone folds `GET /quests` into the grid itself; the server has no bag row
/// for a scroll.
///
/// One key, `clue:<scroll id>`, covers the scroll's whole life, so the casket
/// a completed scroll becomes lands in the slot the player gave the scroll.
/// That casket is a second door onto the completing workout's drop bundle
/// (the server credits the scroll's reward into it), so `GET /drops` decides
/// whether it is still there to open.
public struct ClueScrollBag: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Still being worked on: tapped to read, never operated.
        case scroll
        /// Complete, and its workout's drop bundle is not opened yet.
        case casket(workoutID: String)
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        public let id: String
        public let scroll: ClueScrollPayload
        public let kind: Kind
    }

    public struct Progress: Sendable, Equatable {
        public let count: Int
        public let target: Int
        public var fraction: Double { target > 0 ? Double(count) / Double(target) : 0 }
    }

    public struct InvalidPayload: Error, Sendable, Equatable {}

    public static let idPrefix = "clue:"

    /// Nothing read yet: no entries, and no authority to say a placed scroll
    /// has gone.
    public static let unavailable = ClueScrollBag(entries: [], isAuthoritative: false)

    public private(set) var entries: [Entry]
    /// Both reads behind `entries` succeeded, so a scroll or casket missing
    /// from them really has left the bag.
    public private(set) var isAuthoritative: Bool

    private init(entries: [Entry], isAuthoritative: Bool) {
        self.entries = entries
        self.isAuthoritative = isAuthoritative
    }

    /// A read that names one scroll or one bundle twice, or a completed scroll
    /// with no workout to open, cannot be put in the bag without guessing.
    public init(quests: QuestsPayload, drops: SessionDropsPayload) throws {
        let scrolls = quests.active + quests.completed
        guard Set(scrolls.map(\.id)).count == scrolls.count,
              Set(drops.bundles.map(\.workoutID)).count == drops.bundles.count,
              scrolls.allSatisfy({ !$0.id.isEmpty && !$0.conditionText.isEmpty && $0.target > 0 && $0.progress >= 0 }),
              quests.active.allSatisfy({ $0.completedAt == nil }),
              quests.completed.allSatisfy({ $0.completedAt != nil && !($0.completedWorkoutID ?? "").isEmpty })
        else { throw InvalidPayload() }

        let bundleStates = Dictionary(uniqueKeysWithValues: drops.bundles.map { ($0.workoutID, $0.state) })
        var entries = quests.active.map { Entry(id: Self.idPrefix + $0.id, scroll: $0, kind: .scroll) }
        for scroll in quests.completed {
            guard let workoutID = scroll.completedWorkoutID else { continue }
            switch bundleStates[workoutID] {
            // A pending bundle still shows the casket: the scroll is done, and
            // opening it early answers that the workout's result is not final.
            case .unopened?, .pending?:
                entries.append(Entry(id: Self.idPrefix + scroll.id, scroll: scroll, kind: .casket(workoutID: workoutID)))
            // Opened through either door, or older than the drop listing.
            case .opened?, nil:
                continue
            }
        }
        self.entries = entries
        isAuthoritative = true
    }

    public static func isClueID(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// The server's live count can pass the target on the completing session;
    /// the scroll never shows more than it asked for.
    public static func progress(of scroll: ClueScrollPayload) -> Progress {
        Progress(count: min(max(0, scroll.progress), scroll.target), target: scroll.target)
    }

    public func entry(for id: String) -> Entry? {
        entries.first { $0.id == id }
    }

    /// A casket's bundle has been opened, so it leaves the bag. An active
    /// scroll has nothing to open and stays.
    public mutating func markOpened(_ id: String) {
        entries.removeAll { $0.id == id && $0.kind != .scroll }
    }

    /// The same entries after a read that failed: still shown, but no longer
    /// proof that anything else has gone.
    public func losingAuthority() -> ClueScrollBag {
        ClueScrollBag(entries: entries, isAuthoritative: false)
    }

    /// Whether a scroll placed in the bag may still be there although no
    /// reading so far lists it.
    public func mayHold(_ id: String) -> Bool { !isAuthoritative && Self.isClueID(id) }

    /// What the bag may reconcile against: every other item plus these
    /// entries, and, until both reads have succeeded, any scroll already
    /// placed, because a failed read cannot show that it has gone.
    public func reconcilableIDs(_ others: [String], placed: [String?]) -> [String] {
        var ids = others + entries.map(\.id)
        if !isAuthoritative { ids += placed.compactMap { $0 }.filter(Self.isClueID) }
        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }
    }
}
