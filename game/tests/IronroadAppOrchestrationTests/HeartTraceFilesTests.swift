import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// It stays on the iPhone, and goes with the workout it is of.
@Suite("The heart rate of workouts, kept on the iPhone")
struct HeartTraceFilesTests {
    private static let start = Date(timeIntervalSince1970: 1_798_000_000), me = "https://one.example#me", friend = "https://one.example#friend"

    private final class Phone {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HeartTraceFiles-" + UUID().uuidString, isDirectory: true)
        /// As the app has them since it was last opened.
        var files: HeartTraceFiles { HeartTraceFiles(folder: folder) }
        deinit { try? FileManager.default.removeItem(at: folder) }

        var names: [String] {
            (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .map(\.lastPathComponent).filter { $0.contains(".json") }.sorted()
        }

        func hear(_ run: RunBody, _ seconds: ClosedRange<Int>, beats: Double = 150, scope: String = HeartTraceFilesTests.me) {
            for second in seconds { files.add(.init(raceSeconds: Double(second), beats: beats), to: run.runID, scope: scope) }
        }

        /// Six minutes of it, saved.
        @discardableResult
        func ride(daysAgo: Int = 0, beats: Double = 150, scope: String = HeartTraceFilesTests.me) -> RunBody {
            let run = HeartTraceFilesTests.run(daysAgo: daysAgo)
            hear(run, 0...360, beats: beats, scope: scope)
            files.keep(run, until: run.clock.startedAt + 360, scope: scope)
            return run
        }
    }

    private static func run(daysAgo: Int = 0) -> RunBody {
        RunBody(runID: UUID(), activity: .cycling, isIndoor: true, plannedMetres: nil, startedAt: start - Double(daysAgo) * 86_400, distanceSource: .typed)
    }

    @Test("Every reading is there again after the app was closed, once, with the pause it had")
    func carriedOn() throws {
        let phone = Phone()
        var run = Self.run()
        phone.hear(run, 0...200)
        // Opened again, it is told the last one once more, and then a late one.
        phone.hear(run, 200...400, beats: 160)
        phone.files.add(.init(raceSeconds: 199.5, beats: 151), to: run.runID, scope: Self.me)
        run.clock.pause(at: Self.start + 100)
        run.clock.resume(at: Self.start + 130)
        phone.files.keep(run, until: Self.start + 400, scope: Self.me)
        let ride = try #require(phone.files.rides(scope: Self.me).first), trace = try #require(phone.files.trace(of: ride, scope: Self.me))
        #expect(ride.raceSeconds == 400 && ride.activeSeconds == 370 && ride.pauses == [100...130] && ride.activity == .cycling && ride.isIndoor)
        #expect(trace.readings.count == 402 && trace.beats(at: 200) == 150 && trace.beats(at: 201) == 160 && trace.beats(at: 199.5) == 151)
        #expect(trace.pauses == ride.pauses && trace.raceSeconds == 400 && trace.averageBeats == ride.averageBeats && trace.canBeRaced)
    }

