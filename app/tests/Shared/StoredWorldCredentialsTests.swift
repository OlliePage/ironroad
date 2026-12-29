import Combine
import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// Picking a server is meant to be the whole of setup. These pin the order
/// the fields are filled from, and the two cases where the stored keys must
/// stay out of the way.
@Suite("Stored world credentials")
@MainActor
struct StoredWorldCredentialsTests {

    private let stored = ServerWorldCredentials(
        urlString: "https://ironroad.fly.dev",
        readKey: "3b81d6f04e29a7c5b0e83f16d47a9c2e",
        appWriteKey: "c40a91e7b28d5f36049ac1e8b7d23306",
        notificationWriteKey: "7e153c9a4d80b62f1a7c38e05d94b2f6"
    )

    private func settings(
        loadsStoredValues: Bool = false,
        bundled: @escaping @Sendable (ServerWorld) -> ServerWorldCredentials?
    ) -> ConnectionSettings {
        ConnectionSettings(
            defaults: UserDefaults(suiteName: "ironroad.tests.\(UUID().uuidString)")!,
            activatesConnectivity: false,
            loadsStoredValues: loadsStoredValues,
            bundledCredentials: bundled
        )
    }

    @Test("Choosing a world fills in its address and all three keys")
    func pickingAWorldIsTheWholeSetup() {
        // The request behind all of this: no pasting, just a choice.
        let settings = settings(bundled: { $0 == .production ? self.stored : nil })
        let fields = settings.fields(for: .production)
        #expect(fields.urlString == stored.urlString)
        #expect(fields.readKey == stored.readKey)
        #expect(fields.appWriteKey == stored.appWriteKey)
        #expect(fields.notificationWriteKey == stored.notificationWriteKey)
    }

    @Test("A world with no stored keys still offers its address")
    func aWorldWithoutStoredKeys() {
        let settings = settings(bundled: { $0 == .production ? self.stored : nil })
        let fields = settings.fields(for: .dev)
        #expect(fields.urlString == ServerWorld.dev.defaultURLString)
        #expect(fields.readKey.isEmpty)
    }

    @Test("What was saved last time beats what shipped in the build")
    func rememberedWins() {
        // A key rotated on the phone must not be quietly replaced by the
        // older one that came with the app.
        let settings = settings(bundled: { _ in self.stored })
        let rotated = ServerWorldCredentials(
            urlString: "https://ironroad.fly.dev",
            readKey: "63be08d5147faa19f47c2b6d0b5e91c3",
            appWriteKey: "",
            notificationWriteKey: ""
        )
        settings.remember(rotated, for: .production)
        #expect(settings.fields(for: .production) == rotated)
    }

    @Test("A first launch with nothing configured connects itself")
    func firstLaunchConnects() {
        // Not loadsStoredValues: this simulator's Keychain may already hold
        // a profile from another test, and an already-configured phone is
        // exactly what this method refuses.
        let settings = settings(bundled: { _ in self.stored })
        #expect(settings.connectToDefaultWorldIfUnconfigured())
        #expect(settings.configuration != nil)
        #expect(settings.serverURLString == stored.urlString)
    }

    @Test("It never replaces a configuration someone already chose")
    func refusesToOverwrite() {
        // The narrow guarantee that makes auto-connecting safe.
        let settings = settings(bundled: { _ in self.stored })
        let chosen = "9f2c7a41e0b6d385c14a7e92f60b8d37"
        #expect(
            settings.save(
                serverURLString: "https://ironroad-dev.fly.dev",
                readKey: chosen,
                appWriteKey: "",
                notificationWriteKey: "",
                accountTag: nil, appleUserID: nil
            )
        )

        #expect(!settings.connectToDefaultWorldIfUnconfigured())
        #expect(settings.serverURLString == "https://ironroad-dev.fly.dev")
        #expect(settings.readKey == chosen)
    }

    @Test("A build with no stored keys connects nothing and fills nothing")
    func withoutStoredKeys() {
        // Every machine that is not the owner's. The app must behave exactly
        // as it did before any of this existed.
        let settings = settings(bundled: { _ in nil })
        #expect(!settings.connectToDefaultWorldIfUnconfigured())
        #expect(settings.configuration == nil)
        #expect(settings.fields(for: .production).readKey.isEmpty)
    }

    @Test("The preview profile is handed no keys, whatever the machine holds")
    func previewProfileIsUnconfigured() {
        // A UI test must meet a phone that has never been configured, even
        // when it is built on the machine that holds the real keys.
        let preview = ConnectionSettings.preview()
        #expect(preview.configuration == nil)
        #expect(preview.fields(for: .production).readKey.isEmpty)
        #expect(!preview.connectToDefaultWorldIfUnconfigured())
    }
}

