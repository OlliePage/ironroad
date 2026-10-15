import Foundation
import IronroadCore

/// "Since the last check", against the committed `BuiltInContent.swift`:
/// the task-id diff `ironroad-content check` always printed, joined by a
/// second diff over which library titles each movement accepts. Moved out
/// of `main.swift` (fix round 1 of pl-content-pipeline Task 4) so it is
/// testable, after the controller found that editing a movement's
/// `none_of`/`any_of`/`all_of`/`exact_titles` never touches a task row —
/// the task-only diff this replaces printed "No changes since the last
/// check." for exactly that edit (a `none_of` change that newly accepted
/// "Kipping Pull Up" went unreported).
public enum ContentChanges {
    /// `old` and `new` equal is the only case that prints just the
    /// no-changes line; anything else prints the task-id diff (unchanged
    /// format, even when it is itself empty) followed by one line per
    /// movement whose accepted titles moved. `library` is the caller's
    /// already-loaded Hevy fixture, read once and reused for both `old`'s
    /// and `new`'s movement rows — the fixture itself never differs
    /// between the two documents, only the rows read against it do.
    public static func report(old: ContentDocument, new: ContentDocument, library: [HevyLibraryTemplate]) -> [String] {
        guard old != new else { return ["No changes since the last check."] }
        return [taskLine(old: old, new: new)] + movementLines(old: old, new: new, library: library)
            + itemLines(old: old, new: new)
            + (old.recipes == new.recipes ? [] : ["Mixing recipes changed. Rebuild and deploy the server and apps; live diary publishing does not carry recipes."])
    }

    /// Printed only when an item, one of its moves or its gear-drop odds
    /// moved, so a diary-only edit keeps its existing output. The second
    /// line is the reason it exists: publish sends diaries only, so without
    /// it an edited weapon power looks as harmless as a reworded task.
    private static func itemLines(old: ContentDocument, new: ContentDocument) -> [String] {
        let oldItems = Dictionary(uniqueKeysWithValues: old.items.map { ($0.id, $0) })
        let newItems = Dictionary(uniqueKeysWithValues: new.items.map { ($0.id, $0) })
        func moves(_ document: ContentDocument, _ id: String) -> [ItemMoveRow] {
            document.itemMoves.filter { $0.itemID == id }.sorted { $0.position < $1.position }
        }
        func drop(_ document: ContentDocument, _ id: String) -> GearDropRow? {
            document.gearDrops.first { $0.itemID == id }
        }
        let added = newItems.keys.filter { oldItems[$0] == nil }.sorted()
        let removed = oldItems.keys.filter { newItems[$0] == nil }.sorted()
        let changed = newItems.keys.filter { id in
            guard let oldRow = oldItems[id] else { return false }
            return oldRow != newItems[id] || moves(old, id) != moves(new, id) || drop(old, id) != drop(new, id)
        }.sorted()
        guard !(added.isEmpty && removed.isEmpty && changed.isEmpty) else { return [] }
        func segment(_ ids: [String], _ label: String) -> String {
            ids.isEmpty ? "0 \(label)" : "\(ids.count) \(label) (\(ids.joined(separator: ", ")))"
        }
        return [
            "Items since the last check: \(segment(added, "added")), \(segment(changed, "changed")), "
                + "\(segment(removed, "removed")).",
            "Item changes reach players with the next app release and server deploy; publish sends diaries only."
        ]
    }

    private static func taskLine(old: ContentDocument, new: ContentDocument) -> String {
        let oldByID = Dictionary(uniqueKeysWithValues: old.tasks.map { ($0.id, $0) })
        let newByID = Dictionary(uniqueKeysWithValues: new.tasks.map { ($0.id, $0) })
        let added = newByID.keys.filter { oldByID[$0] == nil }.sorted()
        let removed = oldByID.keys.filter { newByID[$0] == nil }.sorted()
        let changed = newByID.keys.filter { oldByID[$0] != nil && oldByID[$0] != newByID[$0] }.sorted()
        func segment(_ count: Int, _ ids: [String], _ label: String) -> String {
            count > 0 ? "\(count) \(label) (\(ids.joined(separator: ", ")))" : "\(count) \(label)"
        }
        return "Since the last check: \(segment(added.count, added, "tasks added")), "
            + "\(segment(changed.count, changed, "changed")), \(segment(removed.count, removed, "removed"))."
    }

    /// A movement present only in `old` (deleted outright) has no
    /// meaningful "new accepted titles" to diff against and is not one of
    /// the three line shapes asked for, so it is skipped here rather than
    /// inventing a fourth: deleting a movement a task still references is
    /// already a `ContentChecker` problem, which refuses the check before
    /// this ever runs, and deleting an unused movement is rare enough that
    /// a documented silent skip is the reasonable default.
    private static func movementLines(old: ContentDocument, new: ContentDocument, library: [HevyLibraryTemplate]) -> [String] {
        let oldByID = Dictionary(uniqueKeysWithValues: old.movements.map { ($0.id, $0) })
        let newByID = Dictionary(uniqueKeysWithValues: new.movements.map { ($0.id, $0) })
        let ids = Set(oldByID.keys).union(newByID.keys).sorted()
        return ids.flatMap { id -> [String] in
            guard let newRow = newByID[id] else { return [] }
            let newTitles = Set(ContentChecker.matchingTitles(of: newRow, in: library))
            guard let oldRow = oldByID[id] else {
                return ["movement \(id) is new and accepts \(newTitles.count) titles"]
            }
            let oldTitles = Set(ContentChecker.matchingTitles(of: oldRow, in: library))
            guard oldTitles != newTitles else { return [] }
            var lines: [String] = []
            let gained = newTitles.subtracting(oldTitles)
            let lost = oldTitles.subtracting(newTitles)
            if !gained.isEmpty {
                lines.append("movement \(id) now also accepts: \(gained.sorted().joined(separator: ", "))")
            }
            if !lost.isEmpty {
                lines.append("movement \(id) no longer accepts: \(lost.sorted().joined(separator: ", "))")
            }
            return lines
        }
    }
}
