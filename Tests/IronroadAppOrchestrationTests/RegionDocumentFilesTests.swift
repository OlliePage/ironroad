import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The region kept on the device")
struct RegionDocumentFilesTests {
    private static let player = "https://one.example#credential-" + String(repeating: "ab", count: 32)

    /// A server with one region to give, and how often it was asked.
    private actor Server {
        private(set) var asked = 0
        private let region: WorldRegion
        init(_ region: WorldRegion) { self.region = region }
        func answer() -> Data {
            asked += 1
            return Data(region.document.canonicalBytes)
        }
    }

    private func onADevice(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RegionDocumentFiles-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    private func kept(in folder: URL) -> [URL] {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return all.filter { $0.pathExtension == "json" }
    }

    @Test("A region is asked for once, then read from the device, and goes when the next one or another player comes")
    func askedOnce() async throws {
        try await onADevice { folder in
            let files = RegionDocumentFiles(folder: folder)
            let next = try WorldRegionOpening.region(index: 1, for: .owner, levels: [:])
            let first = Server(.lowlands), second = Server(next)
            for _ in 0..<2 {
                #expect(try await files.region(WorldRegion.lowlands.documentKey, of: Self.player) { await first.answer() } == .lowlands)
            }
            #expect(await first.asked == 1)

            #expect(try await files.region(next.documentKey, of: Self.player) { await second.answer() } == next)
            #expect(kept(in: folder).map(\.lastPathComponent) == ["\(next.seed)-\(next.generator).json"])

            _ = try await files.region(next.documentKey, of: "somebody else") { await second.answer() }
            #expect(await second.asked == 2, "nobody is shown what another player's phone kept")

            let suite = "RegionDocumentFilesTests." + UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            #expect(PlayerTraces(folder: folder, defaults: defaults).clear(Self.player))
            #expect(kept(in: folder).count == 1)
        }
    }

    @Test("A damaged copy is asked for again, and an answer about another region is neither drawn nor kept")
    func onlyTheRightOne() async throws {
        try await onADevice { folder in
            let files = RegionDocumentFiles(folder: folder)
            let server = Server(.lowlands)
            let key = WorldRegion.lowlands.documentKey
            _ = try await files.region(key, of: Self.player) { await server.answer() }
            try Data("{}".utf8).write(to: try #require(kept(in: folder).first))
            #expect(try await files.region(key, of: Self.player) { await server.answer() } == .lowlands)
            #expect(await server.asked == 2)

            // The same seed for other levels, as two servers can have it.
            let other = JourneyRegionDocumentKey(
                seed: key.seed, generatorVersion: key.generatorVersion, sha256: String(repeating: "0", count: 64))
            await #expect(throws: RegionDocumentFiles.Fault.anotherRegion) {
                try await files.region(other, of: Self.player) { await server.answer() }
            }
            #expect(try await files.region(key, of: Self.player) { await server.answer() } == .lowlands)
            #expect(await server.asked == 3, "the good copy was left alone")
        }
    }
}
