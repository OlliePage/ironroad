import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let key = "irw1_fixture-watch-key"
private let account = "https://ironroad.test#credential-0"

private func grant(
    scope: String = account, revision: Int64 = 100, key watchKey: String? = key,
    changes: WatchGrant.Changes = .on, readsOutings: Bool? = true
) -> WatchGrant {
    WatchGrant(scope: scope, revision: revision, watchKey: watchKey, changes: changes, readsOutings: readsOutings)
}

/// A message as another build might send it: every field by hand.
private func message(_ fields: [String: Any]) throws -> [String: Any] {
    [WatchGrant.contextKey: try JSONSerialization.data(withJSONObject: fields)]
}

private func fields(_ changed: [String: Any] = [:]) -> [String: Any] {
    ["schemaVersion": 1, "scope": account, "revision": 100, "watchKey": key, "changes": "on", "readsOutings": true]
        .merging(changed) { _, new in new }
}

@Suite("Watch grant")
struct WatchGrantTests {
    // MARK: - Carrying it

    @Test("A grant survives the WatchConnectivity dictionary, under one name of its own")
    func roundTrip() {
        for sent in [grant(), grant(key: nil), grant(key: nil, changes: .off, readsOutings: false),
                     grant(key: nil, changes: .unavailable, readsOutings: nil)] {
            #expect(sent.message.keys.sorted() == ["watchGrant"])
            #expect(WatchGrant.parse(sent.message) == sent)
        }
    }

    @Test("It is read from any message that carries it, whatever else is in there")
    func readFromTheRawMessage() {
        // The connection's own reader gives up on a message with no Energy in
        // it. The grant must not go down with it.
        var message = grant().message
        message["serverURL"] = "https://ironroad.test"
        #expect(WatchGrant.parse(message) == grant())
        message["recoveryEnergySnapshot"] = Data("nonsense".utf8)
        #expect(WatchGrant.parse(message) == grant())
    }

    @Test("A message that says nothing about it is not a grant")
    func nothingSaid() {
        #expect(WatchGrant.parse([:]) == nil)
        #expect(WatchGrant.parse(["readKey": "read", "serverURL": "https://ironroad.test"]) == nil)
        #expect(WatchGrant.parse([WatchGrant.contextKey: "text"]) == nil)
        #expect(WatchGrant.parse([WatchGrant.contextKey: Data("nonsense".utf8)]) == nil)
    }

    @Test("A grant that names no account, no order or another version is not one")
    func malformed() throws {
        for changed: [String: Any] in [
            ["schemaVersion": 2], ["scope": ""], ["scope": RecoveryEnergyScopeIdentity.unconfigured],
            ["revision": 0], ["revision": -1], ["revision": Int64.max], ["revision": "100"], ["revision": 1.5]
        ] {
            #expect(WatchGrant.parse(try message(fields(changed))) == nil, "\(changed)")
        }
        #expect(WatchGrant.parse(try message(fields())) == grant())
    }

    @Test("Anything but on or off reads as unavailable, and then no key counts")
    func unknownChanges() throws {
        for value: Any in ["paused", "ON", 1, true, NSNull()] {
            let read = try #require(WatchGrant.parse(try message(fields(["changes": value]))))
            #expect(read.changes == .unavailable, "\(value)")
            #expect(read.watchKey == nil, "\(value)")
        }
        var missing = fields()
        missing["changes"] = nil
        #expect(try #require(WatchGrant.parse(try message(missing))).changes == .unavailable)
    }

    @Test("Whether outings are read may be left unsaid")
    func readsOutingsMayBeUnknown() throws {
        for value: Any in [NSNull(), "yes"] {
            #expect(try #require(WatchGrant.parse(try message(fields(["readsOutings": value])))).readsOutings == nil)
        }
        var missing = fields()
        missing["readsOutings"] = nil
        let read = try #require(WatchGrant.parse(try message(missing)))
        #expect(read.readsOutings == nil)
        #expect(read.watchKey == key, "Not knowing about outings takes nothing else away.")
    }

