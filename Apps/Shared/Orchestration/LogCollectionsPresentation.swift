import IronroadCore

/// STUB for the failing tests: both collections or an empty tab, as today.
public enum LogCollectionsPresentation {
    public enum Part: Sendable, Equatable, Hashable, CaseIterable {
        case items
        case pets
    }

    public enum Section: Sendable, Equatable, Hashable {
        case items
        case pets
        case missing(Part)
    }

    public enum Reading: Sendable, Equatable {
        case notConnected
        case notServed
        case loading
        case failed(String?)
        case loaded(String?)
    }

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

    public static func showsTab(hasItemLog: Bool, hasPets: Bool) -> Bool { hasItemLog && hasPets }

    public static func sections(hasItemLog: Bool, hasPets: Bool) -> [Section] {
        hasItemLog && hasPets ? [.items, .pets] : []
    }

    public static func missingNote(for part: Part) -> Note { Note(text: "") }

    public static func note(for part: Part, reading: Reading) -> Note? { nil }
}

public enum LogCollectionsCopy {
    public static let tryAgain = "Try again"
    public static func title(_ part: LogCollectionsPresentation.Part) -> String { "" }
    public static func registerDisplayStrings() {}
}
