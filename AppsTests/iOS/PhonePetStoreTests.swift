import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private actor PetHTTPRecorder {
    let status: Int
    let body: Data
    private(set) var requests: [URLRequest] = []
    init(status: Int, body: Data) { self.status = status; self.body = body }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"]))
        return (body, response)
    }
}

private let found = Date(timeIntervalSince1970: 1_788_000_000)

private func pets(owned: Set<Skill>, chances: [Skill: Double] = [:]) -> SkillPetsPayload {
    .init(pets: Skill.allCases.map { skill in
        .init(skill: skill.rawValue, owned: owned.contains(skill), acquiredAt: owned.contains(skill) ? found : nil,
              sourceWorkoutID: owned.contains(skill) ? "w-\(skill.rawValue)" : nil,
              cumulativeProbability: chances[skill] ?? 0.1)
    }, owned: owned.count)
}

private func skills(level: Int = 20) -> SkillsPayload {
    .init(skills: Skill.allCases.map {
        .init(skill: $0.rawValue, displayName: $0.displayName, level: level, earnedXP: 500, grantedXP: 0,
              totalXP: 500, xpToNextLevel: 100, progress: 0.5)
    }, totalLevel: level * Skill.allCases.count)
}

@MainActor
@Suite("Phone pets", .serialized)
struct PhonePetStoreTests {
    private let baseURL = URL(string: "https://example.invalid/api")!