    @Test("Only a Watch key can be one: no other key fits, however it got there")
    func onlyAWatchKeyFits() throws {
        let others = ["fixture-full-app-write-key", "irk1_fixture-personal-key", "irw1_", "", " irw1_fixture", "irw1_two words"]
        for (index, other) in others.enumerated() {
            #expect(grant(key: other).watchKey == nil, "other key \(index)")
            #expect(try #require(WatchGrant.parse(try message(fields(["watchKey": other])))).watchKey == nil, "other key \(index)")
            #expect(!WatchGrant.isWatchKey(other), "other key \(index)")
        }
    }

    @Test("A key goes only with changes switched on")
    func keyOnlyWhileOn() {
        #expect(grant(changes: .on).watchKey == key)
        #expect(grant(changes: .off).watchKey == nil)
        #expect(grant(changes: .unavailable).watchKey == nil)
    }

    @Test("A grant never prints its key")
    func redacted() {
        var dumped = ""
        dump(grant(), to: &dumped)
        dump([Optional(grant())], to: &dumped)
        for text in ["\(grant())", String(reflecting: grant()), String(describing: Optional(grant())), dumped] {
            #expect(!text.contains("irw1_"), "\(text)")
            #expect(!text.contains("fixture"), "\(text)")
        }
        #expect(WatchGrant.contextKey != "appWriteKey" && !String(decoding: (grant().message["watchGrant"] as? Data) ?? Data(),
                                                                 as: UTF8.self).contains("appWriteKey"))
    }

    // MARK: - Taking it

    @Test("The Watch takes a first grant and a newer one, never the same or an older one")
    func newerReplaces() {
        #expect(grant(revision: 1).replaces(nil, currentScope: account))
        #expect(grant(revision: 101).replaces(grant(revision: 100), currentScope: account))
        #expect(!grant(revision: 100, key: "irw1_other").replaces(grant(revision: 100), currentScope: account))
        #expect(!grant(revision: 99, key: nil, changes: .off).replaces(grant(revision: 100), currentScope: account))
    }

    @Test("Another account's grant is never taken, and never stands in the way for long")
    func otherAccounts() {
        let other = "https://ironroad.test#credential-1"
        #expect(!grant(scope: other, revision: 500).replaces(nil, currentScope: account))
        #expect(!grant(scope: other, revision: 500).replaces(grant(), currentScope: account))
        // The number is the iPhone's, and rises across accounts, so an old
        // message from this account cannot return after a move away and back.
        #expect(!grant(revision: 100).replaces(grant(scope: other, revision: 200), currentScope: account))
        #expect(grant(revision: 300).replaces(grant(scope: other, revision: 200), currentScope: account))
        #expect(!grant(scope: RecoveryEnergyScopeIdentity.unconfigured)
            .replaces(nil, currentScope: RecoveryEnergyScopeIdentity.unconfigured))
    }

    @Test("Not knowing about outings changes nothing the Watch already knew")
    func unknownKeepsWhatWasKnown() {
        let unsaid = grant(revision: 200, readsOutings: nil)
        #expect(unsaid.filled(from: grant(readsOutings: true)).readsOutings == true)
        #expect(unsaid.filled(from: grant(readsOutings: false)).readsOutings == false)
        #expect(unsaid.filled(from: nil).readsOutings == nil)
        #expect(unsaid.filled(from: grant(scope: "another", readsOutings: true)).readsOutings == nil)
        #expect(grant(revision: 200, readsOutings: false).filled(from: grant(readsOutings: true)).readsOutings == false)
        // And nothing else is filled in: a grant without a key means no key.
        #expect(grant(revision: 200, key: nil, readsOutings: nil).filled(from: grant()).watchKey == nil)
    }

    // MARK: - Numbering it

    @Test("A new number passes the last one, the clock and the Watch's own")
    func revisions() {
        let now = Date(timeIntervalSince1970: 1_800_000_000.25)
        #expect(WatchGrant.nextRevision(after: 0, now: now) == 1_800_000_000_250)
        #expect(WatchGrant.nextRevision(after: 1_800_000_000_250, now: now) == 1_800_000_000_251)
        // A clock put back, on the iPhone or before a new iPhone.
        #expect(WatchGrant.nextRevision(after: 2_000_000_000_000, now: now) == 2_000_000_000_001)
        #expect(WatchGrant.nextRevision(after: 5, now: now, watchHolds: 2_000_000_000_000) == 2_000_000_000_001)
        #expect(WatchGrant.nextRevision(after: 5, now: Date(timeIntervalSince1970: -10)) == 6)
        #expect(WatchGrant.nextRevision(after: .max - 1, now: now, watchHolds: .max - 1) == .max)
    }

    // MARK: - Asking for it

    @Test("The Watch's request is one entry, and nothing else is read as one")
    func request() {
        for sent in [WatchGrantRequest(reason: .none, revision: 0), .init(reason: .refused, revision: 7)] {
            #expect(sent.message.keys.sorted() == ["requestWatchGrant"])
            #expect(WatchGrantRequest.decode(message: sent.message) == sent)
        }
        var extra = WatchGrantRequest(reason: .none, revision: 0).message
        extra["requestConnectionConfiguration"] = UUID().uuidString
        #expect(WatchGrantRequest.decode(message: extra) == nil)
        #expect(WatchGrantRequest.decode(message: [:]) == nil)
        for body in [#"{"reason":"bored","revision":1}"#, #"{"reason":"none","revision":-1}"#,
                     #"{"reason":"none","revision":9223372036854775807}"#, "nonsense"] {
            #expect(WatchGrantRequest.decode(message: [WatchGrantRequest.messageKey: Data(body.utf8)]) == nil, "\(body)")
        }
    }

    @Test("A refused key is only the iPhone's to replace when the Watch holds its latest")
    func refusedKeys() {
        #expect(!WatchGrantRequest(reason: .refused, revision: 99).refusesKey(numbered: 100))
        #expect(WatchGrantRequest(reason: .refused, revision: 100).refusesKey(numbered: 100))
        #expect(WatchGrantRequest(reason: .refused, revision: 101).refusesKey(numbered: 100))
        #expect(!WatchGrantRequest(reason: .none, revision: 101).refusesKey(numbered: 100))
    }

    @Test("Asking again waits a minute, and a clock put back does not make it wait longer")
    func pace() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(WatchGrantRequest.mayAsk(lastAsked: nil, now: now))
        #expect(!WatchGrantRequest.mayAsk(lastAsked: now, now: now))
        #expect(!WatchGrantRequest.mayAsk(lastAsked: now.addingTimeInterval(-59), now: now))
        #expect(WatchGrantRequest.mayAsk(lastAsked: now.addingTimeInterval(-60), now: now))
        #expect(WatchGrantRequest.mayAsk(lastAsked: now.addingTimeInterval(3_600), now: now))
    }

    // MARK: - Words

    @Test("When no key can be had, the switch says why, and what to do where there is something to do")
    func obstacles() {
        #expect(WatchChangesCopy.message(for: .needsFullCode)
            == "To let your Watch make changes, sign in with Apple in Settings → Connectors → Apple account.")
        #expect(WatchChangesCopy.message(for: .signedOut) == "To let your Watch make changes, sign in again.")
        #expect(WatchChangesCopy.message(for: .notOffered)
            == "Ironroad's server doesn't offer this yet. This iPhone will ask again.")
    }

    @Test("The switch's words are registered and pass the speech rule")
    func words() {
        WatchChangesCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "watchChanges" }.map(\.text)
        #expect(entries.contains("Watch can make changes"))
        #expect(entries.contains("This Watch can still show your progress and get notices."))
        #expect(entries.contains("Turning off…"))
        for obstacle in WatchChangesObstacle.allCases { #expect(entries.contains(WatchChangesCopy.message(for: obstacle))) }
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
            #expect(!text.lowercased().contains("key"), "\(text)")
        }
    }
}
