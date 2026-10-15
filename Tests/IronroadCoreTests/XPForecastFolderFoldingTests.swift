import Foundation
import Testing
@testable import IronroadCore

@Suite("Planner routine folder folding")
struct XPForecastFolderFoldingTests {
    private func suite() -> UserDefaults {
        let name = "folding-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("A new player sees every folder folded")
    func startsFolded() {
        let folding = XPForecastFolderFolding(defaults: suite(), storageKey: "k")
        #expect(!folding.isExpanded("f1"))
        #expect(!folding.isExpanded(XPForecastFolderFolding.noFolderKey))
    }

    @Test("Toggling opens a folder, and a second toggle folds it again")
    func toggles() {
        var folding = XPForecastFolderFolding(defaults: suite(), storageKey: "k")
        folding.toggle("f1")
        #expect(folding.isExpanded("f1"))
        folding.toggle("f1")
        #expect(!folding.isExpanded("f1"))
    }

    @Test("An opened folder is remembered by a later store on the same defaults")
    func remembered() {
        let defaults = suite()
        var first = XPForecastFolderFolding(defaults: defaults, storageKey: "k")
        first.toggle("f42")
        let second = XPForecastFolderFolding(defaults: defaults, storageKey: "k")
        #expect(second.isExpanded("f42"))
        #expect(!second.isExpanded("f43"))
        let otherPlayer = XPForecastFolderFolding(defaults: defaults, storageKey: "other")
        #expect(!otherPlayer.isExpanded("f42"))
    }

    @Test("The no-folder group has its own key, distinct from any folder id")
    func noFolderKey() {
        #expect(XPForecastFolderFolding.key(forFolderID: nil) == "none")
        #expect(XPForecastFolderFolding.key(forFolderID: 7) == "f7")
        var folding = XPForecastFolderFolding(defaults: suite(), storageKey: "k")
        folding.toggle(XPForecastFolderFolding.key(forFolderID: nil))
        #expect(folding.isExpanded("none"))
        #expect(!folding.isExpanded("f7"))
    }

    @Test("A folder missing from a reloaded library is pruned, in memory and on disk")
    func prunes() {
        let defaults = suite()
        var folding = XPForecastFolderFolding(defaults: defaults, storageKey: "k")
        folding.toggle("f1")
        folding.toggle("f2")
        folding.prune(keeping: ["f2", "none"])
        #expect(!folding.isExpanded("f1"))
        #expect(folding.isExpanded("f2"))
        #expect(XPForecastFolderFolding(defaults: defaults, storageKey: "k").expandedKeys == ["f2"])
    }

    @Test("A search shows matches in folded folders; clearing it restores the remembered state")
    func searchOverridesFold() {
        var folding = XPForecastFolderFolding(defaults: suite(), storageKey: "k")
        folding.toggle("f2")
        #expect(folding.showsRoutines(forKey: "f1", searching: true))
        #expect(!folding.showsRoutines(forKey: "f1", searching: false))
        #expect(folding.showsRoutines(forKey: "f2", searching: false))
    }

    @Test("Without a player nothing is stored")
    func noPlayer() {
        let defaults = suite()
        var folding = XPForecastFolderFolding(defaults: defaults, storageKey: nil)
        folding.toggle("f1")
        #expect(folding.isExpanded("f1"))
        #expect(defaults.dictionaryRepresentation().keys.filter { $0.contains("xpForecast") }.isEmpty)
    }

    @Test("The folded heading counts routines and ticked ones")
    func summaries() {
        #expect(XPForecastFolderFolding.summary(routineCount: 7, tickedCount: 0) == "7 routines")
        #expect(XPForecastFolderFolding.summary(routineCount: 1, tickedCount: 0) == "1 routine")
        #expect(XPForecastFolderFolding.summary(routineCount: 7, tickedCount: 2) == "7 routines · 2 ticked")
    }
}
