import IronroadCore

/// The Log's Collections tab: the item collection with the pets below it and,
/// once the world is open, the bestiary below them, on one page. Each part has
/// its own store, so one that is missing, reading or failing says so in its own
/// section and leaves the others alone.
public enum LogCollectionsPresentation {
    public enum Part: Sendable, Equatable, Hashable, CaseIterable {
        case items
        case pets
        case bestiary
    }

    public enum Section: Sendable, Equatable, Hashable {
        case items
        case pets
        case bestiary
        /// The app holds no store for this part.
        case missing(Part)
    }

    /// How a part's store stands. Any words it carries are the store's own.
    public enum Reading: Sendable, Equatable {
        case notConnected
        /// The server is too old to have this list: an answer, not a failure.
        case notServed
        case loading
        case failed(String?)
        /// Something to show, with a line about any read that has failed since.
        case loaded(String?)
    }

    /// What a section says in place of its cards, or under them.
    public struct Note: Sendable, Equatable {
        public let text: String
        public let isLoading: Bool
        public let offersRetry: Bool

        public init(text: String, isLoading: Bool = false, offersRetry: Bool = false) {
            self.text = text
            self.isLoading = isLoading
            self.offersRetry = offersRetry
        }
    }

    public static func showsTab(hasItemLog: Bool, hasPets: Bool) -> Bool { hasItemLog || hasPets }

    /// No bestiary is not one missing: the world is closed, and nothing says
    /// that it will hold creatures.
    public static func sections(hasItemLog: Bool, hasPets: Bool, hasBestiary: Bool) -> [Section] {
        [hasItemLog ? .items : .missing(.items), hasPets ? .pets : .missing(.pets)] + (hasBestiary ? [.bestiary] : [])
    }

    public static func missingNote(for part: Part) -> Note { Note(text: LogCollectionsCopy.missing(part)) }

    /// Trying again is offered only where it can help: after a failed read.
    public static func note(for part: Part, reading: Reading) -> Note? {
        switch reading {
        case .notConnected: Note(text: LogCollectionsCopy.notConnected(part))
        case .notServed: Note(text: LogCollectionsCopy.notServed(part))
        case .loading: Note(text: LogCollectionsCopy.loading(part), isLoading: true)
        case .failed(let words): Note(text: words ?? LogCollectionsCopy.failed(part), offersRetry: true)
        case .loaded(let words): words.map { Note(text: $0, offersRetry: true) }
        }
    }
}

/// Every string the Collections tab shows of its own, in one table so
/// `DisplayCopyRegistry` can judge it.
public enum LogCollectionsCopy {
    public static let tryAgain = "Try again"

    public static func title(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Item collection"
        case .pets: "Pets"
        case .bestiary: BestiaryPresentation.title
        }
    }

    static func missing(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Your item collection can't be shown here yet."
        case .pets: "Your pets can't be shown here yet."
        case .bestiary: "Your bestiary can't be shown here yet."
        }
    }

    static func notConnected(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Connect to your server to see your item log."
        case .pets: "Connect to your server to see your pets."
        case .bestiary: "Connect to your server to see your bestiary."
        }
    }

    static func notServed(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Your item log isn't available yet."
        case .pets, .bestiary: missing(part)
        }
    }

    static func loading(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Reading your item log…"
        case .pets: "Reading your pets…"
        case .bestiary: "Reading your bestiary…"
        }
    }

    static func failed(_ part: LogCollectionsPresentation.Part) -> String {
        switch part {
        case .items: "Your item log couldn't be loaded. Check the connection and try again."
        case .pets: "Your pets couldn't be loaded. Check the connection and try again."
        case .bestiary: "Your bestiary couldn't be loaded. Check the connection and try again."
        }
    }

    static var all: [String] {
        LogCollectionsPresentation.Part.allCases.flatMap {
            [title($0), missing($0), notConnected($0), notServed($0), loading($0), failed($0)]
        } + [tryAgain]
    }

    /// Registers this table under `logCollections`, the same way
    /// `SealedRewardRevealCopy.registerDisplayStrings()` registers the chest's.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "logCollections") { all }
    }
}
