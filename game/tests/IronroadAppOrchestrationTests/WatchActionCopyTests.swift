import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The table "Honest messages" of
/// `docs/superpowers/specs/2026-12-26-watch-first-release-design.md`.
@Suite("Watch action copy")
struct WatchActionCopyTests {
    @Test("Each reason nothing was sent says what happened and what to do about it")
    func reasons() {
        let words: [WatchNotSent: String] = [
            .noKey: "Open Ironroad on your iPhone once, then try again.",
            // The server ended this Watch's key. The iPhone brings the next one too.
            .keyRefused: "Open Ironroad on your iPhone once, then try again.",
            .changesOff: "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone.",
            .noSignal: "No signal. Try again when this Watch is online.",
            .unreachable: "Can't reach Ironroad. Nothing was sent; try again.",
            .notAllowed: "This Watch can't do that. Use Ironroad on your iPhone.",
            // The iPhone can get no key: nothing the player does there "once" would bring one.
            .notPossible: "This Watch can't do that. Use Ironroad on your iPhone."
        ]
        #expect(Set(words.keys) == Set(WatchNotSent.allCases))
        for (reason, sentence) in words {
            #expect(WatchActionCopy.message(for: reason, isRetry: false) == sentence, "\(reason)")
        }
        #expect(WatchActionCopy.unanswered == "No answer yet. Tap to check.")
    }

    @Test("Trying again after no answer, it never says that nothing was sent: the first may have arrived")
    func retries() {
        for reason in WatchNotSent.allCases {
            let sentence = WatchActionCopy.message(for: reason, isRetry: true)
            #expect(!sentence.contains("Nothing"), "\(sentence)")
            if reason != .unreachable { #expect(sentence == WatchActionCopy.message(for: reason, isRetry: false)) }
        }
        #expect(WatchActionCopy.message(for: .unreachable, isRetry: true) == "Can't reach Ironroad. Try again.")
    }

    @Test("A box and the Barbell have words of their own, because the server sends none a player could use")
    func refusals() {
        #expect(WatchActionCopy.message(for: BoxRefusal.notReady) == "This loot isn't ready yet. Try again in a moment.")
        #expect(WatchActionCopy.message(for: BoxRefusal.gone) == "This loot is no longer on the server, so it can't be opened.")
        #expect(WatchActionCopy.barbellGone == "You no longer have this one.")
        #expect(WatchActionCopy.wrongSlot == "That doesn't go in that slot.")
    }

    @Test("Every sentence is registered, passes the speech rule and never speaks of a key")
    func policy() {
        WatchActionCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "watchActions" }.map(\.text)
        let said = WatchNotSent.allCases.flatMap { reason in
            [false, true].map { WatchActionCopy.message(for: reason, isRetry: $0) }
        } + BoxRefusal.allCases.map(WatchActionCopy.message)
            + [WatchActionCopy.unanswered, WatchActionCopy.barbellGone, WatchActionCopy.wrongSlot]
        #expect(Set(entries) == Set(said))
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text, context: "watchActions").isEmpty, "\(text)")
            #expect(DeveloperWords.found(in: text).isEmpty, "\(text)")
            #expect(!text.lowercased().contains("key"), "\(text)")
        }
    }
}
