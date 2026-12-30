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
    private func device(_ run: (URL) async throws -> Void) async throws {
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
                if path.hasSuffix("plate-20.png") { bytes = Self.steel }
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
