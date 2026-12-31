import Foundation
#if canImport(IronroadCore)
import IronroadCore
#endif

@main
struct WidgetSnapshotProbe {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let generation = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let rows = Skill.allCases.reversed().map { SkillsWidgetRow(skill: $0, level: 20, progress: 0.5) }
        let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 300,
            skills: rows, equipment: .init(generation: generation, updatedAt: now, portrait: .ironbound))
        func check(_ condition: Bool, _ reason: String) throws {
            if !condition {
                FileHandle.standardError.write(Data("FAIL: \(reason)\n".utf8))
                exit(1)
            }
        }
        let contradictory = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 1485,
            skills: rows, equipment: nil)
        try check(!contradictory.isValid, "inconsistent stored total rejected")
        try check(snapshot.isValid, "complete validated snapshot is accepted")
        try check(snapshot.totalLevel == 300, "total matches current skill levels")
        try check(snapshot.lowestSkills.map(\.skill) == Array(Skill.gridOrder.prefix(5)), "ties use canonical order")
        try check(!snapshot.isStale(at: now) && snapshot.isStale(at: now.addingTimeInterval(3_600)), "stale boundary")
        try check(snapshot.portrait(at: now) == .ironbound && snapshot.portrait(at: now.addingTimeInterval(3_600)) == .ironbound, "portrait survives the one-hour stale boundary")
        try check(SkillsWidgetPortrait.resolve(equippedIDs: []) == .unarmed, "known empty equipment")
        try check(SkillsWidgetPortrait.resolve(equippedIDs: nil) == nil, "missing equipment is not unarmed")
        try check(SkillsWidgetPortrait.resolve(equippedIDs: ["unknown"]) == nil, "unknown equipment")
        try check(SkillsWidgetPortrait.resolve(equippedIDs: ["ironbound_barbell", "ironbound_barbell"]) == nil, "duplicate equipment")
        let store = SkillsWidgetStore(directory: directory)
        try store.activate(generation)
        try store.save(snapshot)
        try check(store.load(at: now) == snapshot, "atomic store round trip")
        try check(snapshot.equippedSlots(at: now) == ["weapon": "ironbound_barbell"], "legacy weapon")
        let kit = ["feet": "wayfarer_boots", "weapon": "wood_axe"]
        let dressed = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 300,
            skills: rows, equipment: .init(generation: generation, updatedAt: now, portrait: .unarmed, slots: kit))
        try store.save(dressed)
        try check(store.load(at: now)?.equippedSlots(at: now) == kit, "occupied slots survive a new reader")
        for portrait in [SkillsWidgetPortrait.unarmed, .ironbound] {
            let saved = SkillsWidgetSnapshot(generation: generation, updatedAt: now, totalLevel: 300,
                skills: rows, equipment: .init(generation: generation, updatedAt: now, portrait: portrait))
            try store.save(saved)
            for age: TimeInterval in [3_599, 3_600, 6_060, 86_400, 604_800] {
                let later = now.addingTimeInterval(age)
                let reopenedStore = SkillsWidgetStore(directory: directory)
                try check(reopenedStore.load(at: later)?.portrait(at: later) == portrait,
                          "persisted portrait survives app inactivity at \(age) seconds")
            }
        }
        for (equipmentGeneration, savedAt, portrait) in [
            (UUID(), now, SkillsWidgetPortrait.ironbound),
            (generation, now.addingTimeInterval(301), .ironbound),
            (generation, Date(timeIntervalSince1970: .infinity), .ironbound)
        ] {
            let invalidPortrait = SkillsWidgetSnapshot(generation: generation, updatedAt: now,
                totalLevel: 300, skills: rows,
                equipment: .init(generation: equipmentGeneration, updatedAt: savedAt, portrait: portrait))
            try check(invalidPortrait.equippedSlots(at: now) == nil, "invalid equipment authority remains hidden")
        }
        let replacement = UUID()
        try store.activate(replacement)
        try check(store.load(at: now) == nil, "switch immediately revokes prior snapshot")
        var rejected = false
        do { try store.save(snapshot) } catch { rejected = true }
        try check(rejected, "late old-account write rejected")
        try check(store.load(at: now) == nil, "late old-account response remains hidden")
        let invalid = SkillsWidgetSnapshot(generation: replacement, updatedAt: now, totalLevel: 300,
            skills: Array(rows.dropLast()), equipment: nil)
        try check(!invalid.isValid, "partial skills never invent seed levels")
        let duplicate = SkillsWidgetSnapshot(generation: replacement, updatedAt: now, totalLevel: 300,
            skills: Array(repeating: rows[0], count: 15), equipment: nil)
        try check(!duplicate.isValid, "duplicate skills rejected")
        try check(SkillsWidgetContract.accepts(SkillsWidgetContract.url), "Skills deep link")
        for url in ["ironroad://widget/skills?account=old", "https://widget/skills", "ironroad://widget/skills/", "ironroad://user@widget/skills"] {
            try check(!SkillsWidgetContract.accepts(URL(string: url)!), "foreign/malformed deep link rejected")
        }
        print("PASS: widget snapshot, selection, freshness, equipment, storage, account revocation and deep links")
    }
}
