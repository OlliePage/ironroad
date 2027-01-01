import Observation
import SwiftUI

/// The Settings form holds the open article, including one opened by Power or Home.
@MainActor @Observable
final class WikiPlace {
    func clear() {}

    /// Lifting outfits are explained where the server counts them.
    func showsOutfits(_ areCounted: Bool) -> Bool {
        #if DEBUG
        areCounted || showsEverything
        #else
        areCounted
        #endif
    }

    #if DEBUG
    /// The topic named after `wiki/` in `--ironroad-open=`, taken once.
    @ObservationIgnored private(set) var openingTopic: PhoneWikiTopic?
    /// A picture's bag never says that outfits are counted.
    @ObservationIgnored private var showsEverything = false

    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {
        openingTopic = words.first.flatMap(PhoneWikiTopic.init(rawValue:))
        showsEverything = words.contains("sample")
    }

    func takeOpeningTopic() -> PhoneWikiTopic? {
        defer { openingTopic = nil }
        return openingTopic
    }
    #endif
}
