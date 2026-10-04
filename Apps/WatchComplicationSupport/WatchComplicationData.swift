import Foundation
import IronroadCore

enum WatchComplicationMetric: String, CaseIterable, Codable, Sendable {
    case fitness, total, energy, kinetics

    var kind: String { "uk.co.ollie.ironroad.complication.\(rawValue)" }
    var title: String {
        switch self {
        case .fitness: HomeHeadline.primaryShortTitle
        case .total: HomeHeadline.secondaryTitle
        case .energy: "Energy"
        case .kinetics: "Kinetics"
        }
    }
    var description: String {
        switch self {
        case .fitness: "Your Power level, derived from your trained skills."
        case .total: "Your Total level, the sum of all your skill levels."
        case .energy: "Your latest Energy balance from iPhone, out of 100."
        case .kinetics: "Your banked Kinetics and progress towards the next one."
        }
    }
    var asset: String {
        switch self {
        case .fitness: "EquipmentWeapon"
        // The Skills tab's icon, the same art the Skills complication uses for Total level.
        case .total: "NavSkills"
        case .energy: "RecoveryEnergyBoot"
        case .kinetics: "KineticCoin"
        }
    }
    var symbol: String {
        switch self {
        case .fitness: "figure.strengthtraining.traditional"
        case .total: "chart.bar.fill"
        case .energy: "shoeprints.fill"
        case .kinetics: "circle.hexagongrid.fill"
        }
    }
    var url: URL { URL(string: "ironroad://complication/\(rawValue)")! }
    var staleInterval: TimeInterval { self == .energy ? 6 * 3_600 : 3_600 }

    static func from(url: URL) -> Self? {
        guard url.scheme == "ironroad", url.host == "complication",
              url.query == nil, url.fragment == nil,
              url.pathComponents.count == 2 else { return nil }
        return Self(rawValue: url.lastPathComponent)
    }
}

struct WatchComplicationReading: Codable, Equatable, Sendable {
    let value: Int64
    let progress: Double?
    let updatedAt: Date

    func isValid(for metric: WatchComplicationMetric) -> Bool {
        guard value >= 0, updatedAt.timeIntervalSince1970.isFinite,
              progress.map({ $0.isFinite && (0...1).contains($0) }) ?? true else { return false }
        switch metric {
        case .fitness: return (1...99).contains(value)
        case .total: return (Skill.allCases.count...(Skill.allCases.count * LevelCurve.maximumLevel)).contains(Int(value))
        case .energy: return value <= 100
        case .kinetics: return true
        }
    }

    func isStale(for metric: WatchComplicationMetric, at date: Date) -> Bool {
        date.timeIntervalSince(updatedAt) >= metric.staleInterval
    }

    /// The headline complication shows what both Home screens lead with
    /// (`HomeHeadline`), from the Watch's publish and the widget's own read alike.
    static func headline(_ headline: HomeHeadline, at date: Date) -> Self {
        let lead = headline.primaryValue
        return .init(value: Int64(lead), progress: Double(lead) / Double(LevelCurve.maximumLevel), updatedAt: date)
    }

    /// The footnote number, as its own complication. Nothing to fill a bar
    /// with: a sum has no ceiling anyone is racing towards.
    static func total(_ headline: HomeHeadline, at date: Date) -> Self {
        .init(value: Int64(headline.secondaryValue), progress: nil, updatedAt: date)
    }

    static func stats(_ payload: SkillsPayload, at date: Date) throws -> [WatchComplicationMetric: Self] {
        try ReadPayloadValidation.skills(payload)
        let levels = Dictionary(uniqueKeysWithValues:
            HeadlineNumbers.displayStates(from: payload).map { ($0.skill, $0.level) })
        var readings: [WatchComplicationMetric: Self] = [
            .fitness: Self.headline(HomeHeadline(levelsBySkill: levels), at: date),
            .total: Self.total(HomeHeadline(levelsBySkill: levels), at: date)
        ]
        if let wallet = payload.kinetics {
            readings[.kinetics] = .init(value: wallet.balance, progress: wallet.progress, updatedAt: date)
        }
        return readings
    }
}

/// One atomic Keychain item. The extension receives only a read credential,
/// three small display facts and the skill levels; no app-write key,
/// notification key or sleep data.
struct WatchComplicationContext: Codable, Equatable, Sendable {
    /// Schema 2 adds `skillLevels`. A schema 1 item written before an update
    /// stays readable; it simply has no skill levels until the app republishes.
    static let currentSchemaVersion = 2
    static let readableSchemaVersions = 1...currentSchemaVersion

    var schemaVersion = Self.currentSchemaVersion
    var powerFormulaVersion: Int? = HeadlineNumbers.powerFormulaVersion
    let generation: UUID
    let scope: String
    let serverURL: URL
    let readKey: String
    var readings: [WatchComplicationMetric: WatchComplicationReading]
    var skillLevels: WatchSkillLevels?

    var isValid: Bool {
        Self.readableSchemaVersions.contains(schemaVersion) && !scope.isEmpty && scope != "unconfigured"
            && serverURL.scheme == "https" && serverURL.host != nil
            && serverURL.user == nil && serverURL.password == nil && !readKey.isEmpty
            && readings.allSatisfy { $0.value.isValid(for: $0.key) }
            && skillLevels?.isValid ?? true
    }
}

/// The widget has a separate, scoped last-successful-read cache. Requests never
/// write the Watch's context, and a held response cannot cross a world change.
struct WatchComplicationReader: Sendable {
    var load: @Sendable () -> WatchComplicationContext?
    var request: @Sendable (URL, String) async throws -> SkillsPayload = {
        try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
    }
    var cache: ReadSnapshotCache<SkillsPayload> = .skills()

    func reading(for metric: WatchComplicationMetric, at date: Date) async -> WatchComplicationReading? {
        guard let context = load(), context.isValid else { return nil }
        // Energy is owned by iPhone's ledger. Never estimate restoration here.
        if metric == .energy { return context.readings[.energy] }
        let stored = metric == .fitness && context.powerFormulaVersion != HeadlineNumbers.powerFormulaVersion ? nil : context.readings[metric]
        return await resolve(context, stored: stored, storedAt: stored?.updatedAt, at: date) {
            try WatchComplicationReading.stats($0, at: $1)[metric]
        }
    }

    func skillLevels(at date: Date) async -> WatchSkillLevels? {
        guard let context = load(), context.isValid else { return nil }
        return await resolve(context, stored: context.skillLevels, storedAt: context.skillLevels?.updatedAt, at: date) {
            try WatchSkillLevels(payload: $0, at: $1)
        }
    }

    /// The stored reading, replaced by a newer scoped cache, replaced by a fresh
    /// read. A response held across a connection change is never cached or shown.
    private func resolve<Value: Sendable>(
        _ context: WatchComplicationContext, stored: Value?, storedAt: Date?, at date: Date,
        derive: (SkillsPayload, Date) throws -> Value?
    ) async -> Value? {
        var fallback = stored
        if let record = try? cache.load(scope: context.scope), record.savedAt > (storedAt ?? .distantPast) {
            // Absence in a newer successful response is authoritative too; an
            // invalid cached payload leaves the stored reading in place.
            do { fallback = try derive(record.value, record.savedAt) } catch {}
        }
        do {
            let payload = try await request(context.serverURL, context.readKey)
            let value = try derive(payload, date)
            guard !Task.isCancelled, load()?.generation == context.generation else { return nil }
            try? cache.save(payload, at: date, scope: context.scope)
            return value
        } catch {
            guard !Task.isCancelled, load()?.generation == context.generation else { return nil }
            return fallback
        }
    }
}
