import Foundation
import IronroadCore

/// What one player left on a device, found and cleared so that a different
/// person who signs in there starts clean.
///
/// Nothing lists a player's files and settings. Each is named after their
/// `ConnectionSettings.accountScope`, in full or in one of two short forms, and
/// is found by that, so what a later build keeps is found as well.
/// `PlayerFileNameScanTests` keeps the names to one place.
public struct PlayerTraces {
    /// The app's own folder in Application Support.
    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad", isDirectory: true)
    }

    /// Older builds kept a walk nobody had answered under this name for any player.
    public static let anyPlayersWalk = "ironroad.journey.pendingSpend"
    /// Every player's lamp rub on this Watch that waits for the server's answer (`WatchLampRitualStore`).
    public static let waitingRubs = "ironroad.lampRelay.outstandingByScope.v1"
    /// Copies of what the server said, some named after more than the scope.
    static let copies = "ReadSnapshots"
    static let workouts = "Train"
    /// Inside it, the copies that iOS backs up (`LiveWorkoutFiles`).
    public static let toSend = "ToSend"
    /// Beside them, what was written down for mending the app: this device's trial record, its Watch's,
    /// the copy on its way from the Watch, and what the last machines sent (`TrialRecordFile`,
    /// `WatchTrialRecordSending`, `MachineRawLogFile`). None of it says whose workout it was.
    static let trialRecords = ["Ironroad trial record.txt", "Ironroad trial record from the Watch.txt", "Trial record for the iPhone", "Machines"]

    private let folder: URL
    private let defaults: UserDefaults
    private var disk: FileManager { .default }

    public init(folder: URL = PlayerTraces.folder, defaults: UserDefaults = .standard) {
        self.folder = folder
        self.defaults = defaults
    }

    // MARK: - The names

    /// The short form that Energy's, Health's and the diaries' files are named by.
    public static func token(_ scope: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in scope.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private static func digest(_ scope: String) -> String { SHA256.hexDigest(Array(scope.utf8)) }

    private static func names(_ name: String, _ scope: String) -> Bool {
        [digest(scope), token(scope), scope].contains { name.range(of: $0, options: .literal) != nil }
    }

    // MARK: - Asking

    /// Whether anything of theirs is still to be sent: a workout or a routine
    /// from TRAIN, a walk, or an answer still awaited by Health, a lamp or a mix.
    public func holdsUnsent(_ scope: String) -> Bool {
        if holdsUnsentWorkout(scope) { return true }
        if defaults.dictionaryRepresentation().keys.contains(where: {
            $0 == Self.anyPlayersWalk || $0.hasPrefix(Self.anyPlayersWalk) && Self.names($0, scope)
        }) { return true }
        return files(of: scope).contains { url in
            guard url.pathExtension == "json", let data = try? Data(contentsOf: url),
                  let kept = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return kept.contains { name, value in
                if name.lowercased().contains("outbox") {
                    return (value as? [String: Any])?.isEmpty == false || (value as? [Any])?.isEmpty == false
                }
                return name == "request" && !(value is NSNull)
            }
        }
    }

    /// TRAIN's files that are the only copy of something: the workout in
    /// progress, finished lifts and runs, and changed routines (`LiveWorkoutFiles`).
    private func holdsUnsentWorkout(_ scope: String) -> Bool {
        let train = folder.appendingPathComponent(Self.workouts, isDirectory: true)
        func names(in folder: URL) -> [String] {
            (try? disk.contentsOfDirectory(atPath: folder.appendingPathComponent(Self.digest(scope), isDirectory: true).path)) ?? []
        }
        // On an iPhone filled from a backup the copies are all there is.
        if !names(in: train.appendingPathComponent(Self.toSend, isDirectory: true)).isEmpty { return true }
        return names(in: train).contains { name in
            name == "draft.json" || ["unsent-", "run-", "routine-"].contains { name.hasPrefix($0) }
        }
    }

    // MARK: - Clearing

    /// Clears everything of theirs. False if something would not go, which is
    /// a reason to try again when the app next opens.
    ///
    /// - Parameter keepingUnsent: For a device that cannot ask first. A workout
    ///   nobody has sent, and a lamp rub with no answer yet, then stay under
    ///   their own player's name, where nobody else sees them.
    /// - Parameter withTrialRecords: For a deleted account, of which nothing may
    ///   be left. They hold times and distances of workouts and no player, so
    ///   nobody can tell theirs apart, and they all go.
    @discardableResult
    public func clear(_ scope: String, keepingUnsent: Bool = false, withTrialRecords: Bool = false) -> Bool {
        guard scope != RecoveryEnergyScopeIdentity.unconfigured else { return true }
        for (key, value) in defaults.dictionaryRepresentation() {
            if Self.names(key, scope) {
                defaults.removeObject(forKey: key)
            } else if !(keepingUnsent && key == Self.waitingRubs), let rest = Self.rest(of: value, without: scope) {
                defaults.set(rest, forKey: key)
            }
        }
        let keeps = keepingUnsent && holdsUnsentWorkout(scope)
        var isClear = true, leaving = files(of: scope)
        if keeps { leaving.removeAll { [Self.workouts, Self.toSend].contains($0.deletingLastPathComponent().lastPathComponent) } }
        if withTrialRecords { leaving += trialRecordFiles }
        for url in leaving {
            do {
                try disk.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                isClear = false
            }
        }
        return isClear
    }

    /// One setting can hold a part for each player, as it is or written as JSON.
    /// This is what is left of it without theirs, and nil if none of it was.
    private static func rest(of value: Any, without scope: String) -> Any? {
        if var parts = value as? [String: Any] {
            guard parts.removeValue(forKey: scope) != nil else { return nil }
            return parts
        }
        guard let data = value as? Data, says(scope, in: data), let kept = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var isFound = false
        let rest = dropping(scope, from: kept, &isFound)
        guard isFound else { return nil }
        return try? JSONSerialization.data(withJSONObject: rest)
    }

    /// `kept` without what stands under their name, and without the name in a list.
    private static func dropping(_ scope: String, from kept: Any, _ isFound: inout Bool) -> Any {
        if var parts = kept as? [String: Any] {
            if parts.removeValue(forKey: scope) != nil { isFound = true }
            for (name, part) in parts { parts[name] = dropping(scope, from: part, &isFound) }
            return parts
        }
        if let list = kept as? [Any] {
            var others: [Any] = []
            for part in list {
                if part as? String == scope { isFound = true } else { others.append(dropping(scope, from: part, &isFound)) }
            }
            return others
        }
        return kept
    }

    private var trialRecordFiles: [URL] {
        let train = folder.appendingPathComponent(Self.workouts, isDirectory: true)
        return Self.trialRecords.map { train.appendingPathComponent($0) }.filter { disk.fileExists(atPath: $0.path) }
    }

    /// Their files, and their folders whole.
    private func files(of scope: String) -> [URL] {
        guard let all = disk.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        var found: [URL] = []
        for case let url as URL in all {
            if Self.names(url.lastPathComponent, scope) {
                found.append(url)
                all.skipDescendants()
            } else if url.deletingLastPathComponent().lastPathComponent == Self.copies, Self.isCopy(url, of: scope) {
                found.append(url)
            }
        }
        return found
    }

    /// The Watch names some copies after the scope and a page together, and
    /// each says inside whose it is.
    private static func isCopy(_ url: URL, of scope: String) -> Bool {
        (try? Data(contentsOf: url)).map { says(scope, in: $0) } ?? false
    }

    /// JSON may write a slash as it is or with a backslash before it.
    private static func says(_ scope: String, in data: Data) -> Bool {
        [scope, scope.replacingOccurrences(of: "/", with: "\\/")].contains { data.range(of: Data($0.utf8)) != nil }
    }
}
