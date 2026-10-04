import Foundation

// Saved routines and their folders (`GET /v1/routines`, `/v1/routines/{id}`,
// `/v1/routine_folders`, `/v1/routine_folders/{id}`), for the XP Forecast
// planner. Read-only: Ironroad never creates or edits a routine in Hevy.
//
// The same two decoding rules as `HevyModels.swift` apply: every field is
// optional, and numbers read back as Double. Routines add two fields whose
// wire shape the published schema leaves open, decoded deliberately rather
// than by guess:
//
// - `rest_seconds` is declared a string but shown with a numeric example,
//   so both a number and a numeric string decode; anything else is nil.
// - `folder_id` is a number in the examples; a numeric string also decodes.
//
// Live payloads have not been checked against an authenticated account yet
// (no key in the session); the fixtures in `HevyRoutineTests` follow the
// documented schema of 4 October 2026.

public struct HevyRoutine: Codable, Sendable, Equatable {
    public let id: String?
    public let title: String?
    public let folderID: Int?
    public let updatedAt: String?
    public let createdAt: String?
    public let exercises: [HevyRoutineExercise]?

    enum CodingKeys: String, CodingKey {
        case id, title, exercises
        case folderID = "folder_id"
        case updatedAt = "updated_at"
        case createdAt = "created_at"
    }

    public init(id: String? = nil, title: String? = nil, folderID: Int? = nil, updatedAt: String? = nil,
                createdAt: String? = nil, exercises: [HevyRoutineExercise]? = nil) {
        self.id = id
        self.title = title
        self.folderID = folderID
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.exercises = exercises
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        folderID = LenientNumber.decode(container, .folderID).flatMap { $0.isFinite ? Int(exactly: $0) : nil }
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        exercises = try container.decodeIfPresent([HevyRoutineExercise].self, forKey: .exercises)
    }

    /// The source revision a saved plan records. A later Hevy edit changes
    /// it, so the planner can say a newer version is available.
    public var revision: String? { updatedAt }
    public var updatedDate: Date? { HevyTimestamp.parse(updatedAt) }
}

public struct HevyRoutineExercise: Codable, Sendable, Equatable {
    public let index: Double?
    public let title: String?
    public let notes: String?
    public let exerciseTemplateID: String?
    public let supersetID: Double?
    public let restSeconds: Double?
    public let sets: [HevyRoutineSet]?

    enum CodingKeys: String, CodingKey {
        case index, title, notes, sets
        case exerciseTemplateID = "exercise_template_id"
        case supersetID = "superset_id"
        case legacySupersetsID = "supersets_id"
        case restSeconds = "rest_seconds"
    }

    public init(index: Double? = nil, title: String? = nil, notes: String? = nil, exerciseTemplateID: String? = nil,
                supersetID: Double? = nil, restSeconds: Double? = nil, sets: [HevyRoutineSet]? = nil) {
        self.index = index
        self.title = title
        self.notes = notes
        self.exerciseTemplateID = exerciseTemplateID
        self.supersetID = supersetID
        self.restSeconds = restSeconds
        self.sets = sets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        index = try container.decodeIfPresent(Double.self, forKey: .index)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        exerciseTemplateID = try container.decodeIfPresent(String.self, forKey: .exerciseTemplateID)
        supersetID = LenientNumber.decode(container, .supersetID) ?? LenientNumber.decode(container, .legacySupersetsID)
        restSeconds = LenientNumber.decode(container, .restSeconds).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        sets = try container.decodeIfPresent([HevyRoutineSet].self, forKey: .sets)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(index, forKey: .index)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(exerciseTemplateID, forKey: .exerciseTemplateID)
        try container.encodeIfPresent(supersetID, forKey: .supersetID)
        try container.encodeIfPresent(restSeconds, forKey: .restSeconds)
        try container.encodeIfPresent(sets, forKey: .sets)
    }
}

public struct HevyRoutineSet: Codable, Sendable, Equatable {
    public let index: Double?
    public let type: HevySetType?
    public let weightKg: Double?
    public let reps: Double?
    public let repRange: HevyRepRange?
    public let distanceMeters: Double?
    public let durationSeconds: Double?
    public let rpe: Double?
    public let customMetric: Double?

    enum CodingKeys: String, CodingKey {
        case index, type, reps, rpe
        case weightKg = "weight_kg"
        case repRange = "rep_range"
        case distanceMeters = "distance_meters"
        case durationSeconds = "duration_seconds"
        case customMetric = "custom_metric"
    }

