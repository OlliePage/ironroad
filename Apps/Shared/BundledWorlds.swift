import Foundation

/// The server keys that shipped inside this build, so choosing Prod or Dev is
/// the whole of setup.
///
/// Pasting credentials into a game is not something a person should have to
/// do (Ollie, 2026-09-07). They are written once on the Mac that builds the
/// app, in `Secrets/worlds.json`, which is gitignored — this repository has a
/// public page mirror and is worked on by agents, so a key in a tracked file
/// would be a key in public. `tools/connection/embed_world_credentials.sh`
/// copies that file into the app bundle at build time.
///
/// **What this trades away.** Anyone holding the built app holds these keys.
/// That is deliberate for a personal app on a personal phone, and it is why
/// the file is never committed and never logged. It is not a pattern to copy
/// into anything with more than one user.
///
/// A build made without the file has no stored credentials at all: every
/// method here answers nil, and Settings asks for them exactly as it did
/// before. Nothing depends on this existing.
public enum BundledWorlds {

    /// The bundle resource the build script writes. Absent on a machine
    /// without `Secrets/worlds.json`.
    public static let resourceName = "BundledWorlds"

    private struct File: Decodable {
        let version: Int
        let worlds: [String: Stored]
    }

    private struct Stored: Decodable {
        let urlString: String
        let readKey: String
        let appWriteKey: String?
        let notificationWriteKey: String?
    }

    /// Read once. The file cannot change while the app is running, and
    /// re-reading it on every keystroke in Settings would be silly.
    private static let loaded: [String: ServerWorldCredentials] = load(from: .main)

    public static func credentials(for world: ServerWorld) -> ServerWorldCredentials? {
        if let exact = loaded[world.id] { return exact }
        // A build made before the Prod/Dev rename wrote the old ids.
        for legacy in world.legacyStorageIDs {
            if let found = loaded[legacy] { return found }
        }
        return nil
    }

    /// Whether this build carries any stored keys, so Settings can say so
    /// rather than leaving someone wondering why the fields filled
    /// themselves.
    public static var isAvailable: Bool { !loaded.isEmpty }

    /// Separated from `loaded` so tests can read a fixture bundle instead of
    /// the app's own.
    static func load(from bundle: Bundle) -> [String: ServerWorldCredentials] {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data),
              file.version == 1
        else { return [:] }

        return file.worlds.compactMapValues { stored in
            let url = stored.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            let readKey = stored.readKey.trimmingCharacters(in: .whitespacesAndNewlines)
            // The same two rules the setup code enforces: keys that would
            // travel in clear text, or an entry that could not read
            // anything, are worse than no entry at all.
            guard url.lowercased().hasPrefix("https://"), !readKey.isEmpty else {
                return nil
            }
            return ServerWorldCredentials(
                urlString: url,
                readKey: readKey,
                appWriteKey: stored.appWriteKey?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                notificationWriteKey: stored.notificationWriteKey?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            )
        }
    }
}