/// Signing in replaces every key a phone holds. Its files, unsent uploads and
/// Energy are kept under the player's name, so that name must not move.
@Suite("A signed-in player keeps their files")
@MainActor
struct SignedInPlayerFilesTests {
    private static let production = "https://ironroad.fly.dev"
    /// The server gives the owner the hash of the shared key as their tag.
    private static let ownerTag = "89c23917b952649d1bb8297f0dc0abe2aebdaa13d4726ab3b9cc0f8547cf43c0"
    private static let ownerScope = production + "#credential-" + ownerTag

    private let shared = ServerWorldCredentials(urlString: production, readKey: "stable-key",
        appWriteKey: "shared-write", notificationWriteKey: "shared-notice")
    private let signedIn = ServerWorldCredentials(urlString: production, readKey: "irk1_first",
        appWriteKey: "irk1_first-write", notificationWriteKey: "irk1_first-notice",
        accountTag: ownerTag, appleUserID: "apple-user-fixture")
    private let dev = ServerWorldCredentials(urlString: "https://ironroad-dev.fly.dev", readKey: "dev-key",
        appWriteKey: "", notificationWriteKey: "")

    /// Stands in for the one Keychain item, so a test can relaunch the app.
    private final class Keychain: @unchecked Sendable {
        var profile: Data?
    }

