import Foundation
import Testing

@testable import Ironroad

/// A profile that keeps its remembered worlds in memory. Every test here is
/// about what the picker shows, so none of them should touch — or leave
/// anything behind in — this device's real Keychain.
@MainActor
private func isolatedSettings(loadsStoredValues: Bool = false) -> ConnectionSettings {
    ConnectionSettings(
        defaults: UserDefaults(suiteName: "ironroad.tests.\(UUID().uuidString)")!,
        activatesConnectivity: false,
        loadsStoredValues: loadsStoredValues,
        // No stored keys. These tests are about what the app knows when it
        // has been told nothing -- and a test that reached the real ones
        // would print them into a build log on the first failure, which is
        // exactly how this rule was learned.
        bundledCredentials: { _ in nil }
    )
}

@Suite("Server worlds")
struct ServerWorldTests {
    @Test("The two worlds are distinct and only the real one ships an address")
    func theCatalogue() {
        #expect(ServerWorld.all.count == 2)
        #expect(Set(ServerWorld.all.map(\.id)).count == 2)
        #expect(ServerWorld.production.defaultURLString == "https://ironroad.fly.dev")
        #expect(
            ServerWorld.dev.defaultURLString == "https://ironroad-dev.fly.dev"
        )
        // Two worlds, two addresses: pointing the dev picker at the
        // real server would let a test write reach the only ledger that
        // cannot be rebuilt.
        #expect(
            ServerWorld.dev.defaultURLString != ServerWorld.production.defaultURLString
        )
    }

    @Test("A saved address selects its own world, not the first one")
    func matchingAnAddress() {
        #expect(ServerWorld.world(matching: "https://ironroad.fly.dev") == .production)
        #expect(ServerWorld.world(matching: "  https://ironroad.fly.dev  ") == .production)
        #expect(ServerWorld.world(matching: "https://somewhere.else") == nil)
    }

    @Test("An empty address matches no world")
    func emptyMatchesNothing() {
        #expect(ServerWorld.world(matching: "") == nil)
        #expect(ServerWorld.world(matching: "   ") == nil)
    }

    @Test("Each world's own address selects it")
    func devMatchesItsOwnAddress() {
        #expect(
            ServerWorld.world(matching: "https://ironroad-dev.fly.dev") == .dev
        )
    }

    @Test("A world nobody has used, on a build carrying no keys, shows only its address")
    @MainActor
    func fieldsBeforeAnythingIsRemembered() {
        let settings = isolatedSettings()

        let real = settings.fields(for: .production)
        #expect(real.urlString == ServerWorld.production.defaultURLString)
        #expect(real.readKey.isEmpty)
        #expect(real.appWriteKey.isEmpty)
        #expect(real.notificationWriteKey.isEmpty)

        let dev = settings.fields(for: .dev)
        #expect(dev.urlString == ServerWorld.dev.defaultURLString)
        // The address is not a secret and ships with the app; the keys are,
        // and are blank until they are entered once.
        #expect(dev.readKey.isEmpty)
        #expect(dev.appWriteKey.isEmpty)
    }

    @Test("Each world keeps its own credentials, so switching back restores them")
    @MainActor
    func eachWorldIsRememberedSeparately() {
        let settings = isolatedSettings()
        let realKeys = ServerWorldCredentials(
            urlString: "https://ironroad.fly.dev",
            readKey: "8f2c1d94ab7e",
            appWriteKey: "0b55e7a3c118",
            notificationWriteKey: "c40d9e6218fa"
        )
        let devKeys = ServerWorldCredentials(
            urlString: "https://ironroad-dev.fly.dev",
            readKey: "77e4b0a29d63",
            appWriteKey: "1ac86f30b592",
            notificationWriteKey: "e912d7c05b4a"
        )

        #expect(settings.remember(realKeys, for: .production))
        #expect(settings.remember(devKeys, for: .dev))

        // The point of the whole feature: the second visit to a world costs a
        // tap, and picking one world never overwrites the other.
        #expect(settings.fields(for: .production) == realKeys)
        #expect(settings.fields(for: .dev) == devKeys)
    }

    @Test("Remembering a world again replaces only that world")
    @MainActor
    func rememberingTwiceReplaces() {
        let settings = isolatedSettings()
        let first = ServerWorldCredentials(
            urlString: "https://ironroad.fly.dev",
            readKey: "aa19f47c2b6d",
            appWriteKey: "",
            notificationWriteKey: ""
        )
        let rotated = ServerWorldCredentials(
            urlString: "https://ironroad.fly.dev",
            readKey: "63be08d5147f",
            appWriteKey: "",
            notificationWriteKey: ""
        )
        let untouched = ServerWorldCredentials(
            urlString: "https://ironroad-dev.fly.dev",
            readKey: "2f7a91cb3e80",
            appWriteKey: "",
            notificationWriteKey: ""
        )

        settings.remember(first, for: .production)
        settings.remember(untouched, for: .dev)
        settings.remember(rotated, for: .production)

        // A rotated key must not leave the superseded one recoverable behind
        // it, and must not disturb the other world.
        #expect(settings.remembered(world: .production) == rotated)
        #expect(settings.remembered(world: .dev) == untouched)
        #expect(settings.rememberedWorlds().count == 2)
    }

    @Test("Forgetting a world empties its fields back to the world's own default")
    @MainActor
    func forgetting() {
        let settings = isolatedSettings()
        settings.remember(
            ServerWorldCredentials(
                urlString: "https://ironroad.fly.dev",
                readKey: "d3081be5629c",
                appWriteKey: "",
                notificationWriteKey: ""
            ),
            for: .production
        )

        #expect(settings.forget(world: .production))
        #expect(settings.remembered(world: .production) == nil)
        #expect(settings.fields(for: .production).readKey.isEmpty)
        // Forgetting something that was never remembered is not an error.
        #expect(settings.forget(world: .dev))
    }

    @Test("A preview profile never reads or writes the device's remembered worlds")
    @MainActor
    func previewProfileIsIsolated() {
        // Two preview profiles must not see each other's worlds. If either
        // one reached the Keychain they would, and a UI test would pre-fill
        // from whatever an earlier run left behind.
        let first = ConnectionSettings.preview()
        let second = ConnectionSettings.preview()

        first.remember(
            ServerWorldCredentials(
                urlString: "https://ironroad.fly.dev",
                readKey: "9c1f4a70de23",
                appWriteKey: "",
                notificationWriteKey: ""
            ),
            for: .production
        )

        #expect(second.rememberedWorlds().isEmpty)
    }

    @Test("A real profile's worlds survive into the next launch")
    @MainActor
    func durableProfileOutlivesTheInstance() {
        // Every other test here runs in memory, which would pass just as well
        // if the Keychain write were never wired up. This one is the real
        // path, so it restores whatever this simulator had beforehand.
        let before = isolatedSettings(loadsStoredValues: true)
        let saved = before.rememberedWorlds()
        defer {
            for world in ServerWorld.all {
                if let original = saved[world.id] {
                    before.remember(original, for: world)
                } else {
                    before.forget(world: world)
                }
            }
        }

        let probe = ServerWorldCredentials(
            urlString: "https://ironroad-dev.fly.dev",
            readKey: "5b7e2f04ca91",
            appWriteKey: "e08c34a715bd",
            notificationWriteKey: "71d69fb2408e"
        )
        #expect(before.remember(probe, for: .dev))

        // A second instance stands in for the next launch: it shares nothing
        // with the first except durable storage.
        let after = isolatedSettings(loadsStoredValues: true)
        #expect(after.remembered(world: .dev) == probe)
    }

    // MARK: What the Connection page offers a player (app audit F08, F09)

    @Test("A build without keys leads with the setup code and offers no world by name")
    func keylessBuildLeadsWithSetupCode() {
        let layout = ConnectionPageLayout(bundledWorlds: [])
        #expect(layout.leadsWithSetupCode)
        #expect(!layout.showsWorldPicker)
        #expect(layout.worldChoices.isEmpty)
    }

    @Test("A build with keys offers only the worlds it carries keys for")
    func keyedBuildOffersOnlyItsOwnWorlds() {
        let both = ConnectionPageLayout(bundledWorlds: [.dev, .production])
        #expect(!both.leadsWithSetupCode)
        #expect(both.showsWorldPicker)
        #expect(both.worldChoices == [.production, .dev], "catalogue order, whatever order they arrive in")

        // One world is no choice at all: no picker, just the connected line.
        let one = ConnectionPageLayout(bundledWorlds: [.production])
        #expect(!one.leadsWithSetupCode)
        #expect(!one.showsWorldPicker)
        #expect(one.worldChoices == [.production])
    }

    @Test("The profile reports the worlds whose keys shipped, and the preview profile none")
    @MainActor
    func profileReportsBundledWorlds() {
        let keyed = ConnectionSettings(
            defaults: UserDefaults(suiteName: "ironroad.tests.\(UUID().uuidString)")!,
            activatesConnectivity: false,
            loadsStoredValues: false,
            // Fixture values only; never the real keys.
            bundledCredentials: { world in
                world == .dev
                    ? ServerWorldCredentials(urlString: world.defaultURLString, readKey: "fixture-read",
                                             appWriteKey: "", notificationWriteKey: "")
                    : nil
            }
        )
        #expect(keyed.bundledWorlds == [.dev])
        #expect(isolatedSettings().bundledWorlds.isEmpty)
        #expect(ConnectionPageLayout(bundledWorlds: isolatedSettings().bundledWorlds).leadsWithSetupCode)
    }

    @Test("The connected line names the world in a player's words")
    func connectedLine() {
        #expect(ConnectionPageLayout.statusLine(connectedURLString: nil) == "Not connected yet.")
        #expect(ConnectionPageLayout.statusLine(connectedURLString: "https://ironroad.fly.dev")
            == "Connected to Ironroad.")
        #expect(ConnectionPageLayout.statusLine(connectedURLString: "https://ironroad-dev.fly.dev")
            == "Connected to the test world.")
        #expect(ConnectionPageLayout.statusLine(connectedURLString: "https://somewhere.else")
            == "Connected to your server.")
    }
}
