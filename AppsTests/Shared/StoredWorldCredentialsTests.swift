import Foundation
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
                notificationWriteKey: ""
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
