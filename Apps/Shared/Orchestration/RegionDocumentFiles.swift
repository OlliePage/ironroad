import Foundation
import IronroadCore

/// The document of the region each player is in, kept on the device. A region
/// is never made again, so it is asked for once and then drawn from here, with
/// or without a signal.
public struct RegionDocumentFiles: Sendable {
    public enum Fault: Error, Equatable {
        /// The player has moved on since the key was read: read the journey again.
        case anotherRegion
    }

    private let folder: URL

    public init(folder: URL = PlayerTraces.folder) {
        self.folder = folder.appendingPathComponent("Regions", isDirectory: true)
    }

    /// - Parameter player: `ConnectionSettings.accountScope`. `PlayerTraces`
    ///   finds the folder by it when the player leaves the device.
    public func region(
        _ key: JourneyRegionDocumentKey, of player: String, fetch: @Sendable () async throws -> Data
    ) async throws -> WorldRegion {
        let mine = folder.appendingPathComponent(PlayerTraces.token(player), isDirectory: true)
        // Both parts come from a server, and neither may name another folder.
        let name = "\(key.seed)-\(key.generatorVersion)".map { $0.isLetter || $0.isNumber || $0 == "." ? $0 : "-" }
        let file = mine.appendingPathComponent(String(name) + ".json")
        if let kept = try? Data(contentsOf: file), let region = try? Self.region(in: kept, key) { return region }

        let sent = try await fetch()
        let region = try Self.region(in: sent, key)
        // Nobody goes back to the last one, so only the newest is kept. One
        // that cannot be kept is asked for again next time.
        try? FileManager.default.removeItem(at: mine)
        try? FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        try? sent.write(to: file, options: .atomic)
        return region
    }

    private static func region(in data: Data, _ key: JourneyRegionDocumentKey) throws -> WorldRegion {
        let document = try WorldJSON.parse(String(decoding: data, as: UTF8.self))
        guard document.canonicalSHA256 == key.sha256 else { throw Fault.anotherRegion }
        return try WorldRegion(document: document)
    }
}
