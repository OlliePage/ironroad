import Foundation
#if canImport(IronroadCore)
import IronroadCore
#endif

enum SkillsWidgetContract {
    static let kind = "uk.co.ollie.ironroad.skills"
    static let appGroup = "group.uk.co.ollie.ironroad.widgets"
    static let staleInterval: TimeInterval = 3_600
    static let url = URL(string: "ironroad://widget/skills")!

    static func accepts(_ url: URL) -> Bool {
        url.scheme == "ironroad" && url.host == "widget" && URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath == "/skills"
            && url.user == nil && url.password == nil && url.port == nil
            && url.query == nil && url.fragment == nil
    }
}

struct SkillsWidgetRow: Codable, Equatable, Sendable {
    let skill: Skill
    let level: Int
    let progress: Double
    /// Absent from a snapshot that an older build saved.
    var fading: SkillFading?
}

enum SkillsWidgetPortrait: String, Codable, Sendable {
    case unarmed = "WatchCharacterUnarmed"
    case ironbound = "WatchCharacterIronbound"

    static func resolve(equippedIDs: [String]?) -> Self? {
        guard let equippedIDs else { return nil }
        if equippedIDs.isEmpty { return .unarmed }
        return equippedIDs == ["ironbound_barbell"] ? .ironbound : nil
    }
}

struct SkillsWidgetEquipment: Codable, Equatable, Sendable {
    let generation: UUID
    let updatedAt: Date
    let portrait: SkillsWidgetPortrait?
    /// Only occupied Equipment slots. Snapshots saved before fitted art
    /// have just the two-state portrait above.
    var slots: [String: String]?
}

struct SkillsWidgetSnapshot: Codable, Equatable, Sendable {
    var schemaVersion = 1
    let generation: UUID
    let updatedAt: Date
    let totalLevel: Int
    let skills: [SkillsWidgetRow]
    let equipment: SkillsWidgetEquipment?
    /// The player's workout that holds most of what is fading.
    var holding: Holding?

    struct Holding: Codable, Equatable, Sendable {
        let title: String
        let count: Int
    }

    /// Those that are fading, the soonest to drop first.
    var fadingSkills: [SkillsWidgetRow] {
        orderedSkills.enumerated().filter { $0.element.fading != nil }.sorted { first, second in
            (first.element.fading?.dropsAt ?? .distantFuture, first.offset) < (second.element.fading?.dropsAt ?? .distantFuture, second.offset)
        }.map(\.element)
    }

    var isValid: Bool {
        schemaVersion == 1 && updatedAt.timeIntervalSince1970.isFinite
            && (Skill.allCases.count...(Skill.allCases.count * 99)).contains(totalLevel)
            && skills.count == Skill.allCases.count && Set(skills.map(\.skill)) == Set(Skill.allCases)
            && skills.allSatisfy { (1...99).contains($0.level) && $0.progress.isFinite && (0...1).contains($0.progress) }
            && totalLevel == skills.reduce(0) { $0 + $1.level }
    }
    /// Power leads and the total follows, as on Home; both come from the rows.
    var headline: HomeHeadline {
        HomeHeadline(levelsBySkill: Dictionary(skills.map { ($0.skill, $0.level) }, uniquingKeysWith: { first, _ in first }))
    }
    var lowestSkills: [SkillsWidgetRow] {
        let order = Dictionary(uniqueKeysWithValues: Skill.gridOrder.enumerated().map { ($1, $0) })
        return Array(skills.sorted {
            $0.level == $1.level ? order[$0.skill, default: 0] < order[$1.skill, default: 0] : $0.level < $1.level
        }.prefix(5))
    }
    var orderedSkills: [SkillsWidgetRow] {
        Skill.gridOrder.compactMap { skill in skills.first { $0.skill == skill } }
    }
    func isStale(at date: Date) -> Bool { date.timeIntervalSince(updatedAt) >= SkillsWidgetContract.staleInterval }
    // Appearance is last-known state, just like skill levels. Age only changes
    // the freshness label; it must not erase a validated same-account portrait.
    func portrait(at date: Date) -> SkillsWidgetPortrait? {
        guard let equipment, equipment.generation == generation, equipment.updatedAt.timeIntervalSince1970.isFinite,
              date.timeIntervalSince(equipment.updatedAt) >= -300 else { return nil }
        return equipment.portrait
    }

    func equippedSlots(at date: Date) -> [String: String]? {
        guard let portrait = portrait(at: date) else { return nil }
        if let slots = equipment?.slots { return slots }
        return portrait == .ironbound ? ["weapon": "ironbound_barbell"] : [:]
    }
}

/// Two atomic files: identity is read before and after the snapshot. A
/// concurrent account change can yield unavailable, never a mixed account.
struct SkillsWidgetStore: Sendable {
    let directory: URL
    private var identityURL: URL { directory.appendingPathComponent("identity.json") }
    private var snapshotURL: URL { directory.appendingPathComponent("snapshot.json") }

    func revoke() throws {
        var failure: Error?
        for url in [identityURL, snapshotURL] where FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) }
            catch { failure = error }
        }
        if let failure { throw failure }
    }

    func activate(_ generation: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try leaveOutOfBackups()
        try JSONEncoder().encode(generation).write(to: identityURL, options: .atomic)
    }

    /// As `OutOfBackups` does, which the widget is built without: a picture of what
    /// the player trained belongs in no iCloud backup, and the app draws it again.
    private func leaveOutOfBackups() throws {
        var folder = directory, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    func currentGeneration() -> UUID? {
        (try? Data(contentsOf: identityURL)).flatMap { try? JSONDecoder().decode(UUID.self, from: $0) }
    }

    func save(_ snapshot: SkillsWidgetSnapshot) throws {
        guard snapshot.isValid, currentGeneration() == snapshot.generation else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        // An older build made the folder, and nothing makes it again.
        try leaveOutOfBackups()
        try JSONEncoder().encode(snapshot).write(to: snapshotURL, options: .atomic)
    }

    func load(at date: Date = Date()) -> SkillsWidgetSnapshot? {
        guard let generation = currentGeneration(),
              let data = try? Data(contentsOf: snapshotURL), data.count <= 32_768,
              let snapshot = try? JSONDecoder().decode(SkillsWidgetSnapshot.self, from: data),
              snapshot.isValid, snapshot.generation == generation,
              date.timeIntervalSince(snapshot.updatedAt) >= -300,
              currentGeneration() == generation else { return nil }
        return snapshot
    }
}
