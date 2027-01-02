import Foundation

/// What the backup of an iPhone, an iPad or a Watch is not to have. Most backups
/// are in iCloud, and Apple lets no app keep health information there (App
/// Review Guideline 5.1.3). So whatever the apps keep that came from Apple Health,
/// or says something of the player's body, is in a folder that iOS leaves out:
/// weight, sleep, heart rate, workouts, and how far and how fast they went.
///
/// One thing is in a backup all the same: a finished workout that nobody has sent
/// (`LiveWorkoutFiles`, "The copy a backup has"). `BackupListTests` names every
/// place the apps write to, in or out, and why.
public enum OutOfBackups {
    /// Made by builds that did not tell iOS to leave them out.
    static let olderFolders = ["ReadSnapshots", "NotificationHistory", "BodyMassIntents", "RunsToRace", "Train/Machines"]

    /// Makes the folder if there is none, and has iOS leave it out with all that is
    /// put in it later. A mark on a file goes each time the file is written again.
    public static func makeFolder(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try leaveOut(folder)
    }

    /// At each launch, so that the next backup is without what an older build
    /// left here, whether or not it is ever written again.
    public static func leaveOutOlderFolders(in folder: URL) {
        for name in olderFolders { try? leaveOut(folder.appendingPathComponent(name, isDirectory: true)) }
    }

    /// Throws when there is no such folder.
    private static func leaveOut(_ folder: URL) throws {
        #if canImport(Darwin)
            var folder = folder, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        #endif
    }
}

/// Four things of the body that a device keeps beside its settings: the last Energy
/// changes, which say when the player slept, the heart rates the zones go by, how far
/// each gym machine had counted, and when the last workout ended. Older builds had the
/// first three among the settings, and a backup has all of those.
public final class BodyFigures {
    /// Goes with one generation of the connection, and is read with no other.
    public static let energy = "energy"
    /// The gym machines near this device, whoever trains on them.
    public static let machines = "machines"
    /// Named after the player, so that `PlayerTraces` finds it when they leave.
    public static func heart(of scope: String) -> String { "heart-" + PlayerTraces.token(scope) }
    /// The end of the newest workout after which the icon's runs to race were read, named as `heart` is.
    public static func racedAfter(of scope: String) -> String { "raced-after-" + PlayerTraces.token(scope) }

    private let folder: URL
    /// The zones ask with every heartbeat.
    private var read: [String: Data] = [:]

    /// - Parameter folder: every player's files, as in `PlayerTraces.folder`.
    public init(folder: URL) { self.folder = folder.appendingPathComponent("BodyFigures", isDirectory: true) }

    /// Nil when there is none, and before the first unlock after a restart.
    public func data(_ name: String) -> Data? {
        if let data = read[name] { return data }
        let data = try? Data(contentsOf: file(name))
        read[name] = data
        return data
    }

    /// False when it is not on the disk. It is right until the app closes, all the same.
    @discardableResult
    public func set(_ data: Data, _ name: String) -> Bool {
        read[name] = data
        do {
            try OutOfBackups.makeFolder(folder)
            try data.write(to: file(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    public func remove(_ name: String) {
        read[name] = nil
        try? FileManager.default.removeItem(at: file(name))
    }

    /// Whoever clears a player's files (`PlayerTraces`) clears them under this.
    public func readAgain() { read = [:] }

    /// Moves what an older build left among the settings, or its backup brought to
    /// a new device. Nothing goes from there before it is in its file.
    ///
    /// - Parameter names: What each setting is called here, by its key.
    /// - Parameter prefix: Of the settings that end in the player whose heart it is.
    public func takeOver(from defaults: UserDefaults, names: [String: String], heartOf prefix: String) {
        for (key, value) in defaults.dictionaryRepresentation() {
            guard let name = names[key] ?? (key.hasPrefix(prefix) ? Self.heart(of: String(key.dropFirst(prefix.count))) : nil) else { continue }
            if let data = value as? Data, !set(data, name) { continue }
            defaults.removeObject(forKey: key)
        }
    }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name + ".json") }
}
