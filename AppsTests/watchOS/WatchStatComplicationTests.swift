import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private final class StatContextBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: WatchComplicationContext?
    init(_ value: WatchComplicationContext?) { self.value = value }
    func load() -> WatchComplicationContext? { lock.withLock { value } }
    func set(_ value: WatchComplicationContext?) { lock.withLock { self.value = value } }
}

@Suite("Watch stat complication data")
struct WatchStatComplicationTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private func context(character: WatchCharacterPayload? = nil) -> WatchComplicationContext {
        .init(generation: UUID(), scope: "fixture-a", serverURL: URL(string: "https://fixture.invalid")!,
              readKey: "fixture-read", readings: [:], character: character)
    }

    @Test("watchOS 26 offers every stat in its own picker; older versions keep the presets they had")
    func galleryChoices() {
        for version in [26, 27] {
            #expect(WatchSkillComplicationChoice.galleryRecommendationChoices(watchOSMajorVersion: version).isEmpty)
        }
        // Face editors have shown only the first fifteen presets, so nothing
        // may push an existing one down the list.
        for version in [11, 25] {
            #expect(WatchSkillComplicationChoice.galleryRecommendationChoices(watchOSMajorVersion: version)
                == [.totalLevel, .lowestSkill] + Skill.allCases.compactMap { WatchSkillComplicationChoice(rawValue: $0.rawValue) }
                    + [.hitpoints])
        }
    }

    @Test("Schema 1 and 2 snapshots without character data remain readable")
    func olderSchemas() throws {
        for version in [1, 2] {
            var legacy = context()
            legacy.schemaVersion = version
            let decoded = try JSONDecoder().decode(WatchComplicationContext.self, from: JSONEncoder().encode(legacy))
            #expect(decoded.isValid)
            #expect(decoded.character == nil)
            #expect(decoded.storedStatReading(for: .hitpoints) == nil)
        }
        #expect(WatchComplicationContext.currentSchemaVersion == 3)
    }

    @Test("HP preserves zero, maximum, server sample time and unknown current HP")
    func hitpoints() throws {
        let damaged = context(character: .init(currentHitPoints: 40, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        let reading = try #require(damaged.storedStatReading(for: .hitpoints))
        #expect(reading.value == 40)
        #expect(reading.progress == 0.5)
        #expect(reading.updatedAt == date)
        #expect(!reading.isStale(at: date.addingTimeInterval(3_599)))
        #expect(reading.isStale(at: date.addingTimeInterval(3_600)))
        let zero = context(character: .init(currentHitPoints: 0, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        #expect(zero.storedStatReading(for: .hitpoints)?.value == 0)
        let unresolved = context(character: .init(currentHitPoints: nil, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        #expect(unresolved.isValid)
        #expect(unresolved.storedStatReading(for: .hitpoints) == nil)
        let roundTrip = try JSONDecoder().decode(WatchComplicationContext.self, from: JSONEncoder().encode(damaged))
        #expect(roundTrip.character == damaged.character)
    }

    @Test("Invalid HP cannot poison the shared item")
    func invalidCharacter() {
        for payload in [
            WatchCharacterPayload(currentHitPoints: 81, maximumHitPoints: 80, combatLevel: 20, sampledAt: date),
            .init(currentHitPoints: -1, maximumHitPoints: 80, combatLevel: 20, sampledAt: date),
            .init(currentHitPoints: 0, maximumHitPoints: 0, combatLevel: 20, sampledAt: date),
            .init(currentHitPoints: 40, maximumHitPoints: 80, combatLevel: 0, sampledAt: date),
            .init(currentHitPoints: 40, maximumHitPoints: 80, combatLevel: 20, sampledAt: Date(timeIntervalSince1970: .nan))
        ] { #expect(!context(character: payload).isValid) }
    }

    @Test("Configurable resource readings reuse fixed readers and Energy keeps its six-hour clock")
    func resourceReaders() async throws {
        var stored = context(character: .init(currentHitPoints: 25, maximumHitPoints: 100, combatLevel: 20, sampledAt: date))
        stored.readings = [.fitness: .init(value: 30, progress: 0.3, updatedAt: date),
            .energy: .init(value: -10, progress: 0, updatedAt: date),
            .kinetics: .init(value: 8, progress: 0.4, updatedAt: date)]
        let snapshot = stored
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let reader = WatchComplicationReader(load: { snapshot }, request: { _, _ in throw URLError(.notConnectedToInternet) },
            cache: .skills(rootURL: root), characterRequest: { _, _ in throw URLError(.notConnectedToInternet) },
            characterCache: .character(rootURL: root))
        for (choice, metric) in [(WatchSkillComplicationChoice.power, WatchComplicationMetric.fitness),
                                 (.energy, .energy), (.kinetics, .kinetics)] {
            let generic = try #require(await reader.statReading(for: choice, at: date))
            let fixed = try #require(await reader.reading(for: metric, at: date))
            #expect(generic.value == fixed.value)
            #expect(generic.progress == fixed.progress)
            #expect(generic.updatedAt == fixed.updatedAt)
        }
        let energy = try #require(await reader.statReading(for: .energy, at: date))
        #expect(!energy.isStale(at: date.addingTimeInterval(3_600)))
        #expect(energy.isStale(at: date.addingTimeInterval(21_600)))
        #expect(await reader.statReading(for: .hitpoints, at: date)?.value == 25)
        var obsolete = stored
        obsolete.powerFormulaVersion = nil
        #expect(obsolete.storedStatReading(for: .power) == nil)
    }

    @Test("Energy never asks the server, Hitpoints never asks for skills, and missing data never becomes a number")
    func noUnrelatedReads() async {
        let stored = context()
        let reader = WatchComplicationReader(load: { stored }, request: { _, _ in
            Issue.record("A stat that skills cannot answer asked for them")
            throw SkillsAPIError.transport
        }, characterRequest: { _, _ in throw SkillsAPIError.transport },
            characterCache: .character(rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
        #expect(await reader.statReading(for: .hitpoints, at: date) == nil)
        #expect(await reader.statReading(for: .energy, at: date) == nil)
        let unconfigured = WatchComplicationReader(load: { nil })
        #expect(await unconfigured.statReading(for: .power, at: date) == nil)
        #expect(await unconfigured.statReading(for: .hitpoints, at: date) == nil)
    }

    private func reader(_ stored: WatchComplicationContext, root: URL,
                        character: @escaping @Sendable () throws -> WatchCharacterPayload) -> WatchComplicationReader {
        .init(load: { stored }, request: { _, _ in throw SkillsAPIError.transport }, cache: .skills(rootURL: root),
              characterRequest: { url, key in
                  #expect(url == stored.serverURL)
                  #expect(key == stored.readKey)
                  return try character()
              }, characterCache: .character(rootURL: root))
    }

    @Test("Hitpoints refreshes itself while the Watch app is closed, and keeps that number offline")
    func hitpointsReadsItsOwnNumber() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // The app last published two hours ago: that number alone would be old.
        let stored = context(character: .init(currentHitPoints: 80, maximumHitPoints: 80, combatLevel: 20,
                                              sampledAt: date.addingTimeInterval(-7_200)))
        let sampled = date.addingTimeInterval(-1)
        let online = reader(stored, root: root) {
            .init(currentHitPoints: 88, maximumHitPoints: 88, combatLevel: 21, sampledAt: sampled)
        }
        let fresh = try #require(await online.statReading(for: .hitpoints, at: date))
        #expect(fresh.value == 88)
        #expect(fresh.progress == 1)
        #expect(fresh.updatedAt == sampled)
        #expect(!fresh.isStale(at: date))

        let offline = reader(stored, root: root) { throw SkillsAPIError.transport }
        let later = date.addingTimeInterval(3_600)
        let kept = try #require(await offline.statReading(for: .hitpoints, at: later))
        #expect(kept.value == 88)
        #expect(kept.updatedAt == sampled)
        #expect(kept.isStale(at: later))
        // Another connection never sees it.
        let other = WatchComplicationContext(generation: UUID(), scope: "fixture-b", serverURL: stored.serverURL,
                                             readKey: stored.readKey, readings: [:])
        #expect(await reader(other, root: root) { throw SkillsAPIError.transport }.statReading(for: .hitpoints, at: later) == nil)
    }

    @Test("A number the app published later beats an older one the face kept")
    func newerPublishedHitpointsWins() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try ReadSnapshotCache<WatchCharacterPayload>.character(rootURL: root).save(
            .init(currentHitPoints: 80, maximumHitPoints: 80, combatLevel: 20, sampledAt: date.addingTimeInterval(-600)),
            at: date.addingTimeInterval(-600), scope: "fixture-a")
        let stored = context(character: .init(currentHitPoints: 88, maximumHitPoints: 88, combatLevel: 21,
                                              sampledAt: date.addingTimeInterval(-60)))
        let offline = reader(stored, root: root) { throw SkillsAPIError.transport }
        #expect(await offline.statReading(for: .hitpoints, at: date)?.value == 88)
    }

    @Test("An open fight clears Hitpoints, and the older number does not come back offline")
    func openFightClearsHitpoints() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let stored = context(character: .init(currentHitPoints: 80, maximumHitPoints: 80, combatLevel: 20,
                                              sampledAt: date.addingTimeInterval(-60)))
        let now = date
        let fighting = reader(stored, root: root) {
            .init(currentHitPoints: nil, maximumHitPoints: 80, combatLevel: 20, sampledAt: now)
        }
        #expect(await fighting.statReading(for: .hitpoints, at: date) == nil)
        let offline = reader(stored, root: root) { throw SkillsAPIError.transport }
        #expect(await offline.statReading(for: .hitpoints, at: date.addingTimeInterval(60)) == nil)
    }

    @Test("An impossible answer is ignored and never kept")
    func impossibleHitpoints() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let stored = context(character: .init(currentHitPoints: 80, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        let now = date
        let broken = reader(stored, root: root) {
            .init(currentHitPoints: 81, maximumHitPoints: 80, combatLevel: 20, sampledAt: now)
        }
        #expect(await broken.statReading(for: .hitpoints, at: date)?.value == 80)
        #expect(try ReadSnapshotCache<WatchCharacterPayload>.character(rootURL: root).load(scope: stored.scope) == nil)
    }

    @Test("A response held across an account switch is discarded, for skills and Hitpoints alike")
    func accountSwitchDiscardsHeldResponse() async throws {
        let old = context(character: .init(currentHitPoints: 30, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        let next = WatchComplicationContext(generation: UUID(), scope: "fixture-b",
            serverURL: URL(string: "https://other.invalid")!, readKey: "other-read", readings: [:])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 30,
                  earnedXP: 500, grantedXP: 0, totalXP: 500, xpToNextLevel: 100, progress: 0.5)
        }, totalLevel: 450)
        let now = date
        for choice in [WatchSkillComplicationChoice.power, .hitpoints] {
            let box = StatContextBox(old)
            let reader = WatchComplicationReader(load: { box.load() }, request: { _, _ in
                box.set(next)
                return payload
            }, cache: .skills(rootURL: root), characterRequest: { _, _ in
                box.set(next)
                return .init(currentHitPoints: 80, maximumHitPoints: 80, combatLevel: 20, sampledAt: now)
            }, characterCache: .character(rootURL: root))
            #expect(await reader.statReading(for: choice, at: date) == nil)
        }
        #expect(try ReadSnapshotCache<SkillsPayload>.skills(rootURL: root).load(scope: old.scope) == nil)
        #expect(try ReadSnapshotCache<WatchCharacterPayload>.character(rootURL: root).load(scope: old.scope) == nil)
    }

    @Test("Configurable Power uses the fresh canonical headline rather than the total or stored value")
    func freshCanonicalPower() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { ($0.element, $0.offset + 5) })
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: levels[$0]!,
                  earnedXP: 500, grantedXP: 0, totalXP: 500, xpToNextLevel: 100, progress: 0.5)
        }, totalLevel: levels.values.reduce(0, +))
        var stored = context()
        stored.readings[.fitness] = .init(value: 99, progress: 1, updatedAt: date.addingTimeInterval(-7_200))
        let snapshot = stored
        let reader = WatchComplicationReader(load: { snapshot }, request: { _, _ in payload }, cache: .skills(rootURL: root))
        let reading = try #require(await reader.statReading(for: .power, at: date))
        #expect(reading.value == Int64(HomeHeadline(levelsBySkill: levels).primaryValue))
        #expect(reading.value != Int64(payload.totalLevel))
        #expect(reading.value != 99)
        #expect(reading.updatedAt == date)
    }

    @Test("Skill-only snapshots never fabricate a resource reading from the lowest skill")
    func resourceChoicesNeedTheirOwnSource() {
        let levels = WatchSkillLevels(levels: Skill.allCases.map { .init(skill: $0, level: 20, progress: 0.5) }, updatedAt: date)
        for choice in [WatchSkillComplicationChoice.power, .energy, .kinetics, .hitpoints] {
            #expect(levels.reading(for: choice) == nil)
        }
    }

    @Test("All resource stats append choices without changing any placed face identifier")
    func resourceChoicesPreserveExistingIdentifiers() {
        let previous = ["totalLevel", "lowestSkill", "chest", "back", "shoulders", "biceps", "triceps",
            "forearms", "quads", "hamstrings", "glutes", "calves", "core", "endurance", "conditioning",
            "flexibility", "prayer"]
        #expect(WatchSkillComplicationChoice.allCases.map(\.rawValue) == previous + ["power", "energy", "kinetics", "hitpoints"])
        #expect(WatchSkillComplicationChoice.kind == "uk.co.ollie.ironroad.complication.skills")
        #expect(WatchComplicationMetric.allCases.map(\.rawValue) == ["fitness", "energy", "kinetics"])
    }
}
