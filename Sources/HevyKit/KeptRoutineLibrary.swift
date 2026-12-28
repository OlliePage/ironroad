import Foundation
import IronroadCore

/// The routines Ironroad keeps. Hevy adds to them and never undoes what the
/// player did here: a change, a move or a deletion.
///
/// Each of Hevy's is kept under Hevy's own ID, as it was last taken. One the
/// player has changed is a `RoutineDocument` of their own that stands over it.
public struct KeptRoutineLibrary: Equatable, Sendable {
    public struct Routine: Equatable, Sendable {
        /// Hevy's.
        public let id: String
        /// What the library holds.
        public var taken: HevyRoutine
        /// Hevy's newer one, offered to a player who has changed theirs too.
        public var sent: HevyRoutine?
        /// Hevy's folder for it. Where the player put it is in `places`.
        public var folderID: Int?
        public var position: Int
        public var deletedAt: Date?
        /// Those it had in Hevy before. A workout done in Hevy says only the
        /// title of its routine.
        public var pastTitles: [String]

        public init(id: String, taken: HevyRoutine, sent: HevyRoutine? = nil, folderID: Int?, position: Int, deletedAt: Date? = nil,
                    pastTitles: [String] = []) {
            self.id = id
            self.taken = taken
            self.sent = sent
            self.folderID = folderID
            self.position = position
            self.deletedAt = deletedAt
            self.pastTitles = pastTitles
        }

        /// The library holds this one of Hevy's from now on.
        public mutating func take(_ routine: HevyRoutine) {
            if let title = taken.title, title != routine.title, !pastTitles.contains(title) { pastTitles.append(title) }
            taken = routine
            sent = nil
        }
    }

    public struct Folder: Equatable, Sendable {
        /// Hevy's own, or below nought for one made here.
        public let id: Int
        public var title: String
        public var position: Int

        public init(id: Int, title: String, position: Int) {
            self.id = id
            self.title = title
            self.position = position
        }
    }

    /// When Hevy was last read. Nil until it has been.
    public var takenAt: Date?
    public var routines: [Routine]
    public var folders: [Folder]
    /// Where the player put a routine, by Hevy's ID, or by its own if it has
    /// none. Nil is in no folder.
    public var places: [String: Int?]
    /// Hevy's ID to every version of the player's own it has had, deleted ones
    /// included.
    public var versions: [String: [String]]

    public init(takenAt: Date?, routines: [Routine], folders: [Folder], places: [String: Int?], versions: [String: [String]]) {
        self.takenAt = takenAt
        self.routines = routines
        self.folders = folders
        self.places = places
        self.versions = versions
    }

    public static let empty = KeptRoutineLibrary(takenAt: nil, routines: [], folders: [], places: [:], versions: [:])

    // MARK: Reading Hevy

