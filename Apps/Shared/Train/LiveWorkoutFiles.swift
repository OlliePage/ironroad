import CryptoKit
import Foundation
import IronroadCore

/// A finished workout the server has not taken yet. `body` is the exact bytes
/// that are sent, every time, so a second try is the same workout to the server.
struct UnsentWorkout: Codable, Sendable, Equatable, Identifiable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let id: String
    var body: Data
    let title: String
    let startedAt: Date
    let endedAt: Date
    let setCount: Int
    /// What it showed when it was saved. Nil when its XP could not be known.
    let previewXP: Double?
    /// The server has one like it already, and the player has not said which to keep.
    var question: AlreadyInLogPayload?
    /// Why the server will not take it. It is kept, and not sent again.
    var setAsideReason: String?

    init(id: String, body: Data, title: String, startedAt: Date, endedAt: Date, setCount: Int, previewXP: Double?,
         question: AlreadyInLogPayload? = nil, setAsideReason: String? = nil) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.body = body
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.setCount = setCount
        self.previewXP = previewXP
        self.question = question
        self.setAsideReason = setAsideReason
    }
}

/// Train on this device's disk: the workout in progress, the finished ones not
/// sent yet, and what START and the page need with no signal. A folder for each
/// player, each file written whole or not at all. It is synchronous, so that a
/// set is on disk before it is on screen.
@MainActor
struct LiveWorkoutFiles {
    enum Problem: Error {
        /// It is there and will not open, as before the first unlock after a
        /// restart. That is a reason to try again, never a sign of damage.
        case notReadableYet
    }

    private static let keptStarts = 10
    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/Train", isDirectory: true)
    }

    // MARK: - The workout in progress

    /// Nil when there is none.
    func readDraft(scope: String) throws -> LiveWorkoutDraft.Reading? {
        try read("draft.json", scope).map(LiveWorkoutDraft.read)
    }

    func write(_ draft: LiveWorkoutDraft, scope: String) throws { try write(draft.data(), "draft.json", scope) }

    func removeDraft(scope: String) throws { try remove("draft.json", scope) }

    /// A damaged one is kept beside where it was, so that it can still be looked into.
    func moveAsideDraft(scope: String) throws {
        try FileManager.default.moveItem(at: url("draft.json", scope), to: url("draft-damaged-\(UUID().uuidString.lowercased()).json", scope))
    }

    // MARK: - Finished, and not sent yet

    /// The oldest first. A file this app cannot make sense of stays where it
    /// is, for the app that wrote it.
    func unsent(scope: String) throws -> [UnsentWorkout] {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder(scope).path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw Problem.notReadableYet
        }
        return try names.filter { $0.hasPrefix("unsent-") }.compactMap { try read($0, scope) }
            .compactMap { try? JSONDecoder().decode(UnsentWorkout.self, from: $0) }
            .filter { $0.schemaVersion == UnsentWorkout.currentSchemaVersion }
            .sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
    }

    func write(_ unsent: UnsentWorkout, scope: String) throws {
        try write(JSONEncoder().encode(unsent), "unsent-\(unsent.id).json", scope)
    }

    func removeUnsent(id: String, scope: String) throws { try remove("unsent-\(id).json", scope) }

    // MARK: - For a day with no signal

    // Copies of what the server said last. Losing one costs a read, so nothing
    // here is worth an error.

    func keep(home: TrainHomePayload, scope: String) { try? write(JSONEncoder().encode(home), "home.json", scope) }

    func keptHome(scope: String) -> TrainHomePayload? {
        (try? read("home.json", scope)).flatMap { try? JSONDecoder().decode(TrainHomePayload.self, from: $0) }
    }

    /// The ten newest, so that START works.
    func keep(start: TrainStartPayload, scope: String) {
        let kept = [start] + starts(scope).filter { $0.routineID != start.routineID }
        try? write(JSONEncoder().encode(Array(kept.prefix(Self.keptStarts))), "starts.json", scope)
    }

    func keptStart(routineID: String, scope: String) -> TrainStartPayload? {
        starts(scope).first { $0.routineID == routineID }
    }

    private func starts(_ scope: String) -> [TrainStartPayload] {
        (try? read("starts.json", scope)).flatMap { try? JSONDecoder().decode([TrainStartPayload].self, from: $0) } ?? []
    }

    // MARK: - Files

    private func folder(_ scope: String) -> URL {
        let name = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name, isDirectory: true)
    }

    private func url(_ name: String, _ scope: String) -> URL { folder(scope).appendingPathComponent(name) }

    private func read(_ name: String, _ scope: String) throws -> Data? {
        do {
            return try Data(contentsOf: url(name, scope))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw Problem.notReadableYet
        }
    }

    private func write(_ data: Data, _ name: String, _ scope: String) throws {
        var folder = folder(scope)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
        ])
        // A workout put back from an old backup would be sent a second time.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: url(name, scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ name: String, _ scope: String) throws {
        do { try FileManager.default.removeItem(at: url(name, scope)) } catch CocoaError.fileNoSuchFile {}
    }
}
