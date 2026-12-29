import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Fading speed in Settings", .serialized)
@MainActor
struct PhoneFadingSpeedStoreTests {
    private actor Server: FadingSpeedAPI {
        var held = SkillDecay.Speed.normal
        var refusal: FadingSpeedClientError?
        func refuse(_ error: FadingSpeedClientError?) { refusal = error }
        func speed() async throws -> DecaySpeedPayload { try answer() }
        func choose(_ speed: SkillDecay.Speed) async throws -> DecaySpeedPayload {
            if refusal == nil { held = speed }
            return try answer()
        }
        private func answer() throws -> DecaySpeedPayload {
            if let refusal { throw refusal }
            return .init(speed: held, startsAt: Date(timeIntervalSince1970: 4_000))
        }
    }

    private func withStore(_ body: (PhoneFadingSpeedStore, Server, ConnectionSettings) async throws -> Void) async throws {
        let suite = "FadingSpeed-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                          bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://fading.invalid", readKey: "account-a"))
        let server = Server()
        let store = PhoneFadingSpeedStore(settings: settings, cache: .fadingSpeed(rootURL: folder),
                                          clientProvider: { server })
        try await body(store, server, settings)
    }

    @Test("The server's speed is shown, and a choice it takes replaces it")
    func readsAndChooses() async throws {
        try await withStore { store, server, _ in
            await store.refresh()
            #expect(store.speed == .normal)
            #expect(await store.choose(.hard))
            #expect(store.speed == .hard)
            #expect(store.choosing == nil)
            #expect(await server.held == .hard)
            #expect(await store.choose(.hard) == false, "Tapping the speed already chosen asks nothing.")
        }
    }

    @Test("A refused choice goes back to the speed the server holds, and says why")
    func refused() async throws {
        try await withStore { store, server, _ in
            await store.refresh()
            await server.refuse(.writeNotConfigured)
            #expect(await store.choose(.easy) == false)
            #expect(store.speed == .normal)
            #expect(store.errorMessage == FadingSpeedClientError.writeNotConfigured.errorDescription)
            await server.refuse(nil)
            await store.refresh()
            #expect(store.errorMessage == nil)
        }
    }

    @Test("Another account never sees the last one's speed")
    func anotherAccount() async throws {
        try await withStore { store, _, settings in
            await store.refresh()
            #expect(await store.choose(.hard))
            #expect(settings.save(serverURLString: "https://elsewhere.invalid", readKey: "account-b"))
            #expect(store.speed == nil)
        }
    }
}