    private func phone(_ keychain: Keychain, defaults: UserDefaults, relaunched: Bool = false) -> ConnectionSettings {
        ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: relaunched,
            bundledCredentials: { _ in nil },
            phoneProfileLoader: { keychain.profile.map { .found($0) } ?? .missing },
            phoneProfileWriter: { keychain.profile = $0; return 0 })
    }

    private func save(_ credentials: ServerWorldCredentials, in settings: ConnectionSettings) -> Bool {
        settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
            appWriteKey: credentials.appWriteKey, notificationWriteKey: credentials.notificationWriteKey,
            accountTag: credentials.accountTag, appleUserID: credentials.appleUserID)
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "SignedInPlayerFilesTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test("Signing in, a relaunch and going back to the shared keys keep one name")
    func nameSurvivesSigningInAndRelaunch() throws {
        try withDefaults { defaults in
            let keychain = Keychain()
            let settings = phone(keychain, defaults: defaults)
            #expect(save(shared, in: settings))
            #expect(settings.accountScope == Self.ownerScope)
            var bag = InventoryArrangement()
            bag.reconcile(availableIDs: ["kinetics"])
            settings.saveInventoryArrangement(bag)

            #expect(save(signedIn, in: settings))
            #expect(settings.accountScope == Self.ownerScope)
            #expect(settings.inventoryArrangement == bag)

            let reopened = phone(keychain, defaults: defaults, relaunched: true)
            #expect(reopened.readKey == signedIn.readKey)
            #expect(reopened.accountTag == Self.ownerTag)
            #expect(reopened.appleUserID == signedIn.appleUserID)
            #expect(reopened.accountScope == Self.ownerScope)
            #expect(reopened.inventoryArrangement == bag)

            #expect(save(shared, in: reopened))
            #expect(reopened.accountTag == nil)
            #expect(reopened.appleUserID == nil)
            #expect(reopened.accountScope == Self.ownerScope)
        }
    }

    @Test("Prod to Dev and back, by the picker or by a setup code, brings the tag back with the keys")
    func worldsRememberTheTag() throws {
        try withDefaults { defaults in
            let settings = phone(Keychain(), defaults: defaults)
            #expect(save(signedIn, in: settings))
            settings.remember(signedIn, for: .production)
            #expect(save(dev, in: settings))
            #expect(settings.accountTag == nil)
            #expect(settings.accountScope != Self.ownerScope)

            #expect(settings.fields(for: .production) == signedIn)
            // The world picker connects through a setup code, which carries no
            // Apple identifier.
            let code = try SetupCode.encode(settings.fields(for: .production))
            let outcome = SetupCodeConnector.connect(code, settings: settings,
                replacingConfigurationVersion: settings.configurationVersion)
            #expect(outcome == .connected(summary: ConnectionCopy.connectedProduction, canWrite: true))
            #expect(settings.accountScope == Self.ownerScope)
            #expect(settings.appleUserID == signedIn.appleUserID)
            #expect(settings.fields(for: .production) == signedIn)
        }
    }

    @Test("What is remembered for a world comes back from storage with its tag, and an old entry still reads")
    func rememberedWorldStorage() throws {
        let stored = try JSONEncoder().encode(["prod": signedIn])
        #expect(try JSONDecoder().decode([String: ServerWorldCredentials].self, from: stored) == ["prod": signedIn])
        let old = Data(#"{"urlString":"u","readKey":"r","appWriteKey":"a","notificationWriteKey":"n"}"#.utf8)
        #expect(try JSONDecoder().decode(ServerWorldCredentials.self, from: old).accountTag == nil)
    }

    @Test("New keys for the same player keep their Energy; another player starts again")
    func energyFollowsThePlayer() throws {
        try withDefaults { defaults in
            let settings = phone(Keychain(), defaults: defaults)
            #expect(save(signedIn, in: settings))
            let energy = RecoveryEnergyDeviceSnapshot(storeInstanceID: "ledger", revision: 7, balance: 65,
                band: RecoveryEnergyCalculator.band(for: 65), entries: [], sleepState: .notEnabled,
                refreshedAt: Date(timeIntervalSince1970: 1_800_000_000))
            settings.publishRecoveryEnergySnapshot(energy)

            var again = signedIn
            again.readKey = "irk1_second"
            let version = settings.configurationVersion
            #expect(save(again, in: settings))
            #expect(settings.recoveryEnergySnapshot == energy)
            // The keys did change, so requests in flight are still dropped.
            #expect(settings.configurationVersion == version + 1)

            var friend = again
            friend.readKey = "irk1_friend"
            friend.accountTag = String(repeating: "0f", count: 32)
            #expect(save(friend, in: settings))
            #expect(settings.recoveryEnergySnapshot.storeInstanceID == "uninitialised")
        }
    }

    @Test("Signing in and out never passes through a moment with no player")
    func noMomentWithoutAPlayer() throws {
        try withDefaults { defaults in
            let settings = phone(Keychain(), defaults: defaults)
            #expect(save(shared, in: settings))
            var scopes: Set<String> = []
            let watching = settings.readIdentityChanges.sink { scopes.insert($0.scope) }
            #expect(save(signedIn, in: settings))
            #expect(save(shared, in: settings))
            #expect(scopes == [Self.ownerScope])
            watching.cancel()
        }
    }

    @Test("A player's own key without its tag is refused, and one already stored asks them to sign in again")
    func personalKeyWithoutATag() throws {
        try withDefaults { defaults in
            let keychain = Keychain()
            let settings = phone(keychain, defaults: defaults)
            #expect(save(signedIn, in: settings))
            var untagged = signedIn
            untagged.accountTag = nil
            untagged.readKey = "irk1_typed"
            #expect(!save(untagged, in: settings))
            #expect(settings.readKey == signedIn.readKey)
            #expect(settings.accountTag == Self.ownerTag)
            settings.readKey = "irk1_typed"
            #expect(!settings.save())

            // An older build writes the profile back without the fields it does
            // not know.
            let stored = try #require(keychain.profile)
            var profile = try #require(JSONSerialization.jsonObject(with: stored) as? [String: Any])
            #expect(profile["schemaVersion"] as? Int == 3)
            profile["accountTag"] = nil
            profile["appleUserID"] = nil
            keychain.profile = try JSONSerialization.data(withJSONObject: profile)
            let reopened = phone(keychain, defaults: defaults, relaunched: true)
            #expect(reopened.configuration == nil)
            #expect(reopened.writeConfiguration == nil)
            #expect(reopened.notificationWriteConfiguration == nil)
            #expect(reopened.accountScope == RecoveryEnergyScopeIdentity.unconfigured)
            // A Watch that still holds the tag goes on working.
            #expect(reopened.savedWatchApplicationContext == nil)
        }
    }

    @Test("A key typed over a player's own never takes their tag")
    func typedKeyTakesNoTag() throws {
        try withDefaults { defaults in
            let settings = phone(Keychain(), defaults: defaults)
            #expect(save(signedIn, in: settings))
            var fields = signedIn
            fields.accountTag = nil
            fields.appleUserID = nil
            #expect(settings.completing(fields) == signedIn)
            fields.readKey = "irk1_someone-else"
            #expect(settings.completing(fields).accountTag == nil)
            fields.readKey = signedIn.readKey
            fields.urlString = dev.urlString
            #expect(settings.completing(fields).accountTag == nil)
        }
    }

    @Test("A setup code carries the tag of a player's own key, and nobody else's")
    func setupCodeCarriesTheTag() throws {
        let decoded = try SetupCode.decode(SetupCode.encode(signedIn))
        #expect(decoded.accountTag == Self.ownerTag)
        #expect(decoded.appleUserID == nil)
        var stray = shared
        stray.accountTag = Self.ownerTag
        #expect(try SetupCode.encode(stray) == SetupCode.encode(shared))
    }
}
