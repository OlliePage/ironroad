import Foundation
import IronroadCore
import ImageIO
import SwiftUI
import Testing
import WidgetKit
@testable import Ironroad

private final class ComplicationContextBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: WatchComplicationContext?
    init(_ value: WatchComplicationContext?) { self.value = value }
    func load() -> WatchComplicationContext? { lock.withLock { value } }
    func set(_ value: WatchComplicationContext?) { lock.withLock { self.value = value } }
}

@MainActor
@Suite("Watch complications", .serialized)
struct WatchComplicationTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func context(readings: [WatchComplicationMetric: WatchComplicationReading] = [:]) -> WatchComplicationContext {
        .init(generation: UUID(), scope: "fixture-a", serverURL: URL(string: "https://fixture.invalid")!,
            readKey: "read-fixture", readings: readings)
    }
    private func payload(level: Int = 30, wallet: KineticsWallet? = .init(balance: 12, remainderUnits: 2_000_000)) -> SkillsPayload {
        .init(skills: Skill.allCases.map { skill in
            .init(skill: skill.rawValue, displayName: skill.displayName, level: level,
                earnedXP: 500, grantedXP: 0, totalXP: 500, xpToNextLevel: 100, progress: 0.5)
        }, totalLevel: level * Skill.allCases.count, kinetics: wallet)
    }
    private func cache(_ root: URL) -> ReadSnapshotCache<SkillsPayload> { .skills(rootURL: root) }

    @Test("Power follows the shared weighted average; Kinetics is banked coins")
    func canonicalFacts() throws {
        let stats = try WatchComplicationReading.stats(payload(), at: date)
        #expect(stats[.fitness]?.value == 30)
        #expect(stats[.fitness]?.value != Int64(payload().totalLevel))
        #expect(stats[.kinetics]?.value == 12)
        #expect(stats[.kinetics]?.progress == 0.5)
        #expect(stats[.energy] == nil)
        #expect(try WatchComplicationReading.stats(payload(wallet: nil), at: date)[.kinetics] == nil)
    }

    @Test("Total level is its own complication and reads the shared headline's total")
    func totalMetric() throws {
        #expect(WatchComplicationMetric.allCases.contains(.total))
        #expect(WatchComplicationMetric.total.title == HomeHeadline.secondaryTitle)
        #expect(WatchComplicationMetric.total.kind == "uk.co.ollie.ironroad.complication.total")
        #expect(Set(WatchComplicationMetric.allCases.map(\.kind)).count == WatchComplicationMetric.allCases.count)
        #expect(WatchComplicationMetric.total.staleInterval == WatchComplicationMetric.fitness.staleInterval)
        let sample = payload(level: 30)
        let headline = HomeHeadline(levelsBySkill: Dictionary(uniqueKeysWithValues:
            HeadlineNumbers.displayStates(from: sample).map { ($0.skill, $0.level) }))
        let stats = try WatchComplicationReading.stats(sample, at: date)
        #expect(stats[.total]?.value == Int64(headline.secondaryValue))
        #expect(stats[.total]?.value == 450)
        #expect(stats[.total]?.value != stats[.fitness]?.value)
        #expect(context(readings: [.total: .init(value: 450, progress: nil, updatedAt: date)]).isValid)
        #expect(!context(readings: [.total: .init(value: 14, progress: nil, updatedAt: date)]).isValid)
        #expect(!context(readings: [.total: .init(value: 1_486, progress: nil, updatedAt: date)]).isValid)
    }

    @Test("Old Fitness and equal-mean Power snapshots stay absent when offline", arguments: [nil, 1] as [Int?])
    func legacyFitnessCache(_ version: Int?) async throws {
        var legacy = context(readings: [.fitness: .init(value: 8, progress: 8.0 / 99, updatedAt: date)])
        legacy.powerFormulaVersion = version
        let stored = try JSONDecoder().decode(WatchComplicationContext.self, from: JSONEncoder().encode(legacy))
        #expect(stored.powerFormulaVersion == version)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = WatchComplicationReader(load: { stored }, request: { _, _ in throw URLError(.notConnectedToInternet) }, cache: cache(root))
        #expect(await reader.reading(for: .fitness, at: date) == nil)
    }

    @Test("Unknown readings stay absent; Energy zero is a real value and never fetched from skills")
    func absentAndZero() async {
        let unavailable = WatchComplicationReader(load: { nil }, request: { _, _ in
            Issue.record("Unconfigured complication made a request")
            throw SkillsAPIError.transport
        })
        #expect(await unavailable.reading(for: .fitness, at: date) == nil)
        let box = ComplicationContextBox(context())
        let energy = WatchComplicationReader(load: { box.load() }, request: { _, _ in
            Issue.record("Energy must use the phone replica")
            throw SkillsAPIError.transport
        })
        #expect(await energy.reading(for: .energy, at: date) == nil)
        box.set(context(readings: [.energy: .init(value: 0, progress: 0, updatedAt: date)]))
        #expect(await energy.reading(for: .energy, at: date)?.value == 0)
    }

    @Test("Offline uses the newest successful scoped reading without changing its timestamp")
    func offlineCache() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = cache(root)
        try cache.save(payload(level: 40), at: date, scope: "fixture-a")
        let old = date.addingTimeInterval(-7_200)
        let box = ComplicationContextBox(context(readings: [.fitness: .init(value: 20, progress: 0.2, updatedAt: old)]))
        let reader = WatchComplicationReader(load: { box.load() }, request: { _, _ in throw SkillsAPIError.transport }, cache: cache)
        let reading = await reader.reading(for: .fitness, at: date.addingTimeInterval(7_200))
        #expect(reading?.value == 40)
        #expect(reading?.updatedAt == date)
        #expect(reading?.isStale(for: .fitness, at: date.addingTimeInterval(7_200)) == true)
    }

    @Test("A successful older-server read clears a previously known Kinetics value")
    func missingWalletDoesNotKeepOldBalance() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = ComplicationContextBox(context(readings: [.kinetics: .init(value: 99, progress: 0, updatedAt: date.addingTimeInterval(-60))]))
        let response = payload(wallet: nil)
        let reader = WatchComplicationReader(load: { box.load() }, request: { _, _ in response }, cache: cache(root))
        #expect(await reader.reading(for: .kinetics, at: date) == nil)
        let offline = WatchComplicationReader(load: { box.load() }, request: { _, _ in throw SkillsAPIError.transport }, cache: cache(root))
        #expect(await offline.reading(for: .kinetics, at: date.addingTimeInterval(60)) == nil)
    }

    @Test("Held responses cannot publish or cache values after a connection switch")
    func changedGeneration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = ComplicationContextBox(context())
        let next = context() // includes same scope, but a new connection generation
        let response = payload()
        let reader = WatchComplicationReader(load: { box.load() }, request: { _, _ in
            box.set(next)
            return response
        }, cache: cache(root))
        #expect(await reader.reading(for: .fitness, at: date) == nil)
        #expect(try cache(root).load(scope: "fixture-a") == nil)
    }

    @Test("Invalid server values preserve the last good timestamp and never become a widget value")
    func invalidPayload() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = WatchComplicationReading(value: 7, progress: 0, updatedAt: date.addingTimeInterval(-500))
        let box = ComplicationContextBox(context(readings: [.kinetics: old]))
        let invalid = payload(wallet: .init(balance: -1, remainderUnits: 0))
        let reader = WatchComplicationReader(load: { box.load() }, request: { _, _ in invalid }, cache: cache(root))
        #expect(await reader.reading(for: .kinetics, at: date) == old)
    }

    @Test("Complication links recognise only the exact read-only routes")
    func links() {
        for metric in WatchComplicationMetric.allCases {
            #expect(WatchComplicationMetric.from(url: metric.url) == metric)
        }
        for link in ["https://complication/energy", "ironroad://other/energy", "ironroad://complication/energy/extra",
                     "ironroad://complication/fitness?world=dev", "ironroad://complication/reset"] {
            #expect(WatchComplicationMetric.from(url: URL(string: link)!) == nil)
        }
    }

    @Test("Shared context rejects unsupported schemas and invalid display facts")
    func contextValidation() {
        #expect(context().isValid)
        var future = context(); future.schemaVersion = WatchComplicationContext.currentSchemaVersion + 1
        #expect(!future.isValid)
        #expect(!context(readings: [.energy: .init(value: 101, progress: 1, updatedAt: date)]).isValid)
        #expect(!context(readings: [.fitness: .init(value: 0, progress: 0, updatedAt: date)]).isValid)
        #expect(!context(readings: [.kinetics: .init(value: 3, progress: .nan, updatedAt: date)]).isValid)
    }

    @Test("Publishing does not turn seed levels or uninitialised Energy into real readings")
    func publisherSeedsAndClear() throws {
        let suite = "complication-fixture-" + UUID().uuidString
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
        let skills = SkillGridViewModel(settings: settings, cache: cache(root))
        var saved: WatchComplicationContext?
        let publisher = WatchComplicationPublisher(settings: settings, skills: skills,
            save: { saved = $0; return true }, reload: { _ in })
        #expect(saved?.readings.isEmpty == true)
        let bytes = try JSONEncoder().encode(#require(saved))
        #expect(!String(decoding: bytes, as: UTF8.self).contains("private-notification-write"))
        _ = settings.applyTransferredContext(.init(configuration: .init(serverURL: "", readKey: "",
            notificationWriteKey: "", connectivityGeneration: 2), snapshot: .initial()))
        publisher.synchronize()
        #expect(saved == nil)
        withExtendedLifetime(publisher) {}
    }

    @Test("Complication artwork passes only small, nonempty bitmaps to WidgetKit")
    func boundedArtwork() throws {
        for metric in WatchComplicationMetric.allCases {
            for monochrome in [false, true] {
                let image = try #require(WatchComplicationArtwork.image(for: metric, monochrome: monochrome))
                #expect(image.width <= 56 && image.height <= 56)
                let data = try #require(image.dataProvider?.data)
                let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
                #expect(Set(bytes).count > 20)
            }
        }
    }

    @Test("Tinted coins carry their denomination in alpha rather than an opaque disc")
    func tintedCoinEngraving() throws {
        func alpha(_ value: String) throws -> [UInt8] {
            let image = try #require(WatchComplicationCoin.image(value: value, tinted: true))
            #expect(image.width == 88 && image.height == 88)
            let data = try #require(image.dataProvider?.data)
            let bytes = try #require(CFDataGetBytePtr(data))
            return stride(from: 3, to: CFDataGetLength(data), by: 4).map { bytes[$0] }
        }
        let eight = try alpha("8"), nine = try alpha("9")
        #expect(eight != nine)
        #expect(Set(eight).count > 20)
        // More than half the token stays transparent or faint, including
        // the negative space that separates the minting from the value.
        #expect(eight.filter { $0 < 64 }.count > eight.count / 2)
    }

    @Test("A changed reading changes visible pixels in colour, tinted and Always On faces")
    func valuesRemainVisible() throws {
        for mode in [WidgetRenderingMode.fullColor, .accented] {
            for dimmed in [false, true] {
                for metric in WatchComplicationMetric.allCases {
                    func pixels(_ value: Int64?) throws -> Data {
                        let reading = value.map { WatchComplicationReading(value: $0, progress: 0.5, updatedAt: date) }
                        let content = WatchComplicationView(metric: metric, reading: reading, date: date, family: .accessoryCircular)
                            .frame(width: 40, height: 40).background(.black).foregroundStyle(.white)
                            .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
                            .environment(\.isLuminanceReduced, dimmed)
                        let renderer = ImageRenderer(content: content)
                        renderer.scale = 2
                        let image = try #require(renderer.cgImage)
                        let data = try #require(image.dataProvider?.data)
                        let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
                        // Compare visible light on the face, not alpha changes
                        // in dark glyphs that disappear against its background.
                        return Data(bytes.enumerated().compactMap { index, channel in
                            index % 4 == 3 ? nil : UInt8(channel > 64 ? 255 : 0)
                        })
                    }
                    #expect(try pixels(8) != pixels(9), "\(metric), \(mode), Always On \(dimmed)")
                    #expect(try pixels(0) != pixels(nil), "A real zero must not disappear into unavailable")
                }
            }
        }
    }

    @Test("Render shipping complication content in colour and accented modes")
    func renderComplications() throws {
        for (modeName, mode) in [("colour", WidgetRenderingMode.fullColor), ("accented", .accented)] {
            for state in ["current", "older", "unavailable", "large-balance"] {
                let now = Date()
                let content = VStack(alignment: .leading, spacing: 12) {
                    ForEach(WatchComplicationMetric.allCases, id: \.self) { metric in
                        let value: Int64 = metric == .fitness ? 24 : metric == .total ? 412 : metric == .energy ? 83 : state == "large-balance" ? 1_234_567 : 12
                        let reading: WatchComplicationReading? = state == "unavailable" ? nil : .init(
                            value: value, progress: 0.65,
                            updatedAt: now.addingTimeInterval(state == "older" ? -86_400 : -300))
                        HStack(spacing: 12) {
                            WatchComplicationView(metric: metric, reading: reading, date: now, family: .accessoryCircular)
                                .frame(width: 52, height: 52)
                            WatchComplicationView(metric: metric, reading: reading, date: now, family: .accessoryRectangular)
                                .frame(width: 162, height: 64)
                        }
                        WatchComplicationView(metric: metric, reading: reading, date: now, family: .accessoryInline)
                            .frame(width: 226, height: 22, alignment: .leading)
                    }
                }.padding(12).background(.black).foregroundStyle(.white)
                    .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                let data = try #require(image.dataProvider?.data)
                let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
                #expect(Set(bytes).count > 20)
                let root = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
                let output = root.appendingPathComponent("complications-\(modeName)-\(state).png")
                let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(destination, image, nil)
                #expect(CGImageDestinationFinalize(destination))
            }
        }
    }

    @Test("Export individual tokens at small face sizes with honest unavailable and large balances")
    func renderFaceTokens() throws {
        let root = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        for (name, mode, dimmed) in [("colour", WidgetRenderingMode.fullColor, false),
                                    ("tinted", .accented, false), ("always-on", .accented, true)] {
            for size in [34, 40, 44] {
                for metric in WatchComplicationMetric.allCases {
                    let examples: [(String, Int64?)] = metric == .kinetics
                        ? [("current", 8), ("zero", 0), ("large", 1_234_567), ("unavailable", nil)]
                        : [("current", metric == .fitness ? 24 : metric == .total ? 412 : 83)]
                    for (state, value) in examples {
                        let reading = value.map { WatchComplicationReading(value: $0, progress: 0.65, updatedAt: date) }
                        let content = WatchComplicationView(metric: metric, reading: reading, date: date, family: .accessoryCircular)
                            .frame(width: CGFloat(size), height: CGFloat(size)).background(.black).foregroundStyle(.white)
                            .environment(\.colorScheme, .dark).environment(\.widgetRenderingMode, mode)
                            .environment(\.isLuminanceReduced, dimmed)
                        let renderer = ImageRenderer(content: content)
                        renderer.scale = 2
                        let image = try #require(renderer.cgImage)
                        let output = root.appendingPathComponent("token-\(name)-\(metric.rawValue)-\(state)-\(size).png")
                        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
                        CGImageDestinationAddImage(destination, image, nil)
                        #expect(CGImageDestinationFinalize(destination))
                    }
                }
            }
        }
    }
}