    @Test("GET /pets uses the read key and decodes the route's default date encoding")
    func wireContract() async throws {
        // The route writes with Hummingbird's default `JSONEncoder`, as its
        // server test decodes it.
        let body = try JSONEncoder().encode(pets(owned: [.chest]))
        let recorder = PetHTTPRecorder(status: 200, body: body)
        let client = SkillsAPIClient(baseURL: baseURL, readKey: "synthetic-read", transport: { try await recorder.send($0) })
        let payload = try await client.pets()
        #expect(payload.pets.first { $0.skill == "chest" }?.acquiredAt == found)
        #expect(payload.owned == 1)
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path == "/api/pets")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-read")
    }

    @Test("A server without the pet store, or an impossible chance, is an error rather than empty slots")
    func refusals() async throws {
        let unavailable = PetHTTPRecorder(status: 503, body: Data())
        await #expect(throws: SkillsAPIError.server(status: 503)) {
            try await SkillsAPIClient(baseURL: baseURL, readKey: "r", transport: { try await unavailable.send($0) }).pets()
        }
        let impossible = PetHTTPRecorder(status: 200, body: try JSONEncoder().encode(pets(owned: [], chances: [.back: 1.5])))
        await #expect(throws: SkillsAPIError.malformedResponse) {
            try await SkillsAPIClient(baseURL: baseURL, readKey: "r", transport: { try await impossible.send($0) }).pets()
        }
    }

    @Test("Collections is told what the pet store is doing, and keeps the last read through a failure")
    func readingForCollections() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadSnapshotCache<SkillPetsPayload>(kind: "pets-test", rootURL: root, validate: { try PetCollection.validate($0) })
        let unconnected = PhonePetStore(settings: .preview(), skills: nil, cache: cache,
                                        fetchPets: { _, _ in throw SkillsAPIError.transport })
        await unconnected.refresh()
        #expect(unconnected.reading == .notConnected)

        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://pets.example.test"
        settings.readKey = "account-a"
        let api = ControlledWorkoutRead(pets(owned: [.back]))
        let store = PhonePetStore(settings: settings, skills: nil, cache: cache,
                                  fetchPets: { _, _ in try await api.read() })
        await api.fail(.transport)
        await store.refresh()
        #expect(store.reading == .failed("Your pets couldn't be loaded. Check the connection and try again."))

        await api.succeed(pets(owned: [.back]))
        await api.holdNext()
        let read = Task { await store.refresh() }
        do { try await api.waitForCalls(2) } catch { await api.releaseAll(); await read.value; throw error }
        #expect(store.reading == .loading)
        await api.release(2)
        await read.value
        #expect(store.reading == .loaded(nil))

        await api.fail(.transport)
        await store.refresh()
        #expect(store.reading == .loaded("Your pets couldn't refresh. Showing the last ones read."))
    }

    @Test("A server without the pets route is told apart from a failed read, and a saved read from before it goes")
    func routeNotServed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://pets.example.test"
        settings.readKey = "account-a"
        let grid = SkillGridViewModel(settings: settings, cache: .skills(rootURL: root.appendingPathComponent("skills")),
            request: { _, _ in skills() })
        let cache = ReadSnapshotCache<SkillPetsPayload>(kind: "pets-test", rootURL: root, validate: { try PetCollection.validate($0) })
        let api = ControlledWorkoutRead(pets(owned: [.back]))
        let store = PhonePetStore(settings: settings, skills: grid, cache: cache,
                                  fetchPets: { _, _ in try await api.read() })
        await store.refresh()
        #expect(store.reading == .loaded(nil))
        #expect(grid.snapshots.contains(where: \.hasPet))

        await api.fail(.server(status: 404))
        await store.refresh()
        #expect(store.reading == .notServed)
        #expect(store.collection == nil)
        #expect(grid.snapshots.allSatisfy { !$0.hasPet })
        let relaunched = PhonePetStore(settings: settings, skills: nil, cache: cache,
                                       fetchPets: { _, _ in try await api.read() })
        #expect(relaunched.collection == nil, "A saved read must not outlive the route it came from.")

        await api.fail(.transport)
        await store.refresh()
        #expect(store.reading == .failed("Your pets couldn't be loaded. Check the connection and try again."))

        await api.succeed(pets(owned: [.back]))
        await store.refresh()
        #expect(store.reading == .loaded(nil))
        #expect(grid.snapshots.contains(where: \.hasPet))
        withExtendedLifetime(relaunched) {}
    }

    @Test("Owned pets mark their skill tiles, survive a skills refresh and never cross accounts")
    func tilesAndAccounts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "pet-store-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://pets.example.test"
        settings.readKey = "account-a"
        let grid = SkillGridViewModel(settings: settings, cache: .skills(rootURL: root.appendingPathComponent("skills")),
            request: { _, _ in skills() })
        let cache = ReadSnapshotCache<SkillPetsPayload>(kind: "pets-test", rootURL: root, validate: { try PetCollection.validate($0) })
        let store = PhonePetStore(settings: settings, skills: grid, cache: cache, defaults: defaults,
            fetchPets: { _, _ in pets(owned: [.back, .calves]) })

        await store.refresh()
        #expect(store.collection?.ownedSkills == [.back, .calves])
        #expect(Set(grid.snapshots.filter(\.hasPet).map(\.skill)) == [.back, .calves])
        await grid.refresh()
        #expect(Set(grid.snapshots.filter(\.hasPet).map(\.skill)) == [.back, .calves])

        store.makeActive(.calves)
        #expect(grid.activePet == .calves)
        #expect(store.collection?.active == .calves)
        store.makeActive(.chest)
        #expect(grid.activePet == .calves, "An unowned pet cannot replace the choice")

        settings.readKey = "account-b"
        #expect(store.collection == nil)
        await grid.refresh()
        #expect(grid.snapshots.allSatisfy { !$0.hasPet })
        #expect(grid.activePet == nil)

        settings.readKey = "account-a"
        let offline = PhonePetStore(settings: settings, skills: grid, cache: cache, defaults: defaults,
            fetchPets: { _, _ in throw SkillsAPIError.transport })
        await offline.refresh()
        #expect(offline.isLastKnown)
        #expect(offline.collection?.active == .calves, "The choice is kept per account on this iPhone")
        await grid.refresh()
        #expect(Set(grid.snapshots.filter(\.hasPet).map(\.skill)) == [.back, .calves])
        #expect(grid.activePet == .calves)
        offline.makeActive(nil)
        #expect(grid.activePet == nil)
        #expect(offline.collection?.active == nil)
        withExtendedLifetime(store) {}
    }
}
