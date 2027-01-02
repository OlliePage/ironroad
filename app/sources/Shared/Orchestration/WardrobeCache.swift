import Foundation
import IronroadCore
#if canImport(CryptoKit)
import CryptoKit
#endif

/// One instance per signed-in player and bundled edition of the wardrobe. A screen
/// only reads verified layers. Preparing an outfit happens separately, ahead of use.
actor WardrobeCache {
    private static let layerSizes = 1...2_097_152

    enum Fault: Error { case invalidCatalogue, missingLayer, incorrectData, capacity, retired }

    /// The transport receives no player, level, pose, item name or credentials.
    struct Request: Sendable, Hashable {
        let path: String
        let bytes: Int

        /// For a streaming transport such as URLSession.AsyncBytes. Stop at the
        /// first excess byte, including when no Content-Length was supplied.
        func read<S: AsyncSequence>(_ stream: S) async throws -> Data where S.Element == UInt8 {
            var result = Data(capacity: bytes)
            for try await byte in stream {
                guard result.count < bytes else { throw Fault.incorrectData }
                result.append(byte)
            }
            guard result.count == bytes else { throw Fault.incorrectData }
            return result
        }
    }

    typealias Fetch = @Sendable (Request) async throws -> Data
    typealias PoseReady = @Sendable (String) async -> Void

    private struct Entry: Decodable, Sendable, Hashable {
        let sha256: String
        let bytes: Int
        let item: String?
        var name: String { sha256 + ".png" }

        func verify(_ data: Data) throws {
            guard data.count == bytes, digest(data) == sha256 else { throw Fault.incorrectData }
        }
    }

    private struct Catalogue: Decodable {
        let schema: Int
        let bookSHA256: String
        let files: [String: Entry]
    }

    private let book: BodyArtBook
    private let files: [String: Entry]
    private let bundled: URL
    private let objects: URL
    private let byteLimit: Int
    private var pins: URL { objects.deletingLastPathComponent().appendingPathComponent("current.json") }
    private var recency = [String]()
    private var pending: (id: UUID, objects: [String: Entry], online: Bool, work: Task<Void, Error>)?
    private let lifetime = Lifetime()

    /// Both JSON files come from the app bundle. Only the PNGs are fetched.
    init(local: URL, player: String, root: URL = PlayerTraces.folder, byteLimit: Int = 20 * 1_024 * 1_024) throws {
        guard !player.isEmpty, player != RecoveryEnergyScopeIdentity.unconfigured else { throw Fault.retired }
        let base = local.appendingPathComponent("own-body", isDirectory: true)
        let raw = try Data(contentsOf: base.appendingPathComponent("book.json"))
        let index = try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: local.appendingPathComponent("wardrobe.json")))
        guard index.schema == 1, index.bookSHA256 == Self.digest(raw) else { throw Fault.invalidCatalogue }
        let book = try JSONDecoder().decode(BodyArtBook.self, from: raw)
        guard Set(book.allFiles) == Set(index.files.keys), index.files.allSatisfy({ path, entry in
            let parts = path.components(separatedBy: "/")
            return parts.count == 2 && parts.allSatisfy { !$0.isEmpty && $0 != ".." && $0 != "." }
                && path.hasSuffix(".png") && Self.layerSizes.contains(entry.bytes)
                && entry.sha256.utf8.count == 64 && entry.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }) else { throw Fault.invalidCatalogue }
        self.book = book
        files = index.files
        bundled = base
        self.byteLimit = byteLimit
        objects = root.appendingPathComponent("Wardrobe", isDirectory: true)
            .appendingPathComponent(PlayerTraces.token(player), isDirectory: true)
            .appendingPathComponent("objects", isDirectory: true)
    }

    nonisolated var availablePoses: Set<String> { Set(book.pictures.keys) }

    /// Always offline. If this throws, keep the last complete image or use the
    /// bundled stand-in. Never mix layers from two sets of clothes.
    func layers(_ pose: String, of body: OwnBody) throws -> [Data] {
        try selection(pose, of: body).map { file, entry in
            let url = entry.item == nil ? bundled.appendingPathComponent(file) : objects.appendingPathComponent(entry.name)
            return try Self.read(url, entry)
        }
    }

    /// A friend's preview stays in memory. A private opponent can race again
    /// offline, using spare room in this account's cache and no outfit pins.
    func preview(_ pose: String, of body: OwnBody, forRace: Bool = false, fetch: Fetch) async throws -> [Data] {
        var layers = [Data]()
        let selected = try selection(pose, of: body)
        var downloaded = [String: Data]()
        for (path, entry) in selected {
            try Task.checkCancellation()
            if entry.item == nil {
                layers.append(try Self.read(bundled.appendingPathComponent(path), entry))
            } else if let local = try? Self.read(objects.appendingPathComponent(entry.name), entry) {
                layers.append(local)
            } else {
                let data = try await fetch(Request(path: "objects/" + entry.name, bytes: entry.bytes))
                try Task.checkCancellation()
                try lifetime.whileOpen { try entry.verify(data) }
                if forRace { downloaded[entry.name] = data }
                layers.append(data)
            }
        }
        if !downloaded.isEmpty {
            try Task.checkCancellation()
            try lifetime.whileOpen {
                // A player download may have started while the opponent was
                // loading. Keep space for it as well as the saved outfit.
                var wanted = pending?.objects ?? [:]
                for (_, entry) in selected where entry.item != nil { wanted[entry.name] = entry }
                // Even a full cache can show the verified pose for this race.
                guard (try? reserve(wanted, protecting: savedOutfit())) != nil else { return }
                for (name, data) in downloaded {
                    try? data.write(to: objects.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
            }
        }
        return layers
    }

    /// Pass the complete set of poses to retain on this device, in priority order.
    /// Until every layer is ready, keep the previous outfit available offline.
    func prepare(_ poses: [String], of body: OwnBody, fetch: Fetch? = nil) async throws {
        try await prepare(poses, of: body, poseReady: nil, fetch: fetch)
    }

    func prepare(_ poses: [String], of body: OwnBody, poseReady: PoseReady?, fetch: Fetch?) async throws {
        try Task.checkCancellation()
        guard !poses.isEmpty else { throw Fault.invalidCatalogue }
        var wanted = [String: Entry](), order = [String]()
        var outfits = [(pose: String, objects: Set<String>)]()
        for pose in poses {
            var objects = Set<String>()
            for (file, entry) in try selection(pose, of: body) {
                if entry.item == nil {
                    _ = try Self.read(bundled.appendingPathComponent(file), entry)
                } else {
                    objects.insert(entry.name)
                    if wanted.updateValue(entry, forKey: entry.name) == nil { order.append(entry.name) }
                }
            }
            outfits.append((pose, objects))
        }
        // The first online refresh can overtake an offline launch check. It
        // must have a chance to fetch layers the check alone cannot supply.
        if let pending, pending.objects == wanted, !pending.work.isCancelled, pending.online || fetch == nil {
            try await pending.work.value
            try Task.checkCancellation()
            return
        }
        pending?.work.cancel()
        let id = UUID()
        let work = Task {
            try Task.checkCancellation()
            let previous = savedOutfit()
            try lifetime.whileOpen { try reserve(wanted, protecting: previous) }
            var verified = Set<String>(), waiting = outfits[...]
            var missing = false
            func announceReadyPoses() async throws {
                guard let poseReady else { return }
                while let next = waiting.first, next.objects.isSubset(of: verified) {
                    waiting = waiting.dropFirst()
                    await poseReady(next.pose)
                    try Task.checkCancellation()
                }
            }
            try await announceReadyPoses()
            for name in order {
                try Task.checkCancellation()
                guard let entry = wanted[name] else { throw Fault.invalidCatalogue }
                let file = objects.appendingPathComponent(name)
                if (try? Self.read(file, entry)) == nil {
                    guard let fetch else { throw Fault.missingLayer }
                    // A missing object invalidates only poses that need it.
                    // Keep preparing independent poses and leave the old pins intact.
                    let data: Data
                    do {
                        data = try await fetch(Request(path: "objects/" + name, bytes: entry.bytes))
                    } catch Fault.missingLayer {
                        missing = true
                        waiting.removeAll { $0.objects.contains(name) }
                        try await announceReadyPoses()
                        continue
                    }
                    try Task.checkCancellation()
                    try entry.verify(data)
                    try lifetime.whileOpen {
                        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    }
                }
                verified.insert(name)
                try await announceReadyPoses()
            }
            try Task.checkCancellation()
            guard !missing else { throw Fault.missingLayer }
            let worn = Set(order)
            if worn != previous {
                let current = try JSONEncoder().encode(Outfit(worn))
                try lifetime.whileOpen {
                    try current.write(to: pins, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
            }
            recency.removeAll { worn.contains($0) }
            recency.append(contentsOf: order)
        }
        pending = (id, wanted, fetch != nil, work)
        defer { if pending?.id == id { pending = nil } }
        try await withTaskCancellationHandler {
            try await work.value
        } onCancel: { work.cancel() }
    }

    /// Call before PlayerTraces.clear on sign-out. An in-flight reply cannot
    /// create a folder again after the player's data has gone.
    func retire() {
        stopWrites()
        pending?.work.cancel()
        pending = nil
    }

    /// Files can be cleared by a synchronous sign-out. Shut the write gate
    /// before it does so, even when an offline preparation is already on the actor.
    nonisolated func stopWrites() { lifetime.close() }

    private final class Lifetime: @unchecked Sendable {
        private let lock = NSLock()
        private var open = true

        func whileOpen<T>(_ operation: () throws -> T) throws -> T {
            try lock.withLock {
                guard open else { throw Fault.retired }
                return try operation()
            }
        }

        func close() { lock.withLock { open = false } }
    }

    private func selection(_ pose: String, of body: OwnBody) throws -> [(String, Entry)] {
        try lifetime.whileOpen {}
        guard let paths = book.files(for: pose, of: body), !paths.isEmpty else { throw Fault.invalidCatalogue }
        let fitted = Set(body.worn.values.map { book.fit(for: $0) })
        return try paths.map { path in
            guard let entry = files[path], entry.item.map({ fitted.contains($0) }) ?? true
            else { throw Fault.invalidCatalogue }
            return (path, entry)
        }
    }

    private static func read(_ file: URL, _ entry: Entry) throws -> Data {
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true else { throw Fault.missingLayer }
        guard info.fileSize == entry.bytes else { throw Fault.incorrectData }
        let data = try Data(contentsOf: file)
        try entry.verify(data)
        return data
    }

    /// The last complete outfit survives a cold start. Until a new set can be
    /// verified, unreadable or missing pins protect every object on disk.
    private struct Outfit: Codable, Equatable {
        let names: [String]
        let checksum: String

        init(_ names: Set<String>) {
            self.names = names.sorted()
            checksum = digest(Data(self.names.joined(separator: "\n").utf8))
        }
    }

    private func savedOutfit() -> Set<String>? {
        guard let size = try? pins.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576,
              let bytes = try? Data(contentsOf: pins), let outfit = try? JSONDecoder().decode(Outfit.self, from: bytes),
              outfit == Outfit(Set(outfit.names)) else { return nil }
        return Set(outfit.names)
    }

    /// Limit the total PNG bytes on disk. A piece used by both outfits costs
    /// space once. Files worn earlier in this session are evicted last.
    private func reserve(_ wanted: [String: Entry], protecting worn: Set<String>?) throws {
        try OutOfBackups.makeFolder(objects.deletingLastPathComponent())
        try FileManager.default.createDirectory(at: objects, withIntermediateDirectories: true)
        let disk = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        var needed = wanted.values.reduce(0) { $0 + $1.bytes }, spare = [String: Int]()
        for file in try disk.contentsOfDirectory(at: objects, includingPropertiesForKeys: Array(keys)) {
            let name = file.lastPathComponent
            guard name.wholeMatch(of: #/[0-9a-f]{64}\.png/#) != nil else { continue }
            let info = try file.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true, let bytes = info.fileSize else { throw Fault.incorrectData }
            if wanted[name] == nil {
                if worn?.contains(name) ?? true { needed += bytes } else { spare[name] = bytes }
            }
        }
        guard needed <= byteLimit else { throw Fault.capacity }
        var total = needed + spare.values.reduce(0, +)
        let oldest = Set(spare.keys).subtracting(recency).sorted() + recency
        for name in oldest where total > byteLimit {
            guard let bytes = spare[name] else { continue }
            try disk.removeItem(at: objects.appendingPathComponent(name))
            total -= bytes
            recency.removeAll { $0 == name }
        }
    }

    private static func digest(_ data: Data) -> String {
        #if canImport(CryptoKit)
        CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        IronroadCore.SHA256.hexDigest(Array(data))
        #endif
    }
}

#if canImport(Darwin)
extension WardrobeCache {
    /// The app supplies the static artwork root. Never accept a server-provided
    /// download URL, or send a player's sign-in to the artwork host.
    final class Transport: Sendable {
        struct TemporaryResponse: Error {}

        private let base: URL
        private let session: URLSession

        init(base: URL, protocolClass: URLProtocol.Type? = nil, patience: TimeInterval = 15) throws {
            guard base.scheme == "https", let host = base.host, !host.isEmpty, base.baseURL == nil,
                  base.user == nil, base.password == nil, base.query == nil, base.fragment == nil
            else { throw URLError(.badURL) }
            self.base = base
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.urlCredentialStorage = nil
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.timeoutIntervalForRequest = patience
            config.timeoutIntervalForResource = patience * 2
            if let protocolClass { config.protocolClasses = [protocolClass] }
            session = URLSession(configuration: config, delegate: Anonymous(), delegateQueue: nil)
        }

        deinit { session.invalidateAndCancel() }

        func fetch(_ object: Request) async throws -> Data {
            guard object.path.wholeMatch(of: #/objects/[0-9a-f]{64}\.png/#) != nil,
                  WardrobeCache.layerSizes.contains(object.bytes) else { throw Fault.invalidCatalogue }
            try Task.checkCancellation()
            let url = base.appendingPathComponent(object.path)
            var request = URLRequest(url: url)
            request.httpShouldHandleCookies = false
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            let (stream, response) = try await session.bytes(for: request)
            let task = stream.task
            return try await withTaskCancellationHandler {
                defer { task.cancel() }
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, http.url == url else { throw URLError(.badServerResponse) }
                if http.statusCode == 404 || http.statusCode == 410 { throw Fault.missingLayer }
                if [500, 502, 503, 504].contains(http.statusCode) { throw TemporaryResponse() }
                guard http.statusCode == 200,
                      http.expectedContentLength == -1 || http.expectedContentLength == Int64(object.bytes),
                      (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
                else { throw URLError(.badServerResponse) }
                let data = try await object.read(stream)
                try Task.checkCancellation()
                return data
            } onCancel: { task.cancel() }
        }

        private final class Anonymous: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest) async -> URLRequest? {
                // Refusing the new address alone still lets a redirect send a body.
                task.cancel()
                return nil
            }

            func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
                -> (URLSession.AuthChallengeDisposition, URLCredential?) {
                challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                    ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
            }

            func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge) async
                -> (URLSession.AuthChallengeDisposition, URLCredential?) {
                await urlSession(session, didReceive: challenge)
            }
        }
    }
}
#endif
