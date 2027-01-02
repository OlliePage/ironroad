import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The wardrobe kept for training")
struct WardrobeCacheTests {
    private static let seated = "RestRoadTallSitting"
    private static let ride = "TrainRideTurn"
    private static let cuirass = OwnBody(levels: [.chest: 99], worn: [.body: "plate"])
    private static let jerkin = OwnBody(levels: [:], worn: [.body: "leather"])
    private static let ground = Data("earth".utf8)
    private static let steel = Data("steel".utf8)
    private static let hide = Data("hide!".utf8)
    private static let hood = Data("hood!".utf8)

    private actor Store {
        private(set) var asked = [String]()
        func fetch(_ request: WardrobeCache.Request) async throws -> Data {
            asked.append(request.path)
            try await Task.sleep(for: .milliseconds(5))
            let data = try #require([steel, hide, hood].first { request.path == "objects/\(digest($0)).png" })
            #expect(request.bytes == data.count)
            return data
        }
    }

    private static func digest(_ data: Data) -> String { SHA256.hexDigest(Array(data)) }

    /// Duplicate plate art across two poses, with the other stage and unworn items absent on disk.
    private func device(riderPlate: Data? = nil, _ run: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let layers: [BodyArtBook.Layer] = [
            .init(name: "ground"),
            .init(name: "bare", hiddenBy: [.body]),
            .init(name: "coat", skills: [.chest], stages: [1, 20], slot: .body, items: ["plate", "leather"]),
            .init(name: "hood", slot: .head, items: ["hood"]),
        ]
        let book = BodyArtBook(pictures: [Self.seated: layers, Self.ride: layers])
        let raw = try JSONEncoder().encode(book)
        let base = root.appendingPathComponent("own-body")
        var files = [String: Any]()
        for path in book.allFiles {
            var bytes = Self.ground, info = [String: Any]()
            if let item = ["plate", "leather", "hood"].first(where: { path.contains("-" + $0) }) {
                info["item"] = item
                if path.hasSuffix("plate-20.png") {
                    bytes = path.hasPrefix(Self.ride + "/") ? riderPlate ?? Self.steel : Self.steel
                }
                else if path.hasSuffix("leather-01.png") { bytes = Self.hide }
                else if item == "hood" { bytes = Self.hood }
                else { bytes = Data("other".utf8) }
            } else {
                let file = base.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: file)
            }
            info["sha256"] = Self.digest(bytes)
            info["bytes"] = bytes.count
            files[path] = info
        }
        try raw.write(to: base.appendingPathComponent("book.json"))
        let catalogue: [String: Any] = ["schema": 1, "bookSHA256": Self.digest(raw), "files": files]
        try JSONSerialization.data(withJSONObject: catalogue).write(to: root.appendingPathComponent("wardrobe.json"))
        try await run(root)
    }

    @Test func onlyTheOutfitAtThisSizeDownloadsOnceAndSurvivesRelaunch() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            let poses = [Self.seated, Self.ride]
            async let first: Void = cache.prepare(poses, of: Self.cuirass, fetch: store.fetch)
            async let second: Void = cache.prepare(poses, of: Self.cuirass, fetch: store.fetch)
            _ = try await (first, second)
            #expect(await store.asked.count == 1)
            let offline = try WardrobeCache(local: root, player: "one", root: root)
            try await offline.prepare(poses, of: Self.cuirass)
            #expect(try await offline.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
            #expect(try await offline.layers(Self.ride, of: OwnBody(levels: [:])) == [Self.ground, Self.ground])
            let other = try WardrobeCache(local: root, player: "two", root: root)
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await other.layers(Self.seated, of: Self.cuirass)
            }
        }
    }

    @Test func raceOutfitSurvivesOfflineWithoutEvictingThePlayerOrCrossingAccounts() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root, byteLimit: 10)
            try await cache.prepare([Self.ride], of: Self.cuirass, fetch: store.fetch)
            let rival = try await cache.preview(Self.ride, of: Self.jerkin, forRace: true, fetch: store.fetch)
            #expect(rival == [Self.ground, Self.hide])
            let offline = try WardrobeCache(local: root, player: "one", root: root, byteLimit: 10)
            #expect(try await offline.layers(Self.ride, of: Self.jerkin) == rival)
            let other = try WardrobeCache(local: root, player: "two", root: root)
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await other.layers(Self.ride, of: Self.jerkin)
            }
            // The opponent's next find needs five more bytes. It can be
            // shown, but cannot displace the player's pinned cuirass.
            let hood = OwnBody(levels: [:], worn: [.body: "leather", .head: "hood"])
            let both = try await offline.preview(Self.ride, of: hood, forRace: true, fetch: store.fetch)
            #expect(both == [Self.ground, Self.hide, Self.hood])
            #expect(try await offline.layers(Self.ride, of: Self.cuirass) == [Self.ground, Self.steel])
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await offline.layers(Self.ride, of: hood)
            }
        }
    }

    @Test func previewOnlyUsesVerifiedLayersWithoutKeepingAnotherPlayersOutfit() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            let preview = try await cache.preview(Self.seated, of: Self.jerkin, fetch: store.fetch)
            #expect(preview == [Self.ground, Self.hide])
            #expect(try await cache.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await cache.layers(Self.seated, of: Self.jerkin)
            }
            await #expect(throws: WardrobeCache.Fault.incorrectData) {
                _ = try await cache.preview(Self.seated, of: Self.jerkin) { _ in Self.steel }
            }
        }
    }

    private actor Readiness {
        private(set) var poses = [String]()
        func record(_ pose: String) { poses.append(pose) }
    }

    @Test func seatedPoseIsAvailableWhileTheNextPoseIsStillDownloading() async throws {
        let ride = Data("ride!".utf8)
        try await device(riderPlate: ride) { root in
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            let readiness = Readiness()
            let pins = root.appendingPathComponent("Wardrobe/\(PlayerTraces.token("one"))/current.json")
            await #expect(throws: URLError.self) {
                let record: WardrobeCache.PoseReady = { pose in await readiness.record(pose) }
                try await cache.prepare([Self.seated, Self.ride], of: Self.cuirass, poseReady: record, fetch: { request in
                    if request.path == "objects/\(Self.digest(ride)).png" {
                        #expect(await readiness.poses == [Self.seated])
                        #expect(try await cache.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
                        #expect(!FileManager.default.fileExists(atPath: pins.path))
                        throw URLError(.notConnectedToInternet)
                    }
                    #expect(request.path == "objects/\(Self.digest(Self.steel)).png")
                    return Self.steel
                })
            }
            #expect(await readiness.poses == [Self.seated])
            #expect(!FileManager.default.fileExists(atPath: pins.path))
        }
    }

    @Test func missingSeatedLayerStillPreparesRideWithoutReplacingOfflineOutfit() async throws {
        let ride = Data("ride!".utf8)
        try await device(riderPlate: ride) { root in
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            let readiness = Readiness()
            try await cache.prepare([Self.seated], of: Self.jerkin, fetch: Store().fetch)
            let pins = root.appendingPathComponent("Wardrobe/\(PlayerTraces.token("one"))/current.json")
            let original = try Data(contentsOf: pins)
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                try await cache.prepare([Self.seated, Self.ride], of: Self.cuirass, poseReady: {
                    await readiness.record($0)
                }, fetch: { request in
                    if request.path == "objects/\(Self.digest(Self.steel)).png" {
                        throw WardrobeCache.Fault.missingLayer
                    }
                    return ride
                })
            }
            #expect(await readiness.poses == [Self.ride])
            #expect(try Data(contentsOf: pins) == original)
            let restored = try WardrobeCache(local: root, player: "one", root: root)
            #expect(try await restored.layers(Self.ride, of: Self.cuirass) == [Self.ground, ride])
            #expect(try await restored.layers(Self.seated, of: Self.jerkin) == [Self.ground, Self.hide])
        }
    }

    @Test func anOnlineRefreshCanOvertakeAnOfflineLaunchCheck() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            async let warmup: Void? = try? cache.prepare([Self.seated], of: Self.cuirass)
            async let refresh: Void = cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            _ = try await (warmup, refresh)
            #expect(await store.asked.count == 1)
            #expect(try await cache.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
        }
    }

    @Test func badAnswersPreserveTheLastOutfitAndAnIncompleteOneCannotBeRead() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            let change = OwnBody(levels: [:], worn: [.body: "leather", .head: "hood"])
            for wrong in [Self.steel, Data(repeating: 0, count: 6)] {
                await #expect(throws: WardrobeCache.Fault.incorrectData) {
                    try await cache.prepare([Self.seated], of: change) { request in
                        request.path.contains(Self.digest(Self.hide)) ? Self.hide : wrong
                    }
                }
            }
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await cache.layers(Self.seated, of: change)
            }
            #expect(try await cache.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
        }
    }

    @Test func limitsProtectWornKitAndFreeOldPieces() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root, byteLimit: 10)
            let change = OwnBody(levels: [:], worn: [.body: "leather", .head: "hood"])
            try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            await #expect(throws: WardrobeCache.Fault.capacity) {
                try await cache.prepare([Self.seated], of: change, fetch: store.fetch)
            }
            #expect(await store.asked.count == 1)
            try await cache.prepare([Self.seated], of: Self.jerkin, fetch: store.fetch)
            try await cache.prepare([Self.seated], of: change, fetch: store.fetch)
            #expect(try await cache.layers(Self.seated, of: change) == [Self.ground, Self.hide, Self.hood])
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await cache.layers(Self.seated, of: Self.cuirass)
            }
        }
    }

    @Test func rejectAChangedBookAndADamagedBaseBeforeFetchingAnything() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            try Self.steel.write(to: root.appendingPathComponent("own-body/\(Self.seated)/ground.png"))
            await #expect(throws: WardrobeCache.Fault.incorrectData) {
                try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            }
            #expect(await store.asked.isEmpty)
            try Data("{}".utf8).write(to: root.appendingPathComponent("own-body/book.json"))
            #expect(throws: WardrobeCache.Fault.invalidCatalogue) {
                _ = try WardrobeCache(local: root, player: "one", root: root)
            }
        }
    }

    @Test func streamedAnswersHaveAnExactLimit() async throws {
        let request = WardrobeCache.Request(path: "objects/example.png", bytes: 5)
        func stream(_ bytes: Data) -> AsyncStream<UInt8> {
            AsyncStream { feed in
                for byte in bytes { feed.yield(byte) }
                feed.finish()
            }
        }
        #expect(try await request.read(stream(Self.steel)) == Self.steel)
        for size in [0, 4, 6] {
            await #expect(throws: WardrobeCache.Fault.incorrectData) {
                _ = try await request.read(stream(Data(repeating: 0, count: size)))
            }
        }
    }

    @Test func damagedLocalKitIsFetchedAgainAndSignOutEndsWork() async throws {
        try await device { root in
            let store = Store()
            let cache = try WardrobeCache(local: root, player: "one", root: root)
            try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            let folder = root.appendingPathComponent("Wardrobe/\(PlayerTraces.token("one"))/objects")
            let file = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
            try Self.hide.write(to: file)
            await #expect(throws: WardrobeCache.Fault.incorrectData) {
                _ = try await cache.layers(Self.seated, of: Self.cuirass)
            }
            try await cache.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            #expect(await store.asked.count == 2)
            await #expect(throws: CancellationError.self) {
                try await cache.prepare([Self.seated], of: Self.jerkin) { _ in
                    await cache.retire()
                    return Self.hide
                }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [file.lastPathComponent])
            await #expect(throws: WardrobeCache.Fault.retired) {
                _ = try await cache.layers(Self.seated, of: Self.cuirass)
            }
        }
    }

    #if canImport(Darwin)
    @Test func stopAnUnfinishedTransferOnCancellationOrRetirement() async throws {
        for retiring in [false, true] {
            try await device { root in
                let sender = try WardrobeCache.Transport(base: URL(string: "https://art.invalid/waiting")!, protocolClass: WardrobeFixture.self)
                let cache = try WardrobeCache(local: root, player: "one", root: root)
                let download = Task { try await cache.prepare([Self.seated], of: Self.cuirass, fetch: sender.fetch) }
                defer { download.cancel() }
                try await WardrobeFixture.signal(WardrobeFixture.waiting.stream)
                if retiring { await cache.retire() } else { download.cancel() }
                await #expect(throws: (any Error).self) { try await download.value }
                try await WardrobeFixture.signal(WardrobeFixture.cancelled.stream)
                let reopened = try WardrobeCache(local: root, player: "one", root: root)
                await #expect(throws: WardrobeCache.Fault.missingLayer) {
                    _ = try await reopened.layers(Self.seated, of: Self.cuirass)
                }
            }
        }
    }
    #endif

    @Test func aColdLaunchCannotEvictTheLastOutfitEvenWithDamagedPins() async throws {
        try await device { root in
            let store = Store()
            func launched() throws -> WardrobeCache {
                try WardrobeCache(local: root, player: "one", root: root, byteLimit: 10)
            }
            let first = try launched()
            try await first.prepare([Self.seated], of: Self.jerkin, fetch: store.fetch)
            try await first.prepare([Self.seated], of: Self.cuirass, fetch: store.fetch)
            let change = OwnBody(levels: [:], worn: [.head: "hood"])
            let reopened = try launched()
            await #expect(throws: WardrobeCache.Fault.incorrectData) {
                try await reopened.prepare([Self.seated], of: change) { _ in Self.hide }
            }
            #expect(try await reopened.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
            await #expect(throws: WardrobeCache.Fault.missingLayer) {
                _ = try await reopened.layers(Self.seated, of: Self.jerkin)
            }
            let pins = root.appendingPathComponent("Wardrobe/\(PlayerTraces.token("one"))/current.json")
            try Data("{}".utf8).write(to: pins)
            let cold = try launched()
            let both = OwnBody(levels: [:], worn: [.head: "hood", .body: "leather"])
            await #expect(throws: WardrobeCache.Fault.capacity) {
                try await cold.prepare([Self.seated], of: both, fetch: store.fetch)
            }
            #expect(try await cold.layers(Self.seated, of: Self.cuirass) == [Self.ground, Self.steel])
            try await cold.prepare([Self.seated], of: Self.cuirass)
            try await cold.prepare([Self.seated], of: Self.jerkin, fetch: store.fetch)
            try await launched().prepare([Self.seated], of: both, fetch: store.fetch)
        }
    }
}

