import Foundation
import IronroadCore

/// A workout whose heart rate is kept on this iPhone, without the readings
/// themselves, so that a list of a hundred is read at once.
public struct HeartRide: Codable, Sendable, Equatable, Identifiable {
    public let runID: UUID
    public let activity: ActivityType
    public let isIndoor: Bool
    public let startedAt: Date
    /// From START to the end, pauses and all.
    public let raceSeconds: Double
    public let activeSeconds: Double
    /// In race time.
    public let pauses: [ClosedRange<Double>]
    public let averageBeats: Double
    /// Its result on the server, by which the Log deletes it. Nil until the server has it.
    public internal(set) var activityID: String?
    /// How its own race by heart rate ended. Nil where there was none, and in a file that an older app wrote.
    public internal(set) var wonBy: RaceWinner?

    public var id: UUID { runID }
    public var kind: WorkoutRecordingKind { .init(activity: activity, isIndoor: isIndoor) }
    /// False for one that is kept only because its race was lost before that.
    public var canBeRaced: Bool { activeSeconds >= HeartTrace.leastSeconds }
}

/// The heart rate of workouts done with this iPhone, every reading, so that one can
/// be raced later (Ollie, 29 December 2026). It is on the iPhone alone: in no
/// backup, on no server, and in nothing that is sent.
///
/// Each workout has two files, both named after it: the readings, a line for each as it
/// comes, and what `HeartRide` says of it, written when it is saved. Readings with
/// nothing beside them are of the workout in hand, or of one that was never saved.
///
/// No workout waits or fails for this. What cannot be written is one that nobody can race.
public struct HeartTraceFiles: Sendable {
    /// Of each player.
    static let most = 100

    private let folder: URL
    private var disk: FileManager { .default }

    /// - Parameter folder: every player's files, as in `PlayerTraces.folder`.
    public init(folder: URL = PlayerTraces.folder) { self.folder = folder.appendingPathComponent("HeartRides", isDirectory: true) }

    // MARK: - The workout in hand

    /// At START. What is left of one that was never saved goes.
    public func begin(scope: String) {
        let saved = Set(names(scope, ending: Self.rideEnding))
        for name in names(scope, ending: Self.readingsEnding) where !saved.contains(name) { remove(name, scope) }
    }

    /// As it comes. A workout is kept whole when the app is closed and opened again.
    public func add(_ reading: HeartTrace.Reading, to runID: UUID, scope: String) {
        guard reading.isOne, let line = try? JSONEncoder().encode(reading) + Self.newLine else { return }
        let url = url(Self.name(runID), Self.readingsEnding, scope)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? OutOfBackups.makeFolder(mine(scope))
            try? line.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// At Save. One that nobody could be raced on goes, unless it was a race itself, and so does the oldest of too many.
    public func keep(_ run: RunBody, until end: Date, wonBy: RaceWinner? = nil, scope: String) {
        let name = Self.name(run.runID)
        var trace = HeartTrace(readings: readings(name, scope), pauses: [], raceSeconds: 0)
        trace.follow(run.clock, until: end)
        guard trace.canBeRaced || wonBy != nil, let beats = trace.averageBeats else { return remove(name, scope) }
        write(HeartRide(runID: run.runID, activity: run.activity, isIndoor: run.isIndoor, startedAt: run.clock.startedAt, raceSeconds: trace.raceSeconds,
                        activeSeconds: run.clock.activeSeconds(at: end), pauses: trace.pauses, averageBeats: beats, wonBy: wonBy), scope)
        for old in rides(scope: scope).dropFirst(Self.most) { remove(old.runID, scope: scope) }
    }

    /// What the server calls it.
    public func name(_ runID: UUID, _ activityID: String, scope: String) {
        guard var ride = ride(Self.name(runID), scope), ride.activityID != activityID else { return }
        ride.activityID = activityID
        write(ride, scope)
    }

    // MARK: - Those that are kept

    /// The newest first.
    public func rides(scope: String) -> [HeartRide] {
        names(scope, ending: Self.rideEnding).compactMap { ride($0, scope) }.sorted { $0.startedAt > $1.startedAt }
    }

    /// Nil when its readings are gone.
    public func trace(of ride: HeartRide, scope: String) -> HeartTrace? {
        let readings = readings(Self.name(ride.runID), scope)
        return readings.isEmpty ? nil : HeartTrace(readings: readings, pauses: ride.pauses, raceSeconds: ride.raceSeconds)
    }

    /// What has been heard of the workout in hand, after the app was closed.
    public func readings(of runID: UUID, scope: String) -> [HeartTrace.Reading] { readings(Self.name(runID), scope) }

    /// The heart of one that is kept here. Nil when it is gone.
    public func trace(ofRun runID: UUID, scope: String) -> HeartTrace? { ride(Self.name(runID), scope).flatMap { trace(of: $0, scope: scope) } }

    /// Who won the races by heart rate before `start`, of one kind. Those by how far have a score of their own, on the server.
    public func score(_ kind: WorkoutRecordingKind, before start: Date, scope: String) -> GhostScore {
        let won = rides(scope: scope).filter { $0.kind == kind && $0.startedAt < start.addingTimeInterval(-1) }.compactMap(\.wonBy)
        return GhostScore(ghost: won.count { $0 == .ghost }, you: won.count { $0 == .you })
    }

    // MARK: - Taking away

    /// Discarded, or never to be taken by the server.
    public func remove(_ runID: UUID, scope: String) { remove(Self.name(runID), scope) }

    /// Deleted from the Log.
    public func remove(activityID: String, scope: String) {
        for ride in rides(scope: scope) where ride.activityID == activityID { remove(ride.runID, scope: scope) }
    }

    // MARK: - Files

    private static let readingsEnding = "jsonl", rideEnding = "json", newLine = Data([UInt8(ascii: "\n")])

    private static func name(_ runID: UUID) -> String { runID.uuidString.lowercased() }

    /// Named after the player, so that `PlayerTraces` finds it when they leave.
    private func mine(_ scope: String) -> URL { folder.appendingPathComponent(PlayerTraces.token(scope), isDirectory: true) }

    private func url(_ name: String, _ ending: String, _ scope: String) -> URL { mine(scope).appendingPathComponent(name + "." + ending) }

    private func names(_ scope: String, ending: String) -> [String] {
        ((try? disk.contentsOfDirectory(atPath: mine(scope).path)) ?? []).filter { $0.hasSuffix("." + ending) }.map { String($0.dropLast(ending.count + 1)) }
    }

    /// A line half written, as when the app was closed in the middle of it, is left out.
    private func readings(_ name: String, _ scope: String) -> [HeartTrace.Reading] {
        guard let data = try? Data(contentsOf: url(name, Self.readingsEnding, scope)) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(HeartTrace.Reading.self, from: $0) }
    }

    private func ride(_ name: String, _ scope: String) -> HeartRide? {
        (try? Data(contentsOf: url(name, Self.rideEnding, scope))).flatMap { try? JSONDecoder().decode(HeartRide.self, from: $0) }
    }

    private func write(_ ride: HeartRide, _ scope: String) {
        try? OutOfBackups.makeFolder(mine(scope))
        try? JSONEncoder().encode(ride).write(to: url(Self.name(ride.runID), Self.rideEnding, scope),
                                              options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ name: String, _ scope: String) {
        for ending in [Self.rideEnding, Self.readingsEnding] { try? disk.removeItem(at: url(name, ending, scope)) }
    }
}
