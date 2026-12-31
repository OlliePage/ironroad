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
    /// Why the server will not take it: one of the words below. It is kept, and not sent again.
    var setAsideReason: String?
    /// When the server first said that it ends in the future (`WorkoutOutbox.longestWait`).
    var firstRefusedAt: Date?
    /// Not part of the submitted workout. Stays with a retry until the server accepts it.
    var matchSummary: WorkoutFinishSummary?

    static let invalid = "invalid", tooLarge = "tooLarge", conflict = "conflict"

    /// It goes by itself, with nothing for the player to say.
    var isWaiting: Bool { question == nil && setAsideReason == nil }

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

/// A finished workout whose file makes no sense to this app. It is never sent
/// and never deleted.
struct UnreadableWorkout: Equatable, Identifiable {
    let file: String
    let isFromANewerApp: Bool
    var id: String { file }
}

/// Train on this device's disk: the workout in progress, the finished ones not
/// sent yet, and what START and the page need with no signal. A folder for each
/// player, each file written whole or not at all. It is synchronous, so that a
/// set is on disk before it is on screen. No backup has any of it, but for a
/// copy of each finished workout that nobody has sent.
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

    /// A run lies in the same file, so a device has one live workout.
    func write(_ draft: RunDraft, scope: String) throws { try write(draft.data(), "draft.json", scope) }

    func removeDraft(scope: String) throws { try remove("draft.json", scope) }

    /// A damaged one is kept beside where it was, so that it can still be looked into.
    func moveAsideDraft(scope: String) throws {
        try FileManager.default.moveItem(at: url("draft.json", scope), to: url("draft-damaged-\(UUID().uuidString.lowercased()).json", scope))
    }

    // MARK: - Finished, and not sent yet

    /// The oldest first. A file this app cannot make sense of, a finished run's
    /// included, stays where it is, for the app that wrote it, and is named.
    func unsent(scope: String) throws -> (workouts: [UnsentWorkout], unreadable: [UnreadableWorkout]) {
        struct Version: Decodable { let schemaVersion: Int }
        putBack(scope)
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder(scope).path)
        } catch CocoaError.fileReadNoSuchFile {
            return ([], [])
        } catch {
            throw Problem.notReadableYet
        }
        var workouts: [UnsentWorkout] = [], unreadable: [UnreadableWorkout] = []
        for name in names.sorted() where name.hasPrefix("unsent-") {
            guard let data = try read(name, scope) else { continue }
            let version = (try? JSONDecoder().decode(Version.self, from: data))?.schemaVersion
            if version == UnsentWorkout.currentSchemaVersion, let workout = try? JSONDecoder().decode(UnsentWorkout.self, from: data) {
                workouts.append(workout)
            } else {
                unreadable.append(.init(file: name, isFromANewerApp: (version ?? 0) > UnsentWorkout.currentSchemaVersion))
            }
        }
        for name in names.sorted() where name.hasPrefix("run-") {
            guard let data = try read(name, scope) else { continue }
            switch LiveWorkoutDraft.read(data) {
            case .run: break
            case .leftAlone: unreadable.append(.init(file: name, isFromANewerApp: true))
            case .draft, .damaged: unreadable.append(.init(file: name, isFromANewerApp: false))
            }
        }
        return (workouts.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }, unreadable)
    }

    func write(_ unsent: UnsentWorkout, scope: String) throws {
        let data = try JSONEncoder().encode(unsent), name = "unsent-\(unsent.id).json"
        try write(data, name, scope)
        backUp(data, name, scope)
    }

    func removeUnsent(id: String, scope: String) throws { try removeBoth("unsent-\(id).json", scope) }

    /// Kept beside where it was, as a damaged draft is.
    func moveAsideUnsent(_ unreadable: UnreadableWorkout, scope: String) throws {
        try remove(at: copy(unreadable.file, scope))
        try FileManager.default.moveItem(at: url(unreadable.file, scope), to: url("damaged-" + unreadable.file, scope))
    }

    // MARK: - Routines changed here and not sent yet

    /// By the routine's own name. One that cannot be read is left where it is.
    func routines(scope: String) -> [String: RoutineSaves] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder(scope).path)) ?? []
        var routines: [String: RoutineSaves] = [:]
        for name in names where name.hasPrefix("routine-") {
            guard let data = try? read(name, scope), let saves = try? JSONDecoder().decode(RoutineSaves.self, from: data),
                  let id = saves.document?.id else { continue }
            routines[id] = saves
        }
        return routines
    }

    func write(_ routine: RoutineSaves, id: String, scope: String) throws { try write(JSONEncoder().encode(routine), "routine-\(id).json", scope) }

    func removeRoutine(id: String, scope: String) throws { try remove("routine-\(id).json", scope) }

    // MARK: - Runs that are finished, and not sent yet

    /// The oldest first. One this app cannot read is among the `unreadable`.
    func unsentRuns(scope: String) throws -> [RunDraft] {
        putBack(scope)
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder(scope).path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw Problem.notReadableYet
        }
        return try names.filter { $0.hasPrefix("run-") }.compactMap { name in
            guard let data = try read(name, scope), case .run(let run) = LiveWorkoutDraft.read(data) else { return nil }
            return run
        }.sorted { $0.body.clock.startedAt < $1.body.clock.startedAt }
    }

    func writeUnsent(_ run: RunDraft, scope: String) throws {
        let name = Self.name(run.body.runID)
        try write(run.data(), name, scope)
        switch run.body.save {
        case .running, .finished, .saving: break // Another iPhone would give Apple Health a second one.
        // Paid, its track still has to go, and that is nowhere else.
        case .healthAnswered, .submissionWritten, .accepted: if let data = try? run.withoutHealth.data() { backUp(data, name, scope) }
        case .trackSent, .done: try? remove(at: copy(name, scope))
        }
    }

    func removeUnsentRun(_ runID: UUID, scope: String) throws { try removeBoth(Self.name(runID), scope) }

    private static func name(_ runID: UUID) -> String { "run-\(runID.uuidString.lowercased()).json" }

    /// Where a run's route is kept while Apple Health does not have it.
    func routeFile(_ runID: UUID, scope: String) -> URL { url("route-\(runID.uuidString.lowercased()).jsonl", scope) }

    // MARK: - The copy a backup has

    // Without one, a new iPhone filled from a backup would not know of a
    // workout that was still to be sent. One that was sent since the backup is
    // sent again, and the server knows it by its ID and pays it once.

    private static let copied = "copy-"

    private func copy(_ name: String, _ scope: String) -> URL {
        directory.appendingPathComponent(PlayerTraces.toSend, isDirectory: true)
            .appendingPathComponent(folder(scope).lastPathComponent, isDirectory: true).appendingPathComponent(Self.copied + name)
    }

    /// The workout is safe without it, so a copy that fails is no error.
    private func backUp(_ data: Data, _ name: String, _ scope: String) {
        let url = copy(name, scope)
        try? Self.makeFolder(url.deletingLastPathComponent())
        try? Self.write(data, to: url)
    }

    /// On an iPhone filled from a backup the copies are all there is. Everywhere
    /// else each stands beside what it was made of, and nothing happens.
    private func putBack(_ scope: String) {
        let copies = copy("", scope).deletingLastPathComponent()
        for file in (try? FileManager.default.contentsOfDirectory(atPath: copies.path)) ?? [] where file.hasPrefix(Self.copied) {
            let name = String(file.dropFirst(Self.copied.count))
            guard !FileManager.default.fileExists(atPath: url(name, scope).path),
                  let data = try? Data(contentsOf: copies.appendingPathComponent(file)) else { continue }
            try? write(data, name, scope)
        }
    }

    /// The copy goes first: left behind, it would be put back.
    private func removeBoth(_ name: String, _ scope: String) throws {
        try remove(at: copy(name, scope))
        try remove(name, scope)
    }

    // MARK: - Sent, and not in Apple Health yet

    func write(_ lift: LiftForHealth, scope: String) throws { try write(JSONEncoder().encode(lift), "health-\(lift.id).json", scope) }

    func removeLiftForHealth(id: String, scope: String) { try? remove("health-\(id).json", scope) }

    /// Empty also when the disk will not open yet. They are asked for again.
    func liftsForHealth(scope: String) -> [LiftForHealth] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder(scope).path)) ?? []).sorted().filter { $0.hasPrefix("health-") }
            .compactMap { name in (try? read(name, scope)).flatMap { try? JSONDecoder().decode(LiftForHealth.self, from: $0) } }
    }

    // MARK: - For a day with no signal

    // Copies of what the server said last. Losing one costs a read, so nothing
    // here is worth an error.

    func keep(home: TrainHomePayload, scope: String) { try? write(JSONEncoder().encode(home), "home.json", scope) }

    func keptHome(scope: String) -> TrainHomePayload? {
        (try? read("home.json", scope)).flatMap { try? JSONDecoder().decode(TrainHomePayload.self, from: $0) }
    }

    /// The ten newest, so that START works. A plan is kept beside its routine, whose own sets it does not have.
    func keep(start: TrainStartPayload, scope: String) {
        let kept = [start] + starts(scope).filter { $0.planID != start.planID || start.planID == nil && $0.routineID != start.routineID }
        try? write(JSONEncoder().encode(Array(kept.prefix(Self.keptStarts))), "starts.json", scope)
    }

    func keptStart(routineID: String, scope: String) -> TrainStartPayload? {
        starts(scope).first { $0.planID == nil && $0.routineID == routineID }
    }

    func keptStart(planID: String, scope: String) -> TrainStartPayload? {
        starts(scope).first { $0.planID == planID }
    }

    /// The player's own figures, as they were when a routine was last read.
    func keptPlayer(scope: String) -> TrainPlayerFigures? { starts(scope).first?.figures.player }

    func keep(exercises: TrainExerciseListPayload, scope: String) { try? write(JSONEncoder().encode(exercises), "exercises.json", scope) }

    func keptExercises(scope: String) -> TrainExerciseListPayload? {
        (try? read("exercises.json", scope)).flatMap { try? JSONDecoder().decode(TrainExerciseListPayload.self, from: $0) }
    }

    private func starts(_ scope: String) -> [TrainStartPayload] {
        (try? read("starts.json", scope)).flatMap { try? JSONDecoder().decode([TrainStartPayload].self, from: $0) } ?? []
    }

    // MARK: - Local rival encounters

    private static let rookResults = "rook-results.json"
    private static let rookRecovery = "rook-recovery.json"

    /// Never replace unreadable history. Keep a separate bounded list of summaries
    /// until we can fold it back into the player's archive with one atomic write.
    func rememberRook(_ summary: WorkoutFinishSummary, scope: String) throws {
        guard !scope.isEmpty, summary.hasRookMatch else { return }
        let archive = try? rookHistory(Self.rookResults, scope)
        let recovery = try? rookHistory(Self.rookRecovery, scope)
        let recent = rookEntries([summary] + (recovery ?? []) + (archive ?? []))
        let data = try JSONEncoder().encode(recent)
        if archive != nil, (try? write(data, Self.rookResults, scope)) != nil {
            if recovery?.isEmpty == false { try? remove(Self.rookRecovery, scope) }
            return
        }
        guard recovery != nil else { throw Problem.notReadableYet }
        try write(data, Self.rookRecovery, scope)
    }

    private func rookHistory(_ name: String, _ scope: String) throws -> [WorkoutFinishSummary] {
        guard let data = try read(name, scope) else { return [] }
        return try JSONDecoder().decode([WorkoutFinishSummary].self, from: data)
    }

    /// A push may have settled the same wager before the POST returned or
    /// while only one of the two files could be opened.
    private func rookEntries(_ entries: [WorkoutFinishSummary]) -> [WorkoutFinishSummary] {
        var recent: [WorkoutFinishSummary] = []
        for entry in entries {
            if let i = recent.firstIndex(where: { $0.workoutID == entry.workoutID }) {
                if recent[i].rook == nil, recent[i].rookWagerID == entry.rookWagerID, entry.rook?.transfer != nil {
                    recent[i] = entry
                }
            } else if recent.count < 32 {
                recent.append(entry)
            }
        }
        return recent
    }

    func rookSummary(for id: String?, scope: String) -> WorkoutFinishSummary? {
        guard !scope.isEmpty, let id else { return nil }
        let recovery = (try? rookHistory(Self.rookRecovery, scope)) ?? []
        let archive = (try? rookHistory(Self.rookResults, scope)) ?? []
        if let saved = rookEntries(recovery + archive).first(where: { $0.workoutID == id }) { return saved }
        // The push notification can arrive before the POST responds. Read only
        // the matching pending file, without repairing or draining the outbox.
        guard LoggedWorkouts.isLoggedHere(workoutID: id) else { return nil }
        let key = String(id.dropFirst(LoggedWorkouts.idPrefix.count))
        guard UUID(uuidString: key)?.uuidString.lowercased() == key,
              let data = try? read("unsent-\(key).json", scope),
              let pending = try? JSONDecoder().decode(UnsentWorkout.self, from: data),
              pending.id == key, pending.matchSummary?.workoutID == id else { return nil }
        return pending.matchSummary
    }

    /// A read, mutation and atomic write run together on the main actor.
    /// A failed read or write can suppress a line, never affect a saved set.
    func withVoice<T>(scope: String, _ action: (inout RookVoice) -> T) -> T? {
        guard !scope.isEmpty else { return nil }
        do {
            let data = try read("rook-voice.json", scope)
            var voice = try data.map { try JSONDecoder().decode(RookVoice.self, from: $0) } ?? RookVoice()
            let value = action(&voice)
            try write(JSONEncoder().encode(voice), "rook-voice.json", scope)
            return value
        } catch { return nil }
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
        try Self.makeFolder(folder)
        // Health's figures are in here, and a workout in hand is this device's own.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try Self.write(data, to: url(name, scope))
    }

    private static func makeFolder(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
        ])
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ name: String, _ scope: String) throws { try remove(at: url(name, scope)) }

    private func remove(at url: URL) throws {
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
    }
}

private extension RunDraft {
    /// As a backup may have it: with no heart rate and no body weight. Neither
    /// is sent, and the player's figures are asked for again. The heart that it was raced
    /// by is on this device alone, so another has nobody to race.
    var withoutHealth: RunDraft {
        var body = body
        body.zones = HeartZoneClock()
        body.figures = nil
        body.heartRider = nil
        return RunDraft(deviceID: deviceID, revision: revision, updatedAt: updatedAt, body: body)
    }
}