#if canImport(Darwin)
/// Installed on the transport's private session only. All hosts and all paths
/// are answered here, including any accidental attempt to follow the redirect.
private final class WardrobeFixture: URLProtocol {
    static let waiting = AsyncStream<Void>.makeStream()
    static let cancelled = AsyncStream<Void>.makeStream()

    static func signal(_ stream: AsyncStream<Void>) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in stream { return } }
            group.addTask { try await Task.sleep(for: .seconds(5)); throw URLError(.timedOut) }
            defer { group.cancelAll() }
            _ = try await group.next()
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let client else { return }
        let scenario = url.pathComponents[1]
        #expect(request.httpMethod == "GET")
        #expect(url.host == "art.invalid")
        #expect(url.pathComponents.count == 4)
        #expect(url.pathComponents.dropFirst(2).first == "objects")
        #expect(!request.httpShouldHandleCookies)
        for field in ["Cookie", "Authorization", "Proxy-Authorization"] {
            #expect(request.value(forHTTPHeaderField: field) == nil)
        }
        guard scenario != "followed" else {
            Issue.record("The artwork request followed a redirect")
            client.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let status = ["redirect": 302, "failure": 503, "missing": 404, "partial": 206][scenario] ?? 200
        let destination = URL(string: "https://other.invalid/followed")!
        var headers = ["Content-Type": "image/png", "Set-Cookie": "tracking=unwanted"]
        if scenario == "redirect" { headers["Location"] = destination.absoluteString }
        if scenario == "declared" { headers["Content-Length"] = "9000000" }
        if scenario == "encoded" { headers["Content-Encoding"] = "gzip" }
        let reply = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        if scenario == "redirect" {
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: destination), redirectResponse: reply)
            return
        }
        client.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: Data("ir".utf8))
        if scenario == "waiting" {
            Self.waiting.continuation.yield()
            return
        }
        if scenario != "short" {
            client.urlProtocol(self, didLoad: Data("on".utf8))
        }
        if scenario == "long" { client.urlProtocol(self, didLoad: Data([0])) }
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        if request.url?.pathComponents[1] == "waiting" { Self.cancelled.continuation.yield() }
    }
}

