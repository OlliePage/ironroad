import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

@Suite("Watch connection ownership")
@MainActor
struct WatchConnectionOwnershipTests {
    @Test("A native save atomically selects local ownership even for identical credentials")
    func nativeSaveSelectsLocalAndRelaunches() throws {
        let original = phoneProfile(generation: 8)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)

        #expect(model.saveLocal(serverURLString: " https://phone.test \n", readKey: " read-phone ",
                                notificationWriteKey: " notice-phone "))
        #expect(model.profile.connectionSource == .local)
        #expect(model.profile.connectivityGeneration == 9)
        #expect(model.configurationRevision == 1)
        #expect(model.snapshot.storeInstanceID == "uninitialised")
        #expect(model.profile.iPhoneConfiguration == original.activeConfiguration)
        #expect(storage.writeCount == 1)
        let reopened = try storage.reopen(snapshot: model.snapshot)
        #expect(reopened.profile == model.profile)
        #expect(reopened.profile.connectionSource == .local)
        #expect(reopened.canUsePhoneConnection)

        let committedSnapshot = model.snapshot
        #expect(model.saveLocal(serverURLString: "https://phone.test", readKey: "read-phone",
                                notificationWriteKey: "notice-phone"))
        #expect(storage.writeCount == 1)
        #expect(model.configurationRevision == 1)
        #expect(model.snapshot == committedSnapshot)
    }

    @Test("Phone changes and clears while local retain active scope and its cached snapshot")
    func localIgnoresActiveReplacementAndPersistsLatestClear() throws {
        let original = localProfile(generation: 40, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 7, store: "watch-local")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let newer = try transfer(host: "second", generation: 3, revision: 8)
        #expect(model.receive(newer))
        #expect(model.profile.activeConfiguration == original.activeConfiguration)
        #expect(model.profile.connectionSource == .local)
        #expect(model.configurationRevision == 0)
        #expect(model.snapshot == cached)
        #expect(model.canUsePhoneConnection)

        let clear = try transfer(host: "second", generation: 4, revision: 9, clear: true)
        #expect(model.receive(clear))
        #expect(!model.canUsePhoneConnection)
        #expect(!model.usePhoneConnection())
        #expect(model.profile.activeConfiguration == original.activeConfiguration)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        let reopened = try storage.reopen(snapshot: cached)
        #expect(reopened.profile.iPhoneConfiguration == clear.configuration)
        #expect(!reopened.canUsePhoneConnection)
        #expect(!reopened.receive(newer))
        #expect(!reopened.receive(try transfer(host: "contradiction", generation: 4, revision: 10)))
        #expect(!reopened.usePhoneConnection())
        #expect(reopened.profile == model.profile)
        #expect(reopened.snapshot == cached)
        #expect(storage.writeCount == 2)
    }

    @Test("Following a lower companion counter succeeds after many native Watch revisions")
    func explicitFollowUsesIndependentCompanionCounter() throws {
        let original = localProfile(generation: 100, companion: phoneProfile(generation: 2).activeConfiguration)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        let nextPhone = try transfer(host: "second", generation: 3, revision: 8)
        #expect(model.receive(nextPhone))
        #expect(model.profile.connectivityGeneration == 100)
        #expect(model.configurationRevision == 0)
        #expect(model.usePhoneConnection())
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.profile.serverURL == "https://second.test")
        #expect(model.profile.connectivityGeneration == 101)
        #expect(model.profile.iPhoneConfiguration?.connectivityGeneration == 3)
        #expect(model.snapshot == nextPhone.snapshot)
        #expect(model.configurationRevision == 1)

        let latestPhone = try transfer(host: "third", generation: 4, revision: 1)
        #expect(model.receive(latestPhone))
        #expect(model.profile.serverURL == "https://third.test")
        #expect(model.profile.connectivityGeneration == 102)
        #expect(model.configurationRevision == 2)
        #expect(model.snapshot == latestPhone.snapshot)
        #expect(try storage.reopen(snapshot: model.snapshot).profile == model.profile)
    }

    @Test("A local relaunch can follow durable companion credentials without stale Energy")
    func followAfterRelaunchUsesNeutralSnapshot() throws {
        let original = localProfile(generation: 20, companion: phoneProfile(generation: 3).activeConfiguration)
        let cached = snapshot(revision: 11, store: "watch-local")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let reopened = try storage.reopen(snapshot: cached)
        #expect(reopened.usePhoneConnection())
        #expect(reopened.profile.serverURL == "https://phone.test")
        #expect(reopened.profile.connectionSource == .iPhone)
        #expect(reopened.snapshot.storeInstanceID == "uninitialised")
        #expect(reopened.snapshot != cached)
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

    @Test("A failed native profile write leaves all active state untouched until retry")
    func nativeSaveFailureIsAtomic() throws {
        let original = phoneProfile(generation: 2)
        let cached = snapshot(revision: 4)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let bytes = storage.data
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.saveLocal(serverURLString: "https://local.test", readKey: "read-local", notificationWriteKey: ""))
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.data == bytes)
        #expect(model.persistenceErrorMessage != nil)
        #expect(model.saveLocal(serverURLString: "https://local.test", readKey: "read-local", notificationWriteKey: ""))
        #expect(model.profile.connectionSource == .local)
        #expect(model.profile.connectivityGeneration == 3)
        #expect(model.configurationRevision == 1)
        #expect(storage.writeCount == 1)
        #expect(model.persistenceErrorMessage == nil)
    }

    @Test("Failed alternate-clear persistence cannot expose the older usable phone connection")
    func failedClearRetainsActiveAndRetriesExactContext() throws {
        let original = localProfile(generation: 20, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 7, store: "local-cache")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let bytes = storage.data
        let clear = try transfer(host: "phone", generation: 3, revision: 10, clear: true)
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.receive(clear))
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.data == bytes)
        #expect(!model.canUsePhoneConnection)
        #expect(!model.usePhoneConnection())
        #expect(!model.receive(try transfer(host: "phone", generation: 2, revision: 11)))
        #expect(model.receive(clear))
        #expect(model.profile.iPhoneConfiguration == clear.configuration)
        #expect(model.profile.activeConfiguration == original.activeConfiguration)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.writeCount == 1)
    }

    @Test("A failed explicit follow preserves local scope and adopts the latest context on retry")
    func explicitFollowFailureIsAtomic() throws {
        let original = localProfile(generation: 80, companion: phoneProfile(generation: 2).activeConfiguration)
        let cached = snapshot(revision: 9, store: "local-cache")
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, snapshot: cached, storage: storage)
        let latest = try transfer(host: "latest", generation: 3, revision: 10)
        let bytes = storage.data
        storage.nextFailure = errSecInteractionNotAllowed
        #expect(!model.usePhoneConnection(latestContext: latest))
        #expect(model.profile == original)
        #expect(model.snapshot == cached)
        #expect(model.configurationRevision == 0)
        #expect(storage.data == bytes)
        #expect(model.canUsePhoneConnection)
        #expect(model.usePhoneConnection())
        #expect(model.profile.serverURL == "https://latest.test")
        #expect(model.profile.iPhoneConfiguration == latest.configuration)
        #expect(model.profile.connectivityGeneration == 81)
        #expect(model.snapshot == latest.snapshot)
        #expect(model.configurationRevision == 1)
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

    @Test("Unreadable authoritative storage blocks automatic overwrite until explicit repair")
    func unknownStoredOwnershipRequiresExplicitRepair() throws {
        let placeholder = WatchNotificationConnectionProfile(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0)
        let storage = MemoryWatchConnectionStore(data: Data("unreadable-fixture".utf8))
        let model = WatchConnectionOwnershipModel(profile: placeholder, snapshot: snapshot(revision: 1),
            hasPersistedProfile: false, allowsAutomaticUpdates: false, persistenceErrorMessage: "Stored profile unavailable",
            persist: { storage.store($0) })
        let latest = try transfer(host: "phone", generation: 5, revision: 10)
        #expect(!model.receive(latest))
        #expect(model.profile == placeholder)
        #expect(model.configurationRevision == 0)
        #expect(model.canUsePhoneConnection)
        #expect(storage.writeCount == 0)
        #expect(model.persistenceErrorMessage == "Stored profile unavailable")
        #expect(model.usePhoneConnection())
        #expect(model.profile.serverURL == "https://phone.test")
        #expect(model.profile.connectionSource == .iPhone)
        #expect(model.hasPersistedProfile)
        #expect(model.receive(try transfer(host: "next", generation: 6, revision: 1)))
        #expect(model.profile.serverURL == "https://next.test")
        #expect(storage.writeCount == 2)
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
        #expect(!full.usePhoneConnection())
        #expect(!full.saveLocal(serverURLString: "https://new.test", readKey: "read-new", notificationWriteKey: ""))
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

    @Test("Invalid native drafts never write credentials or change ownership")
    func invalidNativeDraftsPreserveState() throws {
        let original = phoneProfile(generation: 3)
        let storage = try MemoryWatchConnectionStore(profile: original)
        let model = makeModel(original, storage: storage)
        for url in ["http://local.test", "https://user:password@local.test", "not a URL"] {
            #expect(!model.saveLocal(serverURLString: url, readKey: "read-local", notificationWriteKey: "notice-local"))
        }
        #expect(!model.saveLocal(serverURLString: "https://local.test", readKey: " \n", notificationWriteKey: "notice-local"))
        #expect(model.profile == original)
        #expect(model.configurationRevision == 0)
        #expect(storage.writeCount == 0)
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
