import Foundation
import IronroadCore
import ImageIO
import SwiftUI
import Testing
import UIKit
import WidgetKit
@testable import Ironroad

private final class SkillContextBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: WatchComplicationContext?
    init(_ value: WatchComplicationContext?) { self.value = value }
    func load() -> WatchComplicationContext? { lock.withLock { value } }
    func set(_ value: WatchComplicationContext?) { lock.withLock { self.value = value } }
}

@MainActor
@Suite("Watch skill complication", .serialized)
struct WatchSkillComplicationTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// Distinct levels so a wrong skill, a sum mistaken for Power or a lowest
    /// taken from the peak rather than the decayed level all show up.
    private let profile: [Skill: Int] = [.chest: 33, .back: 45, .shoulders: 28,
        .biceps: 20, .triceps: 24, .forearms: 21, .quads: 25,
        .hamstrings: 26, .glutes: 34, .calves: 4, .core: 12,
        .endurance: 6, .conditioning: 10, .flexibility: 5, .prayer: 7]

    private func payload(_ levels: [Skill: Int], decayedPeak: [Skill: Int] = [:]) -> SkillsPayload {
        .init(skills: Skill.allCases.map { skill in
            let level = levels[skill] ?? 1
            return .init(skill: skill.rawValue, displayName: skill.displayName, level: level,
                earnedXP: 500, grantedXP: 0, totalXP: 500, xpToNextLevel: 100,
                progress: Double(Skill.allCases.firstIndex(of: skill)!) / 20,
                decayed: decayedPeak[skill] == nil ? 0 : 900, peakLevel: decayedPeak[skill])
        }, totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levels))
    }

    private func context(skillLevels: WatchSkillLevels? = nil) -> WatchComplicationContext {
        .init(generation: UUID(), scope: "fixture-a", serverURL: URL(string: "https://fixture.invalid")!,
              readKey: "read-fixture", readings: [:], skillLevels: skillLevels)
    }

    private func cache(_ root: URL) -> ReadSnapshotCache<SkillsPayload> { .skills(rootURL: root) }

    @Test("Every skill has exactly one choice, beside total level and lowest skill")
    func choicesCoverEverySkill() {
        let skills = WatchSkillComplicationChoice.allCases.compactMap(\.skill)
        #expect(skills == Skill.allCases)
        #expect(WatchSkillComplicationChoice.allCases.filter { $0.skill == nil } == [.totalLevel, .lowestSkill, .power, .energy, .kinetics, .hitpoints])
        // Raw values are what each watch face stores for its slot.
        #expect(WatchSkillComplicationChoice.totalLevel.rawValue == "totalLevel")
        #expect(WatchSkillComplicationChoice.lowestSkill.rawValue == "lowestSkill")
        for skill in Skill.allCases {
            #expect(WatchSkillComplicationChoice(rawValue: skill.rawValue)?.skill == skill)
            #expect(WatchSkillComplicationChoice(rawValue: skill.rawValue)?.title == skill.displayName)
        }
    }

    /// The Watch app hosts these tests and embeds the real extension.
    private func complicationExtension() throws -> Bundle {
        let url = try #require(Bundle.main.builtInPlugInsURL?.appendingPathComponent("IronroadComplications.appex"))
        return try #require(Bundle(url: url))
    }

    @Test("A placed watch face's stored identifiers never change")
    func storedIdentifiers() throws {
        // A face stores the widget kind, the intent and parameter identifiers
        // and the choice's raw value. Renaming any of them silently empties
        // every slot that already uses it.
        #expect(WatchComplicationMetric.allCases.map(\.kind) == ["uk.co.ollie.ironroad.complication.fitness",
            "uk.co.ollie.ironroad.complication.energy", "uk.co.ollie.ironroad.complication.kinetics"])
        #expect(WatchSkillComplicationChoice.kind == "uk.co.ollie.ironroad.complication.skills")
        let rawValues = ["totalLevel", "lowestSkill", "chest", "back", "shoulders", "biceps", "triceps",
            "forearms", "quads", "hamstrings", "glutes", "calves", "core", "endurance", "conditioning",
            "flexibility", "prayer", "power", "energy", "kinetics", "hitpoints"]
        #expect(WatchSkillComplicationChoice.allCases.map(\.rawValue) == rawValues)

        // The intent itself is compiled only into the extension, so read the
        // App Intents metadata Xcode extracted into the built product.
        let url = try complicationExtension().bundleURL.appendingPathComponent("Metadata.appintents/extract.actionsdata")
        let metadata = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let actions = try #require(metadata["actions"] as? [String: [String: Any]])
        let intent = try #require(actions["IronroadSkillComplicationIntent"])
        #expect(intent["identifier"] as? String == "IronroadSkillComplicationIntent")
        let parameters = try #require(intent["parameters"] as? [[String: Any]])
        #expect(parameters.compactMap { $0["name"] as? String } == ["choice"])
        let enums = try #require(metadata["enums"] as? [[String: Any]])
        let choice = try #require(enums.first { $0["identifier"] as? String == "WatchSkillComplicationChoice" })
        let cases = try #require(choice["cases"] as? [[String: Any]])
        #expect(cases.compactMap { $0["identifier"] as? String } == rawValues)
    }

    @Test("The built complication extension carries its own copy of every piece of art")
    func extensionBundlesArt() throws {
        // The app host bundles Apps/Shared as well, so art lookups in the other
        // tests would pass even if the extension lost its catalogues.
        let bundle = try complicationExtension()
        let assets = Skill.allCases.map(\.assetName) + [WatchSkillComplicationChoice.totalLevelAsset]
            + [WatchSkillComplicationChoice.hitpointsAsset] + WatchComplicationMetric.allCases.map(\.asset)
        for asset in assets {
            #expect(UIImage(named: asset, in: bundle, with: nil) != nil, "\(asset)")
        }
    }

    @Test("A chosen skill shows its own level even when another skill is lower")
    func chosenSkill() throws {
        let levels = try WatchSkillLevels(payload: payload(profile), at: date)
        for choice in WatchSkillComplicationChoice.allCases {
            guard let skill = choice.skill else { continue }
            let reading = try #require(levels.reading(for: choice))
            #expect(reading.skill == skill)
            #expect(reading.value == Int64(profile[skill]!))
            #expect(reading.progress == Double(Skill.allCases.firstIndex(of: skill)!) / 20)
            #expect(reading.updatedAt == date)
        }
    }

    @Test("Total level is the shared sum of every skill, not Power")
    func totalLevel() throws {
        let reading = try #require(WatchSkillLevels(payload: payload(profile), at: date).reading(for: .totalLevel))
        #expect(reading.value == Int64(HeadlineNumbers.totalLevel(levelsBySkill: profile)))
        #expect(reading.value == 300)
        #expect(reading.value != Int64(HeadlineNumbers.powerLevel(levelsBySkill: profile)))
        #expect(reading.skill == nil)
        #expect(reading.progress == nil)
    }

    @Test("Lowest skill follows the current decayed level and names the skill it shows")
    func lowestSkill() throws {
        let lowest = try #require(WatchSkillLevels(payload: payload(profile), at: date).reading(for: .lowestSkill))
        #expect(lowest.skill == .calves)
        #expect(lowest.value == 4)
        var trained = profile
        trained[.calves] = 30
        let next = try #require(WatchSkillLevels(payload: payload(trained), at: date).reading(for: .lowestSkill))
        #expect(next.skill == .flexibility)
        #expect(next.value == 5)
        // Prayer's peak is 40 but decay has brought it to 3: the current level counts.
        var decayed = trained
        decayed[.prayer] = 3
        let afterDecay = try WatchSkillLevels(payload: payload(decayed, decayedPeak: [.prayer: 40]), at: date)
        #expect(afterDecay.reading(for: .lowestSkill)?.skill == .prayer)
        #expect(afterDecay.reading(for: .lowestSkill)?.value == 3)
    }

    @Test("A schema 1 snapshot from before the update still decodes and stays valid")
    func schemaOneSnapshot() throws {
        var legacy = context()
        legacy.schemaVersion = 1
        legacy.readings = [.kinetics: .init(value: 12, progress: 0.5, updatedAt: date)]
        let bytes = try JSONEncoder().encode(legacy)
        let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(object["skillLevels"] == nil)
        #expect(object["schemaVersion"] as? Int == 1)
        let stored = try JSONDecoder().decode(WatchComplicationContext.self, from: bytes)
        #expect(stored.isValid)
        #expect(stored.skillLevels == nil)
        #expect(stored.readings[.kinetics]?.value == 12)
        #expect(context().schemaVersion == WatchComplicationContext.currentSchemaVersion)
        #expect(WatchComplicationContext.currentSchemaVersion == 3)
        var future = context()
        future.schemaVersion = WatchComplicationContext.currentSchemaVersion + 1
        #expect(!future.isValid)
    }

    @Test("Skill levels round-trip through the shared item and invalid levels are refused")
    func skillLevelValidation() throws {
        let levels = try WatchSkillLevels(payload: payload(profile), at: date)
        let stored = try JSONDecoder().decode(WatchComplicationContext.self,
            from: JSONEncoder().encode(context(skillLevels: levels)))
        #expect(stored.isValid)
        #expect(stored.skillLevels == levels)
        func altered(_ change: (inout [WatchSkillLevels.Level]) -> Void) -> WatchComplicationContext {
            var entries = levels.levels
            change(&entries)
            return context(skillLevels: .init(levels: entries, updatedAt: date))
        }
        #expect(!altered { $0.removeLast() }.isValid)
        #expect(!altered { $0.swapAt(0, 1) }.isValid)
        #expect(!altered { $0[3] = .init(skill: $0[3].skill, level: 0, progress: 0) }.isValid)
        #expect(!altered { $0[3] = .init(skill: $0[3].skill, level: 100, progress: 0) }.isValid)
        #expect(!altered { $0[3] = .init(skill: $0[3].skill, level: 3, progress: .nan) }.isValid)
        #expect(altered { $0[3] = .init(skill: $0[3].skill, level: 99, progress: 1) }.isValid)
    }

    @Test("Offline shows the stored levels; a newer scoped cache replaces them")
    func offlineFallback() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = date.addingTimeInterval(-7_200)
        let stored = try WatchSkillLevels(payload: payload(profile), at: old)
        let box = SkillContextBox(context(skillLevels: stored))
        let offline = WatchComplicationReader(load: { box.load() },
            request: { _, _ in throw SkillsAPIError.transport }, cache: cache(root))
        #expect(await offline.skillLevels(at: date) == stored)

        var trained = profile
        trained[.calves] = 30
        try cache(root).save(payload(trained), at: date.addingTimeInterval(-60), scope: "fixture-a")
        let cached = await offline.skillLevels(at: date)
        #expect(cached?.updatedAt == date.addingTimeInterval(-60))
        #expect(cached?.reading(for: .calves)?.value == 30)
        #expect(cached?.reading(for: .lowestSkill)?.skill == .flexibility)
        #expect(cached?.reading(for: .lowestSkill)?.isStale(at: date.addingTimeInterval(3_600)) == true)
    }

    @Test("A schema 1 item offline has no skill levels rather than seed levels")
    func legacyOfflineIsUnavailable() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var legacy = context()
        legacy.schemaVersion = 1
        let stored = legacy
        let reader = WatchComplicationReader(load: { stored },
            request: { _, _ in throw URLError(.notConnectedToInternet) }, cache: cache(root))
        #expect(await reader.skillLevels(at: date) == nil)
        let unconfigured = WatchComplicationReader(load: { nil }, request: { _, _ in
            Issue.record("Unconfigured complication made a request")
            throw SkillsAPIError.transport
        })
        #expect(await unconfigured.skillLevels(at: date) == nil)
    }

    @Test("A fresh read is shown and cached; a held read cannot cross a connection change")
    func freshAndHeldReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let response = payload(profile)
        let box = SkillContextBox(context())
        let fresh = WatchComplicationReader(load: { box.load() }, request: { _, _ in response }, cache: cache(root))
        #expect(await fresh.skillLevels(at: date)?.reading(for: .totalLevel)?.value == 300)
        #expect(try cache(root).load(scope: "fixture-a")?.value.skills.count == Skill.allCases.count)

        let heldRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: heldRoot) }
        let next = context()
        let held = WatchComplicationReader(load: { box.load() }, request: { _, _ in
            box.set(next)
            return response
        }, cache: cache(heldRoot))
        #expect(await held.skillLevels(at: date) == nil)
        #expect(try cache(heldRoot).load(scope: "fixture-a") == nil)
    }

    @Test("Publishing adds loaded skill levels only, and a level change reloads the Skills complication")
    func publisherSkillLevels() async throws {
        let suite = "skill-complication-fixture-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        _ = settings.applyTransferredContext(.init(configuration: .init(serverURL: "https://fixture.invalid",
            readKey: "fixture-read", notificationWriteKey: "private-notification-write", connectivityGeneration: 1),
            snapshot: .initial()))
        final class Responses: @unchecked Sendable {
            var payload: SkillsPayload
            init(_ payload: SkillsPayload) { self.payload = payload }
        }
        let responses = Responses(payload(profile))
        let skills = SkillGridViewModel(settings: settings, cache: cache(root), now: { [date] in date },
            request: { _, _ in responses.payload })
        var saved: WatchComplicationContext?
        var reloads: [String] = []
        let publisher = WatchComplicationPublisher(settings: settings, skills: skills,
            save: { saved = $0; return true }, reload: { reloads.append($0) })
        #expect(saved?.skillLevels == nil, "Seed levels must never reach the face")
        #expect(reloads.contains(WatchSkillComplicationChoice.kind))

        // The publisher also observes the model, so it may publish during the
        // refresh; either path must leave the levels saved and reloaded.
        reloads = []
        await skills.refresh()
        publisher.synchronize(now: date)
        let published = try #require(saved?.skillLevels)
        #expect(published.updatedAt == date)
        #expect(published.reading(for: .lowestSkill)?.skill == .calves)
        #expect(published.reading(for: .chest)?.value == 33)
        #expect(reloads.contains(WatchSkillComplicationChoice.kind))
        let bytes = try JSONEncoder().encode(#require(saved))
        #expect(!String(decoding: bytes, as: UTF8.self).contains("private-notification-write"))

        var trained = profile
        trained[.calves] = 30
        responses.payload = payload(trained)
        reloads = []
        await skills.refresh()
        publisher.synchronize(now: date.addingTimeInterval(60))
        #expect(saved?.skillLevels?.reading(for: .lowestSkill)?.skill == .flexibility)
        #expect(reloads.contains(WatchSkillComplicationChoice.kind))
        withExtendedLifetime(publisher) {}
    }

    @Test("Publishing HP reloads the configurable face and unresolved fights clear the number")
    func publisherHitpointsAndUnknown() async throws {
        let suite = "complication-hp-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        _ = settings.applyTransferredContext(.init(configuration: .init(serverURL: "https://fixture.invalid",
            readKey: "fixture-read", notificationWriteKey: "private-write", connectivityGeneration: 1),
            snapshot: .initial()))
        final class Response: @unchecked Sendable {
            var value: WatchCharacterPayload
            init(_ value: WatchCharacterPayload) { self.value = value }
        }
        let response = Response(.init(currentHitPoints: 40, maximumHitPoints: 80, combatLevel: 20, sampledAt: date))
        let character = WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<WatchCharacterPayload>(kind: "character", rootURL: root,
                validate: WatchResourceValidation.character), validate: WatchResourceValidation.character,
            request: { _, _ in response.value })
        let skills = SkillGridViewModel(settings: settings, cache: cache(root))
        var saved: WatchComplicationContext?
        var reloads: [String] = []
        let publisher = WatchComplicationPublisher(settings: settings, skills: skills, character: character,
            save: { saved = $0; return true }, reload: { reloads.append($0) })
        #expect(saved?.storedStatReading(for: .hitpoints) == nil)
        reloads = []
        await character.refresh()
        publisher.synchronize(now: date)
        #expect(saved?.storedStatReading(for: .hitpoints)?.value == 40)
        #expect(reloads.contains(WatchSkillComplicationChoice.kind))
        response.value = .init(currentHitPoints: nil, maximumHitPoints: 80, combatLevel: 20, sampledAt: date)
        reloads = []
        await character.refresh()
        publisher.synchronize(now: date.addingTimeInterval(1))
        #expect(saved?.character != nil)
        #expect(saved?.storedStatReading(for: .hitpoints) == nil)
        #expect(reloads.contains(WatchSkillComplicationChoice.kind))
        withExtendedLifetime(publisher) {}
    }

    @Test("The Skills link opens Skills and no other route")
    func link() {
        #expect(WatchSkillComplicationChoice.isLink(WatchSkillComplicationChoice.url))
        #expect(WatchComplicationMetric.from(url: WatchSkillComplicationChoice.url) == nil)
        for metric in WatchComplicationMetric.allCases {
            #expect(!WatchSkillComplicationChoice.isLink(metric.url))
        }
        for link in ["https://complication/skills", "ironroad://other/skills", "ironroad://complication/skills/chest",
                     "ironroad://complication/skills?world=dev", "ironroad://complication/skills#top"] {
            #expect(!WatchSkillComplicationChoice.isLink(URL(string: link)!))
        }
    }

    @Test("A setup link opens nothing on the Watch, which is connected by the iPhone or by signing in")
    func setupLink() throws {
        let link = try #require(URL(string: "ironroad://connect?code=IRONROAD1.abc"))
        #expect(WatchComplicationMetric.from(url: link) == nil && !WatchSkillComplicationChoice.isLink(link))
    }

    @Test("Every choice's art is a small, nonempty bitmap and each skill has its own")
    func boundedArt() throws {
        var colour: [String: Data] = [:]
        let assets = Skill.allCases.map(\.assetName) + [WatchSkillComplicationChoice.totalLevelAsset,
                                                       WatchSkillComplicationChoice.hitpointsAsset]
        for asset in assets {
            for monochrome in [false, true] {
                let image = try #require(WatchComplicationArtwork.image(asset: asset, monochrome: monochrome), "\(asset)")
                #expect(image.width <= WatchComplicationArtwork.maximumPixelSize)
                #expect(image.height <= WatchComplicationArtwork.maximumPixelSize)
                let data = try #require(image.dataProvider?.data)
                let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
                #expect(Set(bytes).count > 20, "\(asset) monochrome \(monochrome)")
                if !monochrome { colour[asset] = bytes }
            }
        }
        #expect(Set(colour.values).count == assets.count)
    }

    private func pixels(_ view: some View, mode: WidgetRenderingMode, dimmed: Bool) throws -> Data {
        let content = view.frame(width: 40, height: 40).background(.black).foregroundStyle(.white)
            .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
            .environment(\.isLuminanceReduced, dimmed)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let data = try #require(image.dataProvider?.data)
        let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        return Data(bytes.enumerated().compactMap { index, channel in
            index % 4 == 3 ? nil : UInt8(channel > 64 ? 255 : 0)
        })
    }

    @Test("A changed level, or a different lowest skill, changes visible pixels on every face mode")
    func valuesRemainVisible() throws {
        func view(_ choice: WatchSkillComplicationChoice, _ skill: Skill?, _ value: Int64?) -> WatchSkillComplicationView {
            let reading = value.map { WatchSkillComplicationReading(skill: skill, value: $0, progress: 0.5, updatedAt: date) }
            return WatchSkillComplicationView(choice: choice, reading: reading, date: date, family: .accessoryCircular)
        }
        for mode in [WidgetRenderingMode.fullColor, .accented] {
            for dimmed in [false, true] {
                let label = "\(mode), Always On \(dimmed)"
                #expect(try pixels(view(.chest, .chest, 8), mode: mode, dimmed: dimmed)
                    != pixels(view(.chest, .chest, 9), mode: mode, dimmed: dimmed), "\(label)")
                #expect(try pixels(view(.totalLevel, nil, 412), mode: mode, dimmed: dimmed)
                    != pixels(view(.totalLevel, nil, 413), mode: mode, dimmed: dimmed), "\(label)")
                #expect(try pixels(view(.lowestSkill, .calves, 4), mode: mode, dimmed: dimmed)
                    != pixels(view(.lowestSkill, .chest, 4), mode: mode, dimmed: dimmed), "\(label)")
                #expect(try pixels(view(.chest, .chest, 1), mode: mode, dimmed: dimmed)
                    != pixels(view(.chest, .chest, nil), mode: mode, dimmed: dimmed), "\(label)")
            }
        }
    }

    @Test("Power, Energy and Kinetics look the same in Stats as in their own complications")
    func sharedStatsMatchTheirOwnComplication() throws {
        for (choice, metric, value) in [(WatchSkillComplicationChoice.power, WatchComplicationMetric.fitness, Int64(24)),
                                        (.energy, .energy, -10), (.kinetics, .kinetics, 12)] {
            for mode in [WidgetRenderingMode.fullColor, .accented] {
                let stats = WatchSkillComplicationView(choice: choice, reading: .init(skill: nil, value: value,
                    progress: 0.4, updatedAt: date, staleInterval: metric.staleInterval), date: date, family: .accessoryCircular)
                let own = WatchComplicationView(metric: metric, reading: .init(value: value, progress: 0.4, updatedAt: date),
                    date: date, family: .accessoryCircular)
                #expect(try pixels(stats, mode: mode, dimmed: false) == pixels(own, mode: mode, dimmed: false), "\(choice) \(mode)")
            }
        }
    }

    /// A tinted face draws the art from its alpha and its light, so an opaque
    /// black corner would show as a square. The app has a heart of the same name
    /// that does have a black backing, which it blends away: read the extension's.
    @Test("The heart has no backing square on a tinted face")
    func heartHasNoBackingSquare() throws {
        let heart = try #require(UIImage(named: WatchSkillComplicationChoice.hitpointsAsset,
                                         in: complicationExtension(), with: nil)?.cgImage)
        let side = WatchComplicationArtwork.maximumPixelSize
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let whole = CGRect(x: 0, y: 0, width: side, height: side)
        context.clear(whole)
        context.interpolationQuality = .none
        context.draw(heart, in: whole)
        let rgba = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { rgba[(y * side + x) * 4 + 3] }
        for (x, y) in [(0, 0), (side - 1, 0), (0, side - 1), (side - 1, side - 1)] {
            #expect(alpha(x, y) == 0, "corner \(x),\(y)")
        }
        #expect(alpha(side / 2, side / 2) == 255, "The heart itself is there.")
    }

    @Test("Export Skills tokens at face sizes, and every family, for inspection against black")
    func exportTokens() throws {
        let root = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent("skill-complication", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let examples: [(String, WatchSkillComplicationChoice, WatchSkillComplicationReading?)] = [
            ("power", .power, .init(skill: nil, value: 24, progress: 0.24, updatedAt: date)),
            ("hitpoints", .hitpoints, .init(skill: nil, value: 80, progress: 0.8, updatedAt: date)),
            ("energy", .energy, .init(skill: nil, value: 83, progress: 0.83, updatedAt: date, staleInterval: 21_600)),
            ("energy-debt", .energy, .init(skill: nil, value: -10, progress: 0, updatedAt: date, staleInterval: 21_600)),
            ("kinetics", .kinetics, .init(skill: nil, value: 12, progress: 0.65, updatedAt: date)),
            ("chest", .chest, .init(skill: .chest, value: 33, progress: 0.4, updatedAt: date)),
            ("prayer", .prayer, .init(skill: .prayer, value: 7, progress: 0.8, updatedAt: date)),
            ("total", .totalLevel, .init(skill: nil, value: 1_234, progress: nil, updatedAt: date)),
            ("lowest", .lowestSkill, .init(skill: .calves, value: 4, progress: 0.2, updatedAt: date)),
            ("unavailable", .lowestSkill, nil),
        ]
        func write(_ content: some View, _ name: String) throws {
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let output = root.appendingPathComponent(name)
            let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        for (modeName, mode, dimmed) in [("colour", WidgetRenderingMode.fullColor, false),
                                         ("tinted", .accented, false), ("always-on", .accented, true)] {
            for size in [34, 40, 44] {
                for (name, choice, reading) in examples {
                    try write(WatchSkillComplicationView(choice: choice, reading: reading, date: date, family: .accessoryCircular)
                        .frame(width: CGFloat(size), height: CGFloat(size)).background(.black).foregroundStyle(.white)
                        .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
                        .environment(\.isLuminanceReduced, dimmed), "token-\(modeName)-\(name)-\(size).png")
                }
            }
            let sheet = VStack(alignment: .leading, spacing: 12) {
                ForEach(examples, id: \.0) { _, choice, reading in
                    HStack(spacing: 12) {
                        WatchSkillComplicationView(choice: choice, reading: reading, date: date, family: .accessoryCircular)
                            .frame(width: 52, height: 52)
                        WatchSkillComplicationView(choice: choice, reading: reading, date: date, family: .accessoryRectangular)
                            .frame(width: 162, height: 64)
                    }
                    WatchSkillComplicationView(choice: choice, reading: reading, date: date, family: .accessoryInline)
                        .frame(width: 226, height: 22, alignment: .leading)
                }
            }.padding(12).background(.black).foregroundStyle(.white)
                .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
                .environment(\.isLuminanceReduced, dimmed)
            try write(sheet, "sheet-\(modeName).png")
        }
    }
}