    @Test("A line that was half written, and what is no heart rate, are left out")
    func halfWritten() throws {
        let phone = Phone(), run = Self.run()
        phone.hear(run, 0...200)
        phone.files.add(.init(raceSeconds: 201, beats: 0), to: run.runID, scope: Self.me)
        phone.files.add(.init(raceSeconds: -1, beats: 150), to: run.runID, scope: Self.me)
        let file = try #require((FileManager.default.enumerator(at: phone.folder, includingPropertiesForKeys: nil)?.allObjects as? [URL])?.first { $0.pathExtension == "jsonl" })
        try (Data(contentsOf: file) + Data(#"{"raceSec"#.utf8)).write(to: file)
        phone.files.add(.init(raceSeconds: 202, beats: 150), to: run.runID, scope: Self.me)
        phone.hear(run, 203...360)
        phone.files.keep(run, until: Self.start + 360, scope: Self.me)
        let ride = try #require(phone.files.rides(scope: Self.me).first)
        // The one after the broken line is on the same line, and goes with it.
        #expect(phone.files.trace(of: ride, scope: Self.me)?.readings.count == 201 + 158)
    }

    @Test("The score of its races is beside them, and one that was lost before five minutes counts and is nobody to race")
    func score() throws {
        let phone = Phone(), won = Self.run(daysAgo: 3), lost = Self.run(daysAgo: 2), other = Self.run(daysAgo: 1)
        phone.hear(won, 0...360)
        phone.files.keep(won, until: won.clock.startedAt + 360, wonBy: .you, scope: Self.me)
        phone.hear(lost, 0...120)
        phone.files.keep(lost, until: lost.clock.startedAt + 120, wonBy: .ghost, scope: Self.me)
        phone.hear(other, 0...360)
        phone.files.keep(other, until: other.clock.startedAt + 360, scope: Self.me)
        let kind = WorkoutRecordingKind(activity: .cycling, isIndoor: true)
        #expect(phone.files.score(kind, before: Self.start, scope: Self.me) == GhostScore(ghost: 1, you: 1))
        #expect(phone.files.score(kind, before: lost.clock.startedAt, scope: Self.me) == GhostScore(you: 1))
        #expect(phone.files.score(.init(activity: .running, isIndoor: true), before: Self.start, scope: Self.me) == GhostScore())
        #expect(phone.files.score(kind, before: Self.start, scope: Self.friend) == GhostScore())
        #expect(phone.files.rides(scope: Self.me).map(\.canBeRaced) == [true, false, true])
        #expect(phone.files.trace(ofRun: won.runID, scope: Self.me)?.readings == phone.files.readings(of: won.runID, scope: Self.me))
    }

    @Test("One that is too short, or was hardly heard, is not kept at all")
    func nobodyToRace() {
        let phone = Phone(), short = Self.run(), silent = Self.run()
        phone.hear(short, 0...299)
        phone.files.keep(short, until: Self.start + 299, scope: Self.me)
        phone.hear(silent, 0...300)
        phone.files.keep(silent, until: Self.start + 1_800, scope: Self.me)
        phone.files.keep(Self.run(), until: Self.start + 1_800, scope: Self.me)
        #expect(phone.names.isEmpty)
    }

    @Test("One that was never saved goes at the next START, and those that were saved stay")
    func neverSaved() {
        let phone = Phone(), saved = phone.ride(), left = Self.run()
        phone.hear(left, 0...10)
        #expect(phone.names.count == 3)
        phone.files.begin(scope: Self.me)
        #expect(phone.names.allSatisfy { $0.hasPrefix(saved.runID.uuidString.lowercased()) } && phone.names.count == 2)
    }

    @Test("The newest hundred are kept, the newest first")
    func most() {
        let phone = Phone()
        let runs = (0...HeartTraceFiles.most).reversed().map { phone.ride(daysAgo: $0) }
        #expect(phone.files.rides(scope: Self.me).map(\.runID) == runs.dropFirst().reversed().map(\.runID))
        #expect(phone.names.count == 2 * HeartTraceFiles.most)
    }

    @Test("Discarded, or deleted from the Log by the name the server gave it, both its files go")
    func takenAway() {
        let phone = Phone(), one = phone.ride(daysAgo: 1), other = phone.ride()
        phone.files.name(one.runID, "activity-health-a", scope: Self.me)
        phone.files.name(UUID(), "activity-health-b", scope: Self.me)
        #expect(phone.files.rides(scope: Self.me).map(\.activityID) == [nil, "activity-health-a"])
        phone.files.remove(activityID: "activity-health-b", scope: Self.me)
        #expect(phone.names.count == 4)
        phone.files.remove(activityID: "activity-health-a", scope: Self.me)
        #expect(phone.files.rides(scope: Self.me).map(\.runID) == [other.runID] && phone.names.count == 2)
        phone.files.remove(other.runID, scope: Self.me)
        #expect(phone.names.isEmpty)
    }

    @Test("Two players on one iPhone never meet, and whoever leaves takes only their own")
    func twoPlayers() {
        let phone = Phone(), mine = phone.ride(), theirs = phone.ride(scope: Self.friend)
        #expect(phone.files.rides(scope: Self.me).map(\.runID) == [mine.runID] && phone.files.rides(scope: Self.friend).map(\.runID) == [theirs.runID])
        phone.files.begin(scope: Self.friend)
        phone.files.remove(mine.runID, scope: Self.friend)
        let suite = "HeartTraceFilesTests." + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!PlayerTraces(folder: phone.folder, defaults: defaults).holdsUnsent(Self.friend), "it is no reason to ask before they leave")
        #expect(PlayerTraces(folder: phone.folder, defaults: defaults).clear(Self.friend))
        #expect(phone.files.rides(scope: Self.friend).isEmpty && phone.files.rides(scope: Self.me).count == 1 && phone.names.count == 2)
    }

    #if canImport(Darwin)
        @Test("No backup has it")
        func aBackupHasNoHeart() throws {
            let phone = Phone(), run = Self.run()
            phone.hear(run, 0...1)
            let file = try #require((FileManager.default.enumerator(at: phone.folder, includingPropertiesForKeys: nil)?.allObjects as? [URL])?.first { $0.pathExtension == "jsonl" })
            let folder = URL(fileURLWithPath: file.deletingLastPathComponent().path)
            #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    #endif

    @Test("It is for a gym bike, and for a run or a walk on a machine")
    func kinds() {
        func keeps(_ activity: ActivityType, _ isIndoor: Bool) -> Bool { WorkoutRecordingKind(activity: activity, isIndoor: isIndoor).keepsHeart }
        #expect([.cycling, .running, .walking].allSatisfy { keeps($0, true) && !keeps($0, false) } && !keeps(.rowing, true) && !keeps(.swimming, true))
    }
}
