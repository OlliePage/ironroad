import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The Log's Collections tab used to show nothing unless both the item log and
/// the pet store were there, and then only two links (audit F45).
@Suite("Log Collections presentation")
struct LogCollectionsPresentationTests {
    typealias Collections = LogCollectionsPresentation

    @Test("Every combination of stores keeps both sections, the items first",
          arguments: [true, false], [true, false])
    func sectionsForEveryCombination(hasItemLog: Bool, hasPets: Bool) {
        let expected: [Collections.Section] = [
            hasItemLog ? .items : .missing(.items),
            hasPets ? .pets : .missing(.pets)
        ]
        #expect(Collections.sections(hasItemLog: hasItemLog, hasPets: hasPets, hasBestiary: false) == expected,
                "A closed world does not say there is a bestiary to come.")
        #expect(Collections.sections(hasItemLog: hasItemLog, hasPets: hasPets, hasBestiary: true) == expected + [.bestiary])
        #expect(Collections.showsTab(hasItemLog: hasItemLog, hasPets: hasPets) == (hasItemLog || hasPets))
    }

    @Test("A missing store says so in its own section, with nothing to try again")
    func missingStores() {
        let items = Collections.missingNote(for: .items)
        let pets = Collections.missingNote(for: .pets)
        #expect(items == .init(text: "Your item collection can't be shown here yet."))
        #expect(pets == .init(text: "Your pets can't be shown here yet."))
    }

    @Test("Each store's trouble is told in its own section's words")
    func notesForEveryReading() {
        #expect(Collections.note(for: .items, reading: .notConnected)
                == .init(text: "Connect to your server to see your item log."))
        #expect(Collections.note(for: .pets, reading: .notConnected)
                == .init(text: "Connect to your server to see your pets."))
        #expect(Collections.note(for: .items, reading: .loading)
                == .init(text: "Reading your item log…", isLoading: true))
        #expect(Collections.note(for: .pets, reading: .loading)
                == .init(text: "Reading your pets…", isLoading: true))
        #expect(Collections.note(for: .items, reading: .failed(nil))
                == .init(text: "Your item log couldn't be loaded. Check the connection and try again.", offersRetry: true))
        #expect(Collections.note(for: .pets, reading: .failed(nil))
                == .init(text: "Your pets couldn't be loaded. Check the connection and try again.", offersRetry: true))
    }

    @Test("An older server's definite answer offers no pointless second try", arguments: Collections.Part.allCases)
    func notServed(part: Collections.Part) throws {
        let note = try #require(Collections.note(for: part, reading: .notServed), "The section must not be blank.")
        #expect(!note.offersRetry)
        #expect(!note.isLoading)
        let words: [Collections.Part: String] = [
            .items: "Your item log isn't available yet.", .pets: "Your pets can't be shown here yet.",
            .bestiary: "Your bestiary can't be shown here yet."
        ]
        #expect(note.text == words[part])
    }

    @Test("A failed read says what the store said and offers to try again", arguments: Collections.Part.allCases)
    func failuresOfferARetry(part: Collections.Part) {
        let words = "Couldn't refresh. Showing the last one read."
        #expect(Collections.note(for: part, reading: .failed(words)) == .init(text: words, offersRetry: true))
        #expect(Collections.note(for: part, reading: .loaded(words)) == .init(text: words, offersRetry: true),
                "The same line belongs under a collection that is still on screen.")
        #expect(Collections.note(for: part, reading: .loaded(nil)) == nil)
    }

    @Test("The Collections words are registered and pass the speech rule")
    func copyIsRegistered() {
        LogCollectionsCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "logCollections" }.map(\.text)
        let shown = Collections.Part.allCases.flatMap { part -> [String] in
            let readings: [Collections.Reading] = [.notConnected, .notServed, .loading, .failed(nil)]
            return [LogCollectionsCopy.title(part), Collections.missingNote(for: part).text]
                + readings.compactMap { Collections.note(for: part, reading: $0)?.text }
        } + [LogCollectionsCopy.tryAgain]
        #expect(shown.count == 19, "Every section has a line for every state: \(shown)")
        for text in shown {
            #expect(!text.isEmpty)
            #expect(entries.contains(text), "\(text) is not registered")
        }
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
