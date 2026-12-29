import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone bestiary", .serialized)
struct PhoneBestiaryStoreTests {
    private static let met = Compendium.build(records: [
        SpeciesRecordCounts(speciesID: "moor_bandit", fought: 2, killed: 1, killedYou: 0, dropsSeen: [])
    ], walkedBiomes: ["lowland_moor"])

    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("bestiary-\(UUID().uuidString)")

    private func store(_ settings: ConnectionSettings, _ api: ControlledWorkoutRead<CompendiumPayload>) -> PhoneBestiaryStore {
        PhoneBestiaryStore(
            settings: settings,
            cache: .init(kind: "bestiary-test", rootURL: root, validate: { try BestiaryPresentation.validate($0) }),
            fetch: { _, _ in try await api.read() }
        )
    }

    private func connected() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bestiary.example.test"
        settings.readKey = "account-a"
        return settings
    }

    @Test("Collections is told how the read stands, and a server without the route is not a failure")
    func readings() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let api = ControlledWorkoutRead(Self.met)
        let unconnected = store(.preview(), api)
        await unconnected.refresh()
        #expect(unconnected.reading == .notConnected)

        let settings = connected()
        let bestiary = store(settings, api)
        await api.fail(.transport)
        await bestiary.refresh()
        #expect(bestiary.reading == .failed("Your bestiary couldn't be loaded. Check the connection and try again."))

        await api.succeed(Self.met)
        await bestiary.refresh()
        #expect(bestiary.reading == .loaded(nil))
        #expect(bestiary.book?.metCount == 1)
        #expect(bestiary.book?.lands.map(\.name) == ["Lowland moor"])

        await api.fail(.server(status: 404))
        await bestiary.refresh()
        #expect(bestiary.reading == .notServed)
        #expect(store(settings, api).book == nil, "A saved read must not outlive the route it came from.")
    }

    @Test("What one player has met is kept for them, and never shown to the next")
    func accounts() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = connected()
        let api = ControlledWorkoutRead(Self.met)
        let bestiary = store(settings, api)
        await bestiary.refresh()
        #expect(bestiary.book?.metCount == 1)

        settings.readKey = "account-b"
        #expect(bestiary.book == nil)

        settings.readKey = "account-a"
        await api.fail(.transport)
        await bestiary.refresh()
        #expect(bestiary.book?.metCount == 1)
        #expect(bestiary.reading == .loaded("Your bestiary couldn't refresh. Showing the last one read."))
    }
}