    public init(index: Double? = nil, type: HevySetType? = nil, weightKg: Double? = nil, reps: Double? = nil,
                repRange: HevyRepRange? = nil, distanceMeters: Double? = nil, durationSeconds: Double? = nil,
                rpe: Double? = nil, customMetric: Double? = nil) {
        self.index = index
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
        self.repRange = repRange
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.rpe = rpe
        self.customMetric = customMetric
    }

    /// The one rep count the planner shows and scores: the planned reps, or
    /// the bottom of the range (Ollie, 4 October 2026). Nil when neither is
    /// a positive number, so a missing count never becomes zero or a guess.
    public var plannedRepetitions: Double? {
        if let reps, reps.isFinite, reps > 0 { return reps }
        if let start = repRange?.start, start.isFinite, start > 0 { return start }
        return nil
    }

    /// True when the count came from a range rather than a fixed number.
    public var repetitionsFromRange: Bool {
        guard !(reps.map { $0.isFinite && $0 > 0 } ?? false) else { return false }
        return repRange?.start.map { $0.isFinite && $0 > 0 } ?? false
    }
}

public struct HevyRepRange: Codable, Sendable, Equatable {
    public let start: Double?
    public let end: Double?

    public init(start: Double? = nil, end: Double? = nil) {
        self.start = start
        self.end = end
    }
}

public struct HevyRoutineFolder: Codable, Sendable, Equatable {
    public let id: Int?
    public let index: Double?
    public let title: String?
    public let updatedAt: String?
    public let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, index, title
        case updatedAt = "updated_at"
        case createdAt = "created_at"
    }

    public init(id: Int? = nil, index: Double? = nil, title: String? = nil, updatedAt: String? = nil, createdAt: String? = nil) {
        self.id = id
        self.index = index
        self.title = title
        self.updatedAt = updatedAt
        self.createdAt = createdAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LenientNumber.decode(container, .id).flatMap { $0.isFinite ? Int(exactly: $0) : nil }
        index = LenientNumber.decode(container, .index)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
    }
}

/// A number, or a string holding one. Anything else (absent, null, an
/// unreadable string, an object) is nil rather than a decoding failure, so
/// one odd field never loses a whole routine.
enum LenientNumber {
    static func decode<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> Double? {
        if let number = try? container.decodeIfPresent(Double.self, forKey: key) { return number }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) {
            return Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}

// MARK: - Pages

/// Strict list envelopes. A library page that fails to decode must fail the
/// fetch: the compatibility `HevyPage` decoder turns an unreadable items
/// array into an empty one, and an incomplete fetch must never pass for an
/// empty library.
struct HevyRoutinesPage: Decodable, Sendable {
    let value: HevyPage<HevyRoutine>

    private enum CodingKeys: String, CodingKey {
        case page
        case pageCount = "page_count"
        case routines
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let page = try container.decode(Int.self, forKey: .page)
        let pageCount = try container.decode(Int.self, forKey: .pageCount)
        let routines = try container.decode([HevyRoutine].self, forKey: .routines)
        try HevyStrictPage.validate(page: page, pageCount: pageCount, count: routines.count, maximum: 10)
        value = HevyPage(page: page, pageCount: pageCount, items: routines)
    }
}

struct HevyRoutineFoldersPage: Decodable, Sendable {
    let value: HevyPage<HevyRoutineFolder>

    private enum CodingKeys: String, CodingKey {
        case page
        case pageCount = "page_count"
        case folders = "routine_folders"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let page = try container.decode(Int.self, forKey: .page)
        let pageCount = try container.decode(Int.self, forKey: .pageCount)
        let folders = try container.decode([HevyRoutineFolder].self, forKey: .folders)
        try HevyStrictPage.validate(page: page, pageCount: pageCount, count: folders.count, maximum: 10)
        value = HevyPage(page: page, pageCount: pageCount, items: folders)
    }
}

/// `GET /v1/routines/{id}` wraps the routine in `routine` in the documented
/// response; a bare routine also decodes, so either shape works.
struct HevyRoutineEnvelope: Decodable, Sendable {
    let routine: HevyRoutine

    private enum CodingKeys: String, CodingKey { case routine }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.routine) {
            routine = try container.decode(HevyRoutine.self, forKey: .routine)
        } else {
            routine = try HevyRoutine(from: decoder)
        }
    }
}

enum HevyStrictPage {
    struct Invalid: Error, Equatable { let reason: String }

