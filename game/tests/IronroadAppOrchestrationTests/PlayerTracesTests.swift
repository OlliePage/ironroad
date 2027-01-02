import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("What one player leaves on a device")
struct PlayerTracesTests {
    private static let leaver = "https://one.example#credential-" + String(repeating: "ab", count: 32)
    private static let other = "https://one.example#credential-" + String(repeating: "cd", count: 32)

    /// A device's folder and settings, gone with the test.
    private final class Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PlayerTraces-" + UUID().uuidString, isDirectory: true)
        let suite = "PlayerTracesTests." + UUID().uuidString
        let defaults: UserDefaults
        var traces: PlayerTraces { PlayerTraces(folder: folder, defaults: defaults) }

        init() { defaults = UserDefaults(suiteName: suite)! }
        deinit {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }

        func write(_ path: String, _ text: String = "{}") throws {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path) }
    }

    private static func digest(_ scope: String) -> String { SHA256.hexDigest(Array(scope.utf8)) }

    /// One of each kind of name that the apps give a file.
    private static func files(_ scope: String) -> [String] {
        ["RecoveryEnergy/energy-\(PlayerTraces.token(scope)).json", "RecoveryEnergy/energy-\(PlayerTraces.token(scope)).invalid-1.json",
         "ReadSnapshots/skills-\(digest(scope)).json", "Train/\(digest(scope))/home.json", "RunsToRace/\(digest(scope))-run.json",
         "Regions/\(PlayerTraces.token(scope))/0123456789abcdef-1.1.0.json", "BodyFigures/\(BodyFigures.heart(of: scope)).json",
         "BodyFigures/\(BodyFigures.racedAfter(of: scope)).json"]
    }

    @Test("The short name is the one that files on players' phones already have")
    func token() {
        #expect(PlayerTraces.token("unconfigured") == "fe91abe6c0097b2")
    }

    @Test("Everything named after the player goes, and nobody else's")
    func clears() throws {
        let device = Device()
        for path in Self.files(Self.leaver) + Self.files(Self.other) + ["Train/Ironroad trial record.txt"] { try device.write(path) }
        for scope in [Self.leaver, Self.other] {
            device.defaults.set("fox", forKey: "ironroad.activePet." + scope)
            device.defaults.set(true, forKey: "ironroad.train.medal-ghosts.\(Self.digest(scope)).run")
        }
        device.defaults.set("coin", forKey: "ironroad.sound.phone.v1")

        #expect(device.traces.clear(Self.leaver))

        #expect(Self.files(Self.leaver).filter(device.has).isEmpty)
        #expect(!device.has("Train/\(Self.digest(Self.leaver))"))
        #expect(Self.files(Self.other).allSatisfy(device.has))
        #expect(device.has("Train/Ironroad trial record.txt"), "a player who makes way or signs out may still send it, and it names nobody")
        let kept = device.defaults.dictionaryRepresentation().keys
        #expect(!kept.contains { $0.contains(Self.leaver) || $0.contains(Self.digest(Self.leaver)) })
        #expect(device.defaults.string(forKey: "ironroad.activePet." + Self.other) == "fox")
        #expect(device.defaults.string(forKey: "ironroad.sound.phone.v1") == "coin")
        #expect(device.traces.clear(Self.leaver), "there is nothing left, which is no fault")
    }

    /// The app then says "nothing of it is left here". These hold the times of workouts and, from a machine,
    /// distances. They never say whose, so another player's go with them. All it costs them is to choose the machine again.
    @Test("With a deleted account the trial records and what the machines sent and counted go too, whoever's workouts are in them")
    func unnamed() throws {
        let device = Device()
        let records = ["Train/Ironroad trial record.txt", "Train/Ironroad trial record from the Watch.txt",
                       "Train/Trial record for the iPhone/1.txt", "Train/Machines/machine-1798394400-1.jsonl", "BodyFigures/machines.json"]
        for path in records + Self.files(Self.leaver) + Self.files(Self.other) { try device.write(path) }

        #expect(device.traces.clear(Self.leaver))
        #expect(device.traces.clear(Self.leaver, keepingUnsent: true))
        #expect(records.allSatisfy(device.has))

        #expect(device.traces.clear(Self.leaver, withUnnamed: true))
        #expect(!records.contains(where: device.has))
        #expect(Self.files(Self.other).allSatisfy(device.has))
        #expect(device.traces.clear(Self.leaver, withUnnamed: true), "there is nothing left, which is no fault")
    }

    private static let bests = "ironroad.personal-best.sheen-history.v1"

    /// The settings that hold a part for each player under one name, written as the apps write them.
    private static func shareSettings(on device: Device) throws {
        var bests = PersonalBestSheenHistory()
        for (scope, night) in [(leaver, 1.0), (other, 2.0)] {
            MorningEnergyMemory.record(.restored, at: Date(timeIntervalSince1970: night), account: scope, in: device.defaults)
            SleepRecoverySettingPolicy.update(in: device.defaults) { $0.recordTap(true, scope: scope) }
            _ = bests.claim(workoutID: "bench", hasNewBest: true, accountScope: scope)
        }
        device.defaults.set(try JSONEncoder().encode(bests), forKey: Self.bests)
        device.defaults.set(try JSONEncoder().encode([leaver: Data("theirs".utf8), other: Data("another's".utf8)]), forKey: PlayerTraces.waitingRubs)
    }

    private static func rubs(on device: Device) throws -> [String: Data] {
        let saved = try #require(device.defaults.data(forKey: PlayerTraces.waitingRubs))
        return try JSONDecoder().decode([String: Data].self, from: saved)
    }

    @Test("A setting with a part for every player loses theirs and keeps the others', a waiting lamp rub included")
    func sharedSettings() throws {
        let device = Device()
        try Self.shareSettings(on: device)
        #expect(device.traces.clear(Self.leaver))

        #expect(MorningEnergyMemory.shown(account: Self.leaver, in: device.defaults) == .init())
        #expect(MorningEnergyMemory.shown(account: Self.other, in: device.defaults).night == Date(timeIntervalSince1970: 2))
        #expect(SleepRecoverySettingPolicy(defaults: device.defaults).choices == [Self.other: true])
        #expect(try Self.rubs(on: device) == [Self.other: Data("another's".utf8)])
        let saved = try #require(device.defaults.data(forKey: Self.bests))
        var bests = try JSONDecoder().decode(PersonalBestSheenHistory.self, from: saved)
        #expect(bests.accountCount == 1 && bests.retainedWorkoutCount == 1)
        let isNews = bests.claim(workoutID: "bench", hasNewBest: true, accountScope: Self.other)
        #expect(!isNews)

        #expect(device.traces.clear(Self.leaver))
        #expect(device.defaults.data(forKey: Self.bests) == saved, "with nothing of theirs in it, it is left as it was")
    }

    @Test("A device that cannot ask keeps a lamp rub with no answer yet, and no other setting of theirs")
    func keepsRub() throws {
        let device = Device()
        try Self.shareSettings(on: device)
        #expect(device.traces.clear(Self.leaver, keepingUnsent: true))
        #expect(try Self.rubs(on: device).keys.sorted() == [Self.leaver, Self.other])
        #expect(SleepRecoverySettingPolicy(defaults: device.defaults).choices == [Self.other: true])
    }

    @Test("A copy of the server's answer that the Watch named after a page as well goes by what it says inside")
    func copies() throws {
        struct Copy: Encodable { let scope: String }
        let device = Device()
        for (name, scope) in [("theirs", Self.leaver), ("others", Self.other)] {
            let text = String(decoding: try JSONEncoder().encode(Copy(scope: scope + ":bench")), as: UTF8.self)
            try device.write("ReadSnapshots/lifts-\(name).json", text)
        }
        device.traces.clear(Self.leaver)
        #expect(!device.has("ReadSnapshots/lifts-theirs.json") && device.has("ReadSnapshots/lifts-others.json"))
    }

    @Test("What a launch with no connection keeps belongs to nobody and stays")
    func nobodys() throws {
        let device = Device()
        try device.write("RecoveryEnergy/energy-\(PlayerTraces.token(RecoveryEnergyScopeIdentity.unconfigured)).json")
        #expect(device.traces.clear(RecoveryEnergyScopeIdentity.unconfigured))
        #expect(device.has("RecoveryEnergy/energy-\(PlayerTraces.token(RecoveryEnergyScopeIdentity.unconfigured)).json"))
    }

    @Test("Something still to be sent is found, whichever file it is in", arguments: [
        ("Train/DIGEST/draft.json", "{}"), ("Train/DIGEST/unsent-1.json", "{}"), ("Train/DIGEST/run-1.json", "{}"),
        ("Train/ToSend/DIGEST/copy-run-1.json", "{}"),
        ("Train/DIGEST/routine-1.json", "{}"), ("CardioAwards/cardio-TOKEN.json", #"{"activityOutboxBySubmissionID":{"health-1":{}}}"#),
        ("PrayerAwards/prayer-TOKEN.json", #"{"outbox":[{}]}"#), ("LampRecovery/DIGEST.json", #"{"request":{"id":"1"}}"#),
    ])
    func unsent(path: String, text: String) throws {
        let device = Device()
        try device.write(Self.named(path), text)
        #expect(device.traces.holdsUnsent(Self.leaver))
        #expect(!device.traces.holdsUnsent(Self.other))
    }

    @Test("Copies, empty queues and answered questions are nothing unsent", arguments: [
        ("Train/DIGEST/home.json", "{}"), ("Train/DIGEST/starts.json", "[]"),
        ("CardioAwards/cardio-TOKEN.json", #"{"outboxByAwardID":{},"activityOutboxBySubmissionID":{}}"#),
        ("PrayerAwards/prayer-TOKEN.json", #"{"outbox":[]}"#), ("LampRecovery/DIGEST.json", #"{"request":null}"#),
    ])
    func nothingUnsent(path: String, text: String) throws {
        let device = Device()
        try device.write(Self.named(path), text)
        #expect(!device.traces.holdsUnsent(Self.leaver))
    }

    private static func named(_ path: String) -> String {
        path.replacingOccurrences(of: "DIGEST", with: digest(leaver)).replacingOccurrences(of: "TOKEN", with: PlayerTraces.token(leaver))
    }

    @Test("A walk nobody has answered is unsent, under the old name and the player's own")
    func walk() {
        for name in [PlayerTraces.anyPlayersWalk, PlayerTraces.anyPlayersWalk + "." + Self.leaver] {
            let device = Device()
            #expect(!device.traces.holdsUnsent(Self.leaver))
            device.defaults.set(Data(), forKey: name)
            #expect(device.traces.holdsUnsent(Self.leaver))
        }
    }

    @Test("A device that cannot ask keeps an unsent workout under its own player's name, and nothing else of theirs")
    func keepsWorkouts() throws {
        let device = Device()
        for path in Self.files(Self.leaver) { try device.write(path) }
        #expect(device.traces.clear(Self.leaver, keepingUnsent: true))
        #expect(Self.files(Self.leaver).filter(device.has).isEmpty, "with nothing unsent it all goes")

        let workout = ["Train/\(Self.digest(Self.leaver))/unsent-1.json", "Train/ToSend/\(Self.digest(Self.leaver))/copy-unsent-1.json"]
        for path in Self.files(Self.leaver) + workout { try device.write(path) }
        #expect(device.traces.clear(Self.leaver, keepingUnsent: true))
        #expect(workout.allSatisfy(device.has))
        #expect(!device.has("RecoveryEnergy/energy-\(PlayerTraces.token(Self.leaver)).json"))
        #expect(device.traces.clear(Self.leaver))
        #expect(!workout.contains(where: device.has) && !device.traces.holdsUnsent(Self.leaver))
    }
}
