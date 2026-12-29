import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

@Suite("Watch connection ownership")
@MainActor
struct WatchConnectionOwnershipTests {
    @Test("Latest iPhone configuration automatically replaces a legacy Watch-owned profile")
    func latestPhoneAutomaticallyReplacesLegacyLocalProfile() throws {
        let original = localProfile(generation: 100, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 7, store: "legacy-watch")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let latest = try transfer(host: "latest-phone", generation: 3, revision: 9)

        #expect(model.receive(latest))
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.serverURL == "https://latest-phone.test")
        #expect(model.profile.readKey == "read-latest-phone")
        #expect(model.profile.connectivityGeneration == 101)
        #expect(model.profile.iPhoneConfiguration == latest.configuration)
        #expect(model.configurationRevision == 1)
        #expect(model.snapshot == latest.snapshot)
        #expect(storage.writeCount == 1)
        #expect(try storage.reopen(snapshot: model.snapshot).profile == model.profile)
    }

    @Test("An automatic iPhone clear retires legacy Watch credentials and survives relaunch")
    func automaticClearRetiresLegacyLocalScope() throws {
        let original = localProfile(generation: 40, companion: phoneProfile(generation: 2).activeConfiguration)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        let clear = try transfer(host: "phone", generation: 3, revision: 1, clear: true)

        #expect(model.receive(clear))
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.readKey.isEmpty)
        #expect(model.profile.notificationWriteKey.isEmpty)
        #expect(model.profile.connectivityGeneration == 41)
        #expect(model.configurationRevision == 1)
        let reopened = try storage.reopen(snapshot: model.snapshot)
        #expect(reopened.profile == model.profile)
        #expect(!reopened.receive(try transfer(host: "phone", generation: 2, revision: 20)))
        #expect(!reopened.receive(try transfer(host: "contradiction", generation: 3, revision: 20)))
        #expect(reopened.profile.readKey.isEmpty)
    }

    @Test("A failed automatic adoption publishes nothing and retries without a Watch opt-in")
    func automaticAdoptionRetriesAtomically() throws {
        let original = localProfile(generation: 80, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 7, store: "legacy-watch")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let latest = try transfer(host: "latest-phone", generation: 3, revision: 1)
        let originalBytes = storage.data
        storage.nextFailure = errSecInteractionNotAllowed

        #expect(!model.receive(latest))
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.data == originalBytes)
        #expect(model.receive(latest))
        #expect(model.profile.serverURL == "https://latest-phone.test")
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.configurationRevision == 1)
        #expect(model.snapshot == latest.snapshot)
        #expect(model.persistenceErrorMessage == nil)
    }

    @Test("Same-generation conflicts and old contexts cannot replace followed credentials")
    func followerRejectsReplaysButAcceptsNewerSnapshot() throws {
        let original = phoneProfile(generation: 5)
        let cached = snapshot(revision: 4)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        #expect(!model.receive(try transfer(host: "other", generation: 5, revision: 20)))
        #expect(!model.receive(try transfer(host: "phone", generation: 4, revision: 20)))
        #expect(!model.receive(try transfer(host: "phone", generation: 5, revision: 3)))
        #expect(!model.receive(try transfer(host: "phone", generation: 5, revision: 4)))
        let next = try transfer(host: "phone", generation: 5, revision: 5)
        #expect(model.receive(next))
        #expect(model.profile == original)
        #expect(model.snapshot == next.snapshot)
        #expect(model.configurationRevision == 0)
        #expect(storage.writeCount == 0)
        #expect(!model.receive(next))
        #expect(!model.receive(try transfer(host: "phone", generation: 5, revision: 4)))
    }

    @Test("An unchanged committed snapshot can carry inventory without rewriting energy or credentials")
    func inventoryUsesItsOwnRevisionInsideCommittedScope() throws {
        let profile = phoneProfile(generation: 5)
        let cached = snapshot(revision: 4)
        let storage = try MemoryWatchConnectionStore(profile: profile)
        let model = makeModel(profile, snapshot: cached, storage: storage)
        var current = try transfer(host: "phone", generation: 5, revision: 4)
        current.inventory = .init(revision: 2, arrangement: .init())
        #expect(!model.receive(current))
        #expect(model.canApplyInventory(from: current))
        #expect(storage.writeCount == 0)
        #expect(model.snapshot == cached)

        for (host, generation, revision): (String, Int64, Int64) in [
            ("other", 5, 4), ("phone", 4, 4), ("phone", 5, 3), ("phone", 5, 5)
        ] {
            var uncommitted = try transfer(host: host, generation: generation, revision: revision)
            uncommitted.inventory = current.inventory
            #expect(!model.canApplyInventory(from: uncommitted))
        }
    }

    @Test("Inventory cannot bypass a newer observed connection while its secure write is pending")
    func inventoryCannotBypassFailedAdoption() throws {
        let profile = phoneProfile(generation: 5)
        let storage = try MemoryWatchConnectionStore(profile: profile)
        let model = makeModel(profile, snapshot: snapshot(revision: 4), storage: storage)
        var old = try transfer(host: "phone", generation: 5, revision: 4)
        old.inventory = .init(revision: 90, arrangement: .init())
        var next = try transfer(host: "next", generation: 6, revision: 1)
        next.inventory = .init(revision: 1, arrangement: .init())
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.receive(next))
        #expect(!model.canApplyInventory(from: old))
        #expect(!model.canApplyInventory(from: next))
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.canApplyInventory(from: next))
        #expect(!model.canApplyInventory(from: old))
    }

    @Test("Matching presentation data cannot authorize inventory before profile persistence or recovery")
    func inventoryRequiresTrustedPersistedProfile() throws {
        let profile = phoneProfile(generation: 5)
        let cached = snapshot(revision: 4)
        var current = try transfer(host: "phone", generation: 5, revision: 4)
        current.inventory = .init(revision: 2, arrangement: .init())
        for (persisted, updates) in [(false, true), (true, false)] {
            let model = WatchConnectionOwnershipModel(profile: profile, snapshot: cached,
                hasPersistedProfile: persisted, allowsAutomaticUpdates: updates, persist: { _ in errSecSuccess })
            #expect(!model.canApplyInventory(from: current))
        }
    }

    @Test("A new phone clear applies when following and keeps its replay barrier after relaunch")
    func followerClearSurvivesRelaunch() throws {
        let original = phoneProfile(generation: 5)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        let clear = try transfer(host: "phone", generation: 6, revision: 1, clear: true)
        #expect(model.receive(clear))
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.readKey.isEmpty)
        #expect(model.profile.notificationWriteKey.isEmpty)
        #expect(model.configurationRevision == 1)
        let reopened = try storage.reopen(snapshot: model.snapshot)
        #expect(!reopened.canUsePhoneConnection)
        #expect(!reopened.receive(try transfer(host: "phone", generation: 5, revision: 10)))
        #expect(!reopened.receive(try transfer(host: "phone", generation: 6, revision: 10)))
        #expect(reopened.profile == model.profile)
    }

    @Test("A failed automatic follower write can retry the same generation and snapshot")
    func failedFollowerWriteRetriesWithoutPublication() throws {
        let original = phoneProfile(generation: 5)
        let cached = snapshot(revision: 4)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let latest = try transfer(host: "next", generation: 6, revision: 1)
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.receive(latest))
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(model.receive(latest))
        #expect(model.profile.serverURL == "https://next.test")
        #expect(model.snapshot == latest.snapshot)
        #expect(model.configurationRevision == 1)
        #expect(storage.writeCount == 1)
    }

    @Test("Legacy schema two follows iPhone; incomplete current ownership does not silently migrate")
    func legacyProfileMigrationAndCurrentValidation() throws {
        let legacy: [String: Any] = ["schemaVersion": 2, "serverURL": "https://phone.test", "readKey": "read-phone",
                                   "notificationWriteKey": "notice-phone", "connectivityGeneration": 7]
        let decoded = try JSONDecoder().decode(WatchNotificationConnectionProfile.self,
            from: JSONSerialization.data(withJSONObject: legacy))
        #expect(decoded.schemaVersion == 3)
        #expect(decoded.connectionSource == .iPhone)
        #expect(decoded.iPhoneConfiguration?.connectivityGeneration == 7)
        #expect(decoded.isValid)
        for addition: [String: Any] in [[:], ["connectionSource": "iPhone"], ["connectionSource": "unknown"]] {
            var current = legacy
            current["schemaVersion"] = 3
            current.merge(addition) { _, new in new }
            let data = try JSONSerialization.data(withJSONObject: current)
            #expect(throws: (any Error).self) { try JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: data) }
        }
    }

    @Test("Generation-zero migration accepts one legacy connection and prevents contradictions")
    func generationZeroAndOverflow() throws {
        let empty = WatchNotificationConnectionProfile(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0)
        let storage = MemoryWatchConnectionStore()
        let model = makeModel(empty, storage: storage, hasPersisted: false)
        var context = makeContext(host: "phone", generation: 0, revision: 4)
        context.removeValue(forKey: "connectivityGeneration")
        #expect(model.receive(try #require(WatchConnectionTransfer.parse(context))))
        #expect(model.profile.iPhoneConfiguration?.connectivityGeneration == 0)
        #expect(!model.receive(try transfer(host: "other", generation: 0, revision: 9)))

        let exhausted = localProfile(generation: .max, companion: phoneProfile(generation: 2).activeConfiguration)
        let exhaustedStorage = try MemoryWatchConnectionStore(profile: exhausted)
        let full = makeModel(exhausted, storage: exhaustedStorage)
        #expect(!full.resumeAutomaticPhoneUpdates())
        #expect(full.profile == exhausted)
        #expect(full.configurationRevision == 0)
        #expect(exhaustedStorage.writeCount == 0)
    }

    @Test("Transfer parsing rejects malformed generation and keeps only least-privilege fields")
    func transferParserAndLeastPrivilege() throws {
        var context = makeContext(host: "phone", generation: 7, revision: 4)
        for raw: Any in [true, -1, 1.5, "7"] {
            context["connectivityGeneration"] = raw
            #expect(WatchConnectionTransfer.parse(context) == nil)
        }
        context["connectivityGeneration"] = 7
        context["appWriteKey"] = "forbidden-broad-fixture"
        context["hevyKey"] = "forbidden-provider-fixture"
        context["token"] = "forbidden-token-fixture"
        context["serverURL"] = " https://phone.test \n"
        context["readKey"] = " read-phone "
        context["notificationWriteKey"] = " notice-phone "
        let valid = try #require(WatchConnectionTransfer.parse(context))
        #expect(valid.configuration == phoneProfile(generation: 7).activeConfiguration)
        let profile = localProfile(generation: 20, companion: valid.configuration)
        let encoded = try JSONEncoder().encode(profile)
        let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let alternate = try #require(json["iPhoneConfiguration"] as? [String: Any])
        #expect(Set(alternate.keys) == ["serverURL", "readKey", "notificationWriteKey", "connectivityGeneration"])
        #expect(!String(decoding: encoded, as: UTF8.self).contains("forbidden"))
        #expect(json["recoveryEnergySnapshot"] == nil)
        #expect(json["appWriteKey"] == nil)

        context["serverURL"] = "http://phone.test"
        let clear = try #require(WatchConnectionTransfer.parse(context))
        #expect(clear.configuration.readKey.isEmpty)
        #expect(clear.configuration.notificationWriteKey.isEmpty)
        #expect(!clear.configuration.isUsable)
        context["recoveryEnergySnapshot"] = Data("malformed".utf8)
        #expect(WatchConnectionTransfer.parse(context) == nil)
    }

    @Test("A signed-in player's tag reaches the Watch with their keys and survives a relaunch")
    func accountTagTravelsWithTheKeys() throws {
        let tag = String(repeating: "0f", count: 32)
        func context(_ key: String, generation: Int64, tag: String?) -> [String: Any] {
            ConnectionSettings.watchApplicationContext(serverURL: "https://phone.test", readKey: key,
                notificationWriteKey: "notice", connectivityGeneration: generation,
                recoveryEnergySnapshot: snapshot(revision: generation), accountTag: tag)
        }
        let storage = try MemoryWatchConnectionStore(profile: phoneProfile(generation: 2))
        let model = makeModel(phoneProfile(generation: 2), storage: storage)
        #expect(model.receive(try #require(WatchConnectionTransfer.parse(context("irk1_first", generation: 3, tag: tag)))))
        #expect(model.profile.accountTag == tag)
        #expect(model.profile.iPhoneConfiguration?.accountTag == tag)
        let reopened = try storage.reopen(snapshot: model.snapshot)
        #expect(reopened.profile == model.profile)
        #expect(reopened.profile.isValid)

        // An older iPhone build sends the key alone. The Watch keeps what works.
        #expect(WatchConnectionTransfer.parse(context("irk1_second", generation: 4, tag: nil)) == nil)
        // A shared key never carries a tag, even one sent beside it.
        #expect(WatchConnectionTransfer.parse(context("shared", generation: 4, tag: tag))?.configuration.accountTag == nil)
        #expect(context("shared", generation: 4, tag: nil)["accountTag"] == nil)
    }

    @Test("Launch adopts stored companion metadata from a legacy local profile without opt-in")
    func launchAdoptsPersistedPhoneMetadata() throws {
        let original = localProfile(generation: 40, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 7, store: "legacy-watch")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.profile.serverURL == "https://phone.test")
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.connectivityGeneration == 41)
        #expect(model.profile.iPhoneConfiguration?.connectivityGeneration == 2)
        #expect(model.configurationRevision == 1)
        #expect(model.snapshot == .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(storage.writeCount == 1)
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(try storage.reopen(snapshot: model.snapshot).profile == model.profile)
    }

    @Test("A stored companion clear wins at launch even after many local Watch revisions")
    func launchAdoptsPersistedClear() throws {
        let clear = try transfer(host: "phone", generation: 4, revision: 1, clear: true)
        let original = localProfile(generation: 100, companion: clear.configuration)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.readKey.isEmpty && model.profile.notificationWriteKey.isEmpty)
        #expect(model.profile.connectivityGeneration == 101)
        #expect(model.snapshot == .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(!model.receive(try transfer(host: "phone", generation: 3, revision: 20)))
        #expect(!model.receive(try transfer(host: "phone", generation: 4, revision: 20)))
        #expect(try storage.reopen(snapshot: model.snapshot).profile == model.profile)
    }

    @Test("An offline legacy profile with no phone metadata remains usable until first sync")
    func legacyOfflineConnectionIsRetained() throws {
        let original = localProfile(generation: 70, companion: nil)
        let cached = snapshot(revision: 8, store: "legacy-watch")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.writeCount == 0)
        #expect(model.receive(try transfer(host: "phone", generation: 0, revision: 1)))
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.connectivityGeneration == 71)
    }

    @Test("Failed launch migration retries atomically on the next activation")
    func launchMigrationRetriesAfterLockedKeychain() throws {
        let original = localProfile(generation: 20, companion: phoneProfile(generation: 3).activeConfiguration)
        let cached = snapshot(revision: 8, store: "legacy-watch")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let bytes = storage.data
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(model.profile == original && model.snapshot == cached)
        #expect(model.configurationRevision == 0 && storage.data == bytes)
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.connectivityGeneration == 21)
        #expect(model.snapshot == .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(model.persistenceErrorMessage == nil)
    }

    @Test("An observed clear prevents an older usable phone profile from winning during write retry")
    func failedClearCannotResurrectOlderConnection() throws {
        let original = phoneProfile(generation: 8)
        let cached = snapshot(revision: 5)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let clear = try transfer(host: "phone", generation: 9, revision: 1, clear: true)
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.receive(clear))
        #expect(model.profile == original && model.snapshot == cached)
        #expect(!model.receive(try transfer(host: "phone", generation: 8, revision: 50)))
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.profile.readKey.isEmpty)
        #expect(model.profile.notificationWriteKey.isEmpty)
        #expect(model.snapshot == .initial(now: clear.snapshot.refreshedAt))
        #expect(storage.writeCount == 1)
    }

    @Test("Unlock recovery restores the stored replay barrier before reconsidering queued context")
    func unreadableProfileRereadRejectsOlderQueuedContext() throws {
        let known = phoneProfile(generation: 9)
        let storage = try MemoryWatchConnectionStore(profile: known)
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0)
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: .initial(),
            hasPersistedProfile: false, allowsAutomaticUpdates: false,
            persistenceErrorMessage: "Unlock this device", persist: { storage.store($0) })
        #expect(!model.receive(try transfer(host: "older", generation: 8, revision: 20)))
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(storage.writeCount == 0)
        let cached = snapshot(revision: 7)
        #expect(model.restoreStoredProfile(known, snapshot: cached))
        #expect(model.profile == known && model.snapshot == cached)
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(!model.receive(try transfer(host: "older", generation: 8, revision: 21)))
        #expect(storage.writeCount == 0)
        #expect(model.receive(try transfer(host: "newer", generation: 10, revision: 1)))
        #expect(model.profile.serverURL == "https://newer.test")
    }

    @Test("A confirmed missing profile is repaired only by current companion reply and a successful secure write")
    func freshReplyRepairsUnknownProfileAtomically() throws {
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0)
        let storage = MemoryWatchConnectionStore(data: Data("corrupt-fixture".utf8))
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: .initial(),
            hasPersistedProfile: false, allowsAutomaticUpdates: false,
            persistenceErrorMessage: "Stored profile unavailable", persist: { storage.store($0) })
        let latest = try transfer(host: "phone", generation: 5, revision: 10)
        #expect(!model.receive(latest))
        #expect(!model.resumeAutomaticPhoneUpdates())
        #expect(storage.writeCount == 0)
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.repairFromCurrentPhone(latest))
        #expect(model.profile == placeholder)
        #expect(model.configurationRevision == 0)
        #expect(model.needsStoredProfileRecovery)
        #expect(model.repairFromCurrentPhone(latest))
        #expect(model.profile.serverURL == "https://phone.test")
        #expect(!model.needsStoredProfileRecovery)
        #expect(model.configurationRevision == 1)
        #expect(model.receive(try transfer(host: "newer", generation: 6, revision: 1)))
        #expect(storage.writeCount == 2)
    }

    @Test("Repeated activation does not rewrite an accepted profile or retire its read scope")
    func retryIsIdempotentAfterSuccessfulAdoption() throws {
        let original = phoneProfile(generation: 3)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        let latest = try transfer(host: "newer", generation: 4, revision: 1)
        #expect(model.receive(latest))
        let committed = model.profile
        for _ in 0..<3 { #expect(model.resumeAutomaticPhoneUpdates()) }
        #expect(model.profile == committed)
        #expect(model.configurationRevision == 1)
        #expect(storage.writeCount == 1)
    }

    @Test("An unknown Watch cache counter is never invented as trusted phone freshness")
    func unknownHighLocalCounterAcceptsCurrentPhoneRepair() throws {
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "",
            notificationWriteKey: "", connectivityGeneration: 101)
        let storage = MemoryWatchConnectionStore(data: Data("corrupt-fixture".utf8))
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: .initial(),
            hasPersistedProfile: false, allowsAutomaticUpdates: false,
            persistenceErrorMessage: "Stored profile unavailable", persist: { storage.store($0) })
        let phone = try transfer(host: "current", generation: 3, revision: 1)
        #expect(!model.receive(phone))
        #expect(model.profile == placeholder && model.configurationRevision == 0)
        #expect(storage.writeCount == 0)
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.repairFromCurrentPhone(phone))
        #expect(model.profile == placeholder && model.needsStoredProfileRecovery)
        #expect(model.repairFromCurrentPhone(phone))
        #expect(model.profile.serverURL == "https://current.test")
        #expect(model.profile.connectivityGeneration == 102)
        #expect(model.profile.iPhoneConfiguration?.connectivityGeneration == 3)
        #expect(model.snapshot == phone.snapshot)
        #expect(storage.writeCount == 1)
    }

    @Test("Unlock recovery applies newer observed state before a held older reply can finish")
    func recoveryAppliesPendingNewerTransfer() throws {
        let persisted = phoneProfile(generation: 8)
        let storage = try MemoryWatchConnectionStore(profile: persisted)
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "",
            notificationWriteKey: "", connectivityGeneration: 8)
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: .initial(),
            hasPersistedProfile: false, allowsAutomaticUpdates: false, persist: { storage.store($0) })
        let latest = try transfer(host: "latest", generation: 10, revision: 1)
        #expect(!model.receive(latest))
        #expect(model.restoreStoredProfile(persisted, snapshot: snapshot(revision: 7)))
        #expect(model.profile.serverURL == "https://latest.test")
        #expect(model.profile.iPhoneConfiguration?.connectivityGeneration == 10)
        #expect(model.snapshot == latest.snapshot)
        #expect(!model.receive(try transfer(host: "held-older", generation: 9, revision: 50)))
        #expect(storage.writeCount == 1)
    }

    @Test("A failed latest-state write after unlock leaves the recovered profile usable until retry")
    func recoveryRetainsKnownProfileWhenPendingAdoptionFails() throws {
        let persisted = phoneProfile(generation: 8)
        let storage = try MemoryWatchConnectionStore(profile: persisted)
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "",
            notificationWriteKey: "", connectivityGeneration: 8)
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: .initial(),
            hasPersistedProfile: false, allowsAutomaticUpdates: false, persist: { storage.store($0) })
        let latest = try transfer(host: "latest", generation: 10, revision: 1)
        #expect(!model.receive(latest))
        storage.nextFailure = errSecInteractionNotAllowed
        let cached = snapshot(revision: 7)
        #expect(model.restoreStoredProfile(persisted, snapshot: cached))
        #expect(model.profile == persisted && model.snapshot == cached)
        #expect(model.persistenceErrorMessage != nil)
        #expect(!model.receive(try transfer(host: "older", generation: 9, revision: 50)))
        #expect(model.resumeAutomaticPhoneUpdates())
        #expect(model.profile.serverURL == "https://latest.test")
        #expect(storage.writeCount == 1)
        #expect(model.persistenceErrorMessage == nil)
    }

    @Test("The actual phone transport context excludes unfinished editable settings and broad credentials")
    func phoneTransportUsesCommittedValues() throws {
        let settings = ConnectionSettings.preview()
        let before = try #require(settings.savedWatchApplicationContext)
        settings.serverURLString = "https://unfinished.test"
        settings.readKey = "unfinished-read"
        settings.notificationWriteKey = "unfinished-notice"
        settings.appWriteKey = "forbidden-broad-key"
        let after = try #require(settings.savedWatchApplicationContext)
        #expect(after["serverURL"] as? String == before["serverURL"] as? String)
        #expect(after["readKey"] as? String == before["readKey"] as? String)
        #expect(after["notificationWriteKey"] as? String == before["notificationWriteKey"] as? String)
        #expect(after["appWriteKey"] == nil)
        #expect(after["hevyKey"] == nil)
    }

    private func phoneProfile(generation: Int64) -> WatchNotificationConnectionProfile {
        .init(serverURL: "https://phone.test", readKey: "read-phone", notificationWriteKey: "notice-phone", connectivityGeneration: generation)
    }

    private func localProfile(generation: Int64, companion: WatchCompanionConnectionConfiguration?) -> WatchNotificationConnectionProfile {
        .init(serverURL: "https://local.test", readKey: "read-local", notificationWriteKey: "notice-local",
              connectivityGeneration: generation, connectionSource: .local, iPhoneConfiguration: companion)
    }

    private func snapshot(revision: Int64, store: String = "phone-ledger") -> RecoveryEnergyDeviceSnapshot {
        .init(storeInstanceID: store, revision: revision, balance: 65,
              band: RecoveryEnergyCalculator.band(for: 65), entries: [], sleepState: .notEnabled,
              refreshedAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(revision)))
    }

    private func makeContext(host: String, generation: Int64, revision: Int64, clear: Bool = false) -> [String: Any] {
        ConnectionSettings.watchApplicationContext(serverURL: "https://\(host).test", readKey: clear ? "" : "read-\(host)",
            notificationWriteKey: clear ? "" : "notice-\(host)", connectivityGeneration: generation,
            recoveryEnergySnapshot: snapshot(revision: revision))
    }

    private func transfer(host: String, generation: Int64, revision: Int64, clear: Bool = false) throws -> WatchConnectionTransfer {
        try #require(WatchConnectionTransfer.parse(makeContext(host: host, generation: generation, revision: revision, clear: clear)))
    }

    // MARK: The Watch's own sign-in with Apple

    @MainActor private final class Own {
        var signIn: WatchCompanionConnectionConfiguration?
        static let tag = String(repeating: "a1", count: 32), friend = String(repeating: "b2", count: 32)
        static func keys(_ word: String) -> WatchCompanionConnectionConfiguration {
            .init(serverURL: "https://ironroad.fly.dev", readKey: "irk1_\(word)", notificationWriteKey: "irk1_notice-\(word)",
                  connectivityGeneration: 0, accountTag: tag)
        }
    }

    private func watch(_ own: Own, _ storage: MemoryWatchConnectionStore) -> WatchConnectionOwnershipModel {
        .init(profile: .init(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0), snapshot: .initial(),
              hasPersistedProfile: false, ownSignIn: { own.signIn }, persist: { storage.store($0) })
    }

    /// An iPhone on the same server: of the Watch's own player, unless `tag` is another's.
    private func phone(_ word: String = "phone", tag: String = Own.tag, generation: Int64, revision: Int64 = 0,
                       energy: RecoveryEnergyDeviceSnapshot? = nil) throws -> WatchConnectionTransfer {
        try #require(WatchConnectionTransfer.parse(ConnectionSettings.watchApplicationContext(
            serverURL: "https://ironroad.fly.dev", readKey: "irk1_\(word)", notificationWriteKey: "irk1_notice-\(word)",
            connectivityGeneration: generation, recoveryEnergySnapshot: energy ?? snapshot(revision: revision), accountTag: tag)))
    }

    @Test("A Watch that has never met an iPhone signs in by itself, keeps it over a restart, and signs out")
    func watchSignsInAlone() throws {
        let own = Own(), storage = MemoryWatchConnectionStore()
        let model = watch(own, storage)
        own.signIn = Own.keys("watch")
        #expect(model.ownSignInChanged())
        #expect(model.profile.readKey == "irk1_watch" && model.profile.connectionSource == .local)

        let saved = try JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: #require(storage.data))
        let again = WatchConnectionOwnershipModel(profile: saved, snapshot: .initial(), hasPersistedProfile: true,
                                                  ownSignIn: { own.signIn }, persist: { storage.store($0) })
        _ = again.resumeAutomaticPhoneUpdates()
        #expect(again.profile.readKey == "irk1_watch")
        #expect(again.configurationRevision == 0, "a restart must not look like a new connection")

        own.signIn = nil
        #expect(again.ownSignInChanged())
        #expect(again.profile.activeConfiguration.isEmpty)
        let emptied = try JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: #require(storage.data))
        #expect(emptied.isValid)
    }

    @Test("The same player's iPhone comes first, and when it signs out the Watch goes on by itself")
    func watchOutlivesItsPhone() throws {
        let own = Own(), storage = MemoryWatchConnectionStore()
        let model = watch(own, storage)
        #expect(model.receive(try phone(generation: 5, revision: 1)))
        let phones = model.profile
        own.signIn = Own.keys("watch")
        #expect(model.ownSignInChanged())
        #expect(model.profile == phones, "signing in here must not take the Watch off its iPhone")

        #expect(model.receive(try transfer(host: "phone", generation: 6, revision: 2, clear: true)))
        #expect(model.profile.readKey == "irk1_watch")
        let revision = model.configurationRevision
        _ = model.resumeAutomaticPhoneUpdates()
        #expect(model.configurationRevision == revision)

        #expect(model.receive(try phone(generation: 7, revision: 3)))
        #expect(model.profile.connectionSource == .iPhone && model.profile.readKey == phones.readKey)
    }

    @Test("When the server refuses the iPhone's keys the Watch uses its own, whether it had them already or signs in next",
          arguments: [true, false])
    func watchOutlivesRefusedKeys(hadThem: Bool) throws {
        let own = Own(), storage = MemoryWatchConnectionStore()
        let model = watch(own, storage)
        #expect(model.receive(try phone(generation: 5, revision: 1)))
        if hadThem { own.signIn = Own.keys("watch") }
        #expect(model.keyWasRefused() == hadThem)
        own.signIn = Own.keys("watch")
        #expect(model.ownSignInChanged())
        #expect(model.profile.readKey == "irk1_watch")
        _ = model.receive(try phone(generation: 5, revision: 1))
        #expect(model.profile.readKey == "irk1_watch", "the refused keys came back")
        #expect(model.receive(try phone(generation: 6, revision: 2)))
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.keyWasRefused() && model.profile.readKey == "irk1_watch")
        #expect(model.receive(try phone(generation: 7, revision: 3)))
    }

    @Test("Two players, one pair: a Watch signed in as one takes nothing from the other's iPhone, whoever was here first",
          arguments: [true, false])
    func twoPlayersOnePair(phoneWasFirst: Bool) throws {
        let own = Own(), storage = MemoryWatchConnectionStore()
        let model = watch(own, storage)
        func friends(_ generation: Int64, _ revision: Int64) throws -> WatchConnectionTransfer {
            var transfer = try phone("friend-\(generation)", tag: Own.friend, generation: generation, revision: revision)
            transfer.inventory = .init(revision: 90, arrangement: .init())
            return transfer
        }
        if phoneWasFirst {
            // Nobody has signed in here, so the Watch is the iPhone's, whoever plays on it.
            let first = try friends(5, 1)
            #expect(model.receive(first))
            #expect(model.profile.readKey == "irk1_friend-5" && model.snapshot == first.snapshot && model.canApplyInventory(from: first))
        }
        own.signIn = Own.keys("watch")
        #expect(model.ownSignInChanged())
        let mine = model.profile.activeConfiguration, revision = model.configurationRevision
        #expect(mine.readKey == "irk1_watch" && model.profile.connectionSource == .local && !model.snapshot.isFromAStore)

        // The same keys with new figures, and then new keys.
        for next in [try friends(5, 2), try friends(6, 1)] {
            #expect(model.receive(next))
            #expect(!model.isForThisPlayer(next) && !model.canApplyInventory(from: next))
        }
        _ = model.resumeAutomaticPhoneUpdates()
        #expect(model.profile.activeConfiguration == mine && model.configurationRevision == revision && !model.snapshot.isFromAStore)
        #expect(model.phonePlayer != mine.player)

        // Signed out here, it is the iPhone's again, with what came last.
        own.signIn = nil
        #expect(model.ownSignInChanged())
        #expect(model.profile.connectionSource == .iPhone && model.profile.readKey == "irk1_friend-6")
        #expect(try model.isForThisPlayer(friends(6, 1)))
    }

    @Test("When the server has ended the iPhone's keys, what it says of the same player still counts")
    func samePlayerWithEndedKeys() throws {
        let own = Own(), storage = MemoryWatchConnectionStore()
        let model = watch(own, storage)
        own.signIn = Own.keys("watch")
        #expect(model.receive(try phone(generation: 5, revision: 1)))
        #expect(model.keyWasRefused() && model.profile.readKey == "irk1_watch")

        var next = try phone(generation: 5, revision: 2)
        next.inventory = .init(revision: 2, arrangement: .init())
        #expect(model.receive(next))
        #expect(model.profile.readKey == "irk1_watch" && model.snapshot == next.snapshot && model.canApplyInventory(from: next))
        #expect(try !model.isForThisPlayer(phone(generation: 5, revision: 1)), "one that comes late")

        // One that has no Energy to tell of takes none away, and the rest of it counts.
        let empty = try phone(generation: 5, energy: .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(model.receive(empty))
        #expect(model.snapshot == next.snapshot && model.isForThisPlayer(empty))

        #expect(model.receive(try phone(generation: 6, revision: 3)))
        #expect(model.profile.connectionSource == .iPhone, "new keys are tried")
    }

    @Test("A Watch that goes over to somebody else's iPhone brings no Energy with it")
    func energyStaysWithItsPlayer() throws {
        let friends = try phone("friend", tag: Own.friend, generation: 5, revision: 1).configuration, mine = Own.keys("watch")
        let profile = WatchNotificationConnectionProfile(serverURL: mine.serverURL, readKey: mine.readKey, notificationWriteKey: mine.notificationWriteKey,
                                                         connectivityGeneration: 9, connectionSource: .local, iPhoneConfiguration: friends, accountTag: mine.accountTag)
        // The server has ended the Watch's own sign-in, and the iPhone has said nothing since the app opened.
        let model = makeModel(profile, snapshot: snapshot(revision: 4), storage: try MemoryWatchConnectionStore(profile: profile))
        #expect(model.keyWasRefused())
        #expect(model.profile.readKey == "irk1_friend" && !model.snapshot.isFromAStore)
    }

    private func makeModel(_ profile: WatchNotificationConnectionProfile, snapshot cached: RecoveryEnergyDeviceSnapshot? = nil,
                           storage: MemoryWatchConnectionStore, hasPersisted: Bool = true) -> WatchConnectionOwnershipModel {
        WatchConnectionOwnershipModel(profile: profile, snapshot: cached ?? snapshot(revision: 1),
            hasPersistedProfile: hasPersisted, persist: { storage.store($0) })
    }
}

@MainActor
private final class MemoryWatchConnectionStore {
    private(set) var data: Data?
    private(set) var writeCount = 0
    var nextFailure: OSStatus?

    init(data: Data? = nil) { self.data = data }

    convenience init(profile: WatchNotificationConnectionProfile) throws {
        self.init(data: try JSONEncoder().encode(profile))
    }

    func store(_ data: Data) -> OSStatus {
        if let failure = nextFailure {
            nextFailure = nil
            return failure
        }
        self.data = data
        writeCount += 1
        return errSecSuccess
    }

    func reopen(snapshot: RecoveryEnergyDeviceSnapshot) throws -> WatchConnectionOwnershipModel {
        let profile = try JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: #require(data))
        return WatchConnectionOwnershipModel(profile: profile, snapshot: snapshot, hasPersistedProfile: true,
                                             persist: { self.store($0) })
    }
}