    static func validate(page: Int, pageCount: Int, count: Int, maximum: Int) throws {
        guard page > 0 else { throw Invalid(reason: "A page number must be positive.") }
        guard pageCount >= 0 else { throw Invalid(reason: "A page count cannot be negative.") }
        guard count <= maximum else { throw Invalid(reason: "More entries than the page size permits.") }
        guard count == 0 || page <= pageCount else {
            throw Invalid(reason: "A nonempty page must be within its page count.")
        }
    }
}

// MARK: - The library

/// Every saved routine, in the player's folders, read in one pass.
///
/// Built only from a complete fetch: `HevyRoutineLibrary.fetch` throws if any
/// page fails, so a partial read can never show as a short or empty library.
public struct HevyRoutineLibrary: Sendable, Equatable {
    public struct Folder: Sendable, Equatable {
        /// Nil for routines in no folder.
        public let id: Int?
        public let title: String
        public let routines: [HevyRoutine]
    }

    /// Folders in Hevy's own order, then routines in no folder (and any
    /// whose folder no longer exists) last.
    public let folders: [Folder]
    public let fetchedAt: Date

    public var routineCount: Int { folders.reduce(0) { $0 + $1.routines.count } }
    public var isEmpty: Bool { routineCount == 0 }

    public func routine(id: String) -> HevyRoutine? {
        for folder in folders { if let match = folder.routines.first(where: { $0.id == id }) { return match } }
        return nil
    }

    /// The title routines in no folder are grouped under.
    public static let unfolderedTitle = "No folder"

    public init(routines: [HevyRoutine], folders: [HevyRoutineFolder], fetchedAt: Date) {
        // Pages can shift while they are read; keep each routine once, at
        // its first position, and drop entries with no id (nothing could
        // plan or refresh them).
        var seen: Set<String> = []
        let unique = routines.filter { routine in
            guard let id = routine.id, !id.isEmpty else { return false }
            return seen.insert(id).inserted
        }
        var seenFolders: Set<Int> = []
        let orderedFolders = folders
            .filter { $0.id.map { seenFolders.insert($0).inserted } ?? false }
            .enumerated()
            .sorted { ($0.element.index ?? Double($0.offset), $0.offset) < ($1.element.index ?? Double($1.offset), $1.offset) }
            .map(\.element)
        let known = Set(orderedFolders.compactMap(\.id))
        var result = orderedFolders.map { folder in
            Folder(id: folder.id, title: folder.title ?? "Untitled folder",
                   routines: unique.filter { $0.folderID == folder.id })
        }
        let loose = unique.filter { $0.folderID.map { !known.contains($0) } ?? true }
        if !loose.isEmpty { result.append(Folder(id: nil, title: Self.unfolderedTitle, routines: loose)) }
        self.folders = result
        self.fetchedAt = fetchedAt
    }

    /// Reads every page of both lists through the supplied page readers,
    /// which wrap `HevyClient` in production and fixtures in tests. Any
    /// failure is rethrown; there is no partial library.
    public static func fetch(
        fetchedAt: Date,
        routinesPage: (Int) async throws -> HevyPage<HevyRoutine>,
        foldersPage: (Int) async throws -> HevyPage<HevyRoutineFolder>,
        maximumPages: Int = 500,
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> HevyRoutineLibrary {
        let routines = try await allPages(maximumPages: maximumPages, routinesPage)
        let folders = try await allPages(maximumPages: maximumPages, foldersPage)
        return HevyRoutineLibrary(routines: routines, folders: folders, fetchedAt: fetchedAt)
    }

    public enum FetchError: Error, Equatable {
        /// The API kept reporting more pages than the bound allows.
        case tooManyPages
        /// A page came back numbered differently from the one asked for.
        case pageMismatch(requested: Int, received: Int)
        /// The page count changed mid-fetch, so a routine could have moved
        /// across a page boundary unseen. Retry the whole fetch.
        case libraryChangedDuringFetch
    }

    private static func allPages<Item>(
        maximumPages: Int, _ read: (Int) async throws -> HevyPage<Item>,
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> [Item] {
        var items: [Item] = []
        var page = 1
        var pageCount = 1
        repeat {
            guard page <= maximumPages else { throw FetchError.tooManyPages }
            let result = try await read(page)
            guard result.page == page else { throw FetchError.pageMismatch(requested: page, received: result.page) }
            guard page == 1 || result.pageCount == pageCount else { throw FetchError.libraryChangedDuringFetch }
            items.append(contentsOf: result.items)
            pageCount = result.pageCount
            page += 1
        } while page <= pageCount
        return items
    }
}