    /// The library after a complete reading of Hevy, and what that brought.
    /// `own` are the player's own that are not deleted.
    public func taking(_ hevy: HevyRoutineLibrary, own: [RoutineDocument]) -> (library: KeptRoutineLibrary, update: RoutineUpdate) {
        var library = self
        library.takenAt = hevy.fetchedAt
        library.takeFolders(hevy)
        let standing = Dictionary(own.compactMap { mine in mine.sourceRoutineID.map { ($0, mine) } }, uniquingKeysWith: { first, _ in first })
        let kept = Dictionary(routines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var added: [String] = [], updated = 0, newer = 0

        let sent = hevy.folders.flatMap { folder in folder.routines.map { (folderID: folder.id, routine: $0) } }
        var read: [Routine] = []
        for (position, (folderID, routine)) in sent.enumerated() {
            guard let id = routine.id else { continue }
            guard var row = kept[id] else {
                read.append(Routine(id: id, taken: routine, folderID: folderID, position: position))
                if standing[id] == nil { added.append(id) }
                continue
            }
            guard row.deletedAt == nil else {
                read.append(row)
                continue
            }
            let isMoved = row.folderID != folderID && places[id] == nil
            let theirs = RoutineContents(routine), isChanged = theirs != RoutineContents(row.taken)
            if isChanged, let mine = standing[id], RoutineContents(mine) != theirs {
                if row.sent.map(RoutineContents.init) != theirs { newer += 1 }
                row.sent = routine
            } else {
                if isChanged && standing[id] == nil || isMoved { updated += 1 }
                row.take(routine)
            }
            row.folderID = folderID
            row.position = position
            read.append(row)
        }
        // What Hevy no longer has stays, after what it has.
        let ids = Set(read.map(\.id))
        var last = sent.count
        for var row in routines.sorted(by: { $0.position < $1.position }) where !ids.contains(row.id) {
            if row.deletedAt == nil {
                row.position = last
                last += 1
            }
            read.append(row)
        }
        library.routines = read
        return (library, RoutineUpdate(added: added, updated: updated, newer: newer))
    }

    /// Hevy's in its order, then those it no longer has, then those made here.
    private mutating func takeFolders(_ hevy: HevyRoutineLibrary) {
        let theirs = hevy.folders.compactMap { folder in folder.id.map { (id: $0, title: folder.title) } }
        let ids = Set(theirs.map(\.id))
        let rest = folders.filter { !ids.contains($0.id) }.sorted { ($0.id < 0 ? 1 : 0, $0.position) < ($1.id < 0 ? 1 : 0, $1.position) }
        folders = (theirs + rest.map { (id: $0.id, title: $0.title) }).enumerated().map { Folder(id: $1.id, title: $1.title, position: $0) }
    }

    /// The titles that workouts done in Hevy from it may have. One that
    /// another routine has now is that one's.
    public func titles(of routine: Routine) -> [String] {
        let others = Set(routines.filter { $0.id != routine.id && $0.deletedAt == nil }.compactMap(\.taken.title))
        return [routine.taken.title].compactMap { $0 } + routine.pastTitles.filter { $0 != routine.taken.title && !others.contains($0) }
    }

    // MARK: Listing

    /// Every routine in its folder, the player's own version in place of Hevy's.
    /// Those made here come first in theirs, in the order given. A folder with
    /// nothing in it is left out. `own` and `documents` are the same routines.
    public func library(own: [HevyRoutine], documents: [RoutineDocument]) -> HevyRoutineLibrary {
        let ownByID = Dictionary(own.compactMap { routine in routine.id.map { ($0, routine) } }, uniquingKeysWith: { first, _ in first })
        let standing = Dictionary(documents.compactMap { mine in mine.sourceRoutineID.map { ($0, mine.id) } }, uniquingKeysWith: { first, _ in first })
        let known = Set(folders.map(\.id)), kept = Set(routines.map(\.id))
        func placed(_ routine: HevyRoutine, key: String, otherwise folderID: Int?) -> HevyRoutine {
            let folder = places[key] ?? folderID
            return HevyRoutine(id: routine.id, title: routine.title, folderID: folder.flatMap { known.contains($0) ? $0 : nil },
                               updatedAt: routine.updatedAt, createdAt: routine.createdAt, exercises: routine.exercises)
        }
        let made = documents.filter { !($0.sourceRoutineID.map(kept.contains) ?? false) }.compactMap { mine in
            ownByID[mine.id].map { placed($0, key: mine.sourceRoutineID ?? mine.id, otherwise: nil) }
        }
        let theirs = routines.filter { $0.deletedAt == nil }.sorted { $0.position < $1.position }.map { row in
            placed(standing[row.id].flatMap { ownByID[$0] } ?? row.taken, key: row.id, otherwise: row.folderID)
        }
        let all = made + theirs, used = Set(all.compactMap(\.folderID))
        return HevyRoutineLibrary(
            routines: all, folders: folders.filter { used.contains($0.id) }.map { .init(id: $0.id, index: Double($0.position), title: $0.title) },
            fetchedAt: takenAt ?? .distantPast)
    }

    /// Every ID a routine has gone by, to the one it goes by now. One that is
    /// deleted is not in it.
    public func standing(own: [RoutineDocument]) -> [String: String] {
        var names = Dictionary(own.map { ($0.id, $0.id) }, uniquingKeysWith: { first, _ in first })
        func lead(_ source: String, to id: String) {
            for name in [source] + (versions[source] ?? []) { names[name] = id }
        }
        for row in routines where row.deletedAt == nil { lead(row.id, to: row.id) }
        for mine in own { if let source = mine.sourceRoutineID { lead(source, to: mine.id) } }
        return names
    }
}