@Suite("The anonymous wardrobe transport")
struct WardrobeTransportTests {
    private static let object = WardrobeCache.Request(path: "objects/" + String(repeating: "a", count: 64) + ".png", bytes: 4)

    private func transport(_ scenario: String) throws -> WardrobeCache.Transport {
        // Beside a release's archive each of these waited 44 seconds for its turn (2 January 2027).
        try WardrobeCache.Transport(base: URL(string: "https://art.invalid/\(scenario)")!, protocolClass: WardrobeFixture.self, patience: 300)
    }

    @Test func anonymousRequestsOnlyAtTheConfiguredRoot() async throws {
        for address in ["http://art.invalid", "https://name:pass@art.invalid", "https://art.invalid?x=1",
                        "https://art.invalid/#fragment", "file:///tmp"] {
            #expect(throws: URLError.self) { _ = try WardrobeCache.Transport(base: URL(string: address)!) }
        }
        let sender = try transport("ok")
        for _ in 0..<2 {
            #expect(try await sender.fetch(Self.object) == Data("iron".utf8))
        }
        for bad in ["../other", "https://other.invalid/escape", "objects/invalid.png"] {
            await #expect(throws: WardrobeCache.Fault.invalidCatalogue) {
                _ = try await sender.fetch(.init(path: bad, bytes: 4))
            }
        }
    }

    @Test(arguments: ["redirect", "failure", "missing", "partial", "declared", "short", "long", "encoded"])
    func rejectsUnexpectedResponses(_ scenario: String) async throws {
        let sender = try transport(scenario)
        do {
            _ = try await sender.fetch(Self.object)
            Issue.record("Expected the transport to reject \(scenario)")
        } catch WardrobeCache.Fault.missingLayer {
            #expect(scenario == "missing")
        } catch is WardrobeCache.Transport.TemporaryResponse {
            #expect(scenario == "failure")
        } catch WardrobeCache.Fault.incorrectData {
            #expect(["short", "long"].contains(scenario))
        } catch let error as URLError {
            #expect(scenario != "failure" && scenario != "missing")
            #expect(error.code == .badServerResponse || scenario == "redirect" && error.code == .cancelled)
        }
    }
}
#endif
