import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Scoped read snapshots")
struct ReadSnapshotCacheTests {
    @Test("Skill caches keep totals while removing fresh, stale and future warning snapshots")
    func forecastIsNeverRestoredFromCache() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ReadSnapshotCache<SkillsPayload>.skills(rootURL: directory)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        for generatedAt in [at, at.addingTimeInterval(-301), at.addingTimeInterval(30)] {
            let payload = liveSkillForecastFixture(at: generatedAt)
            try cache.save(payload, at: at, scope: "a")
            let restored = try #require(try cache.load(scope: "a"))
            #expect(restored.value.skills == payload.skills && restored.value.totalLevel == payload.totalLevel)
            #expect(restored.value.decayForecast == nil)
            let persisted = try JSONDecoder().decode(CachedReadSnapshot<SkillsPayload>.self,
                from: Data(contentsOf: cache.fileURL(scope: "a")))
            #expect(persisted.value.decayForecast == nil)
            // A pre-existing cache containing a forecast is also stripped on load.
            try JSONEncoder().encode(CachedReadSnapshot(schemaVersion: 1, scope: "a", savedAt: at, value: payload))
                .write(to: cache.fileURL(scope: "a"))
            #expect(try cache.load(scope: "a")?.value.decayForecast == nil)
            #expect(try cache.load(scope: "a")?.value.skills == payload.skills)
        }
    }

    @Test("Read snapshots reconstruct and isolate both payload kinds and read scopes")
    func reconstructionAndIsolation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let skills = ReadSnapshotCache<SkillsPayload>.skills(rootURL: directory)
        let history = ReadSnapshotCache<WorkoutListPayload>.history(rootURL: directory)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let payload = SkillsPayload(skills: [], totalLevel: 15)
        #expect(try skills.load(scope: "scope-a") == nil)
        try skills.save(payload, at: date, scope: "scope-a")
        try history.save(.init(workouts: []), at: date, scope: "scope-a")
        let restored = try ReadSnapshotCache<SkillsPayload>.skills(rootURL: directory).load(scope: "scope-a")
        #expect(restored?.value == payload)
        #expect(restored?.savedAt == date)
        #expect(try skills.load(scope: "scope-b") == nil)
        #expect(skills.fileURL(scope: "scope-a") != history.fileURL(scope: "scope-a"))
        #expect(!skills.fileURL(scope: "scope-a").lastPathComponent.contains("scope-a"))
    }

    @Test("Corrupt, future, wrong-scope and invalid payload documents are not displayed")
    func invalidDocumentsAreRejectedAndCanBeReplaced() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ReadSnapshotCache<SkillsPayload>.skills(rootURL: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let seed = SkillsPayload(skills: [], totalLevel: 15)
        let invalid = SkillPayload(skill: "chest", displayName: "Chest", level: 100,
            earnedXP: 1, grantedXP: 0, totalXP: 1, xpToNextLevel: nil, progress: 2)
        let invalidRecords = [
            Data("broken".utf8),
            try JSONEncoder().encode(CachedReadSnapshot(schemaVersion: 2, scope: "a", savedAt: date, value: seed)),
            try JSONEncoder().encode(CachedReadSnapshot(schemaVersion: 1, scope: "b", savedAt: date, value: seed)),
            try JSONEncoder().encode(CachedReadSnapshot(schemaVersion: 1, scope: "a", savedAt: date,
                value: SkillsPayload(skills: [invalid], totalLevel: 114))),
            // A purse whose whole Kinetics and thousandths disagree.
            try JSONEncoder().encode(CachedReadSnapshot(schemaVersion: 1, scope: "a", savedAt: date,
                value: SkillsPayload(skills: [], totalLevel: 15, kinetics: KineticsWallet(balance: 2, remainderUnits: 0, thousandths: 5_250))))
        ]
        for data in invalidRecords {
            try data.write(to: cache.fileURL(scope: "a"))
            #expect(throws: ReadSnapshotCacheError.self) { try cache.load(scope: "a") }
            #expect(try Data(contentsOf: cache.fileURL(scope: "a")) == data)
        }
        try cache.save(seed, at: date, scope: "a")
        #expect(try cache.load(scope: "a")?.value == seed)
    }

    @Test("Unconfigured scope and unavailable storage cannot claim an offline save")
    func unavailableStorageAndIdentityFail() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("a file, not a directory".utf8).write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        let cache = ReadSnapshotCache<SkillsPayload>.skills(rootURL: path)
        #expect(throws: ReadSnapshotCacheError.self) {
            try cache.save(.init(skills: [], totalLevel: 15), at: Date(), scope: "a")
        }
        #expect(throws: ReadSnapshotCacheError.self) {
            try cache.save(.init(skills: [], totalLevel: 15), at: Date(), scope: "unconfigured")
        }
    }
}
