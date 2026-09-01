import Foundation

/// A webhook delivery the receiver could not turn into a workout ID.
public struct ArchivedBody: Sendable, Equatable {
    public let receivedAt: Date
    public let reason: String
    public let body: Data
    /// A deliberately narrow allowlist of headers — see `safeHeaders`.
    public let headers: [String: String]

    public init(receivedAt: Date, reason: String, body: Data, headers: [String: String]) {
        self.receivedAt = receivedAt
        self.reason = reason
        self.body = body
        self.headers = headers
    }

    public var bodyText: String { String(decoding: body, as: UTF8.self) }
}

/// Keeps webhook bodies that could not be parsed.
///
/// This is not diagnostics for their own sake. The webhook payload shape is
/// not part of Hevy's published API — the docs carry no webhook schema at all
/// — so Hevy can change it without a version bump, and the first sign will be
/// a delivery this server does not understand. Once the receiver answers 200,
/// Hevy never sends that workout again, and because XP is append-only there is
/// no recompute to recover it with later.
///
/// The archived body is therefore the only remaining route back to a lost
/// session: it holds the workout ID in whatever new shape Hevy has moved to,
/// so the delivery can be replayed by hand once the decoder is updated.
public protocol RawBodyArchive: Sendable {
    func archive(_ entry: ArchivedBody) async
}

extension RawBodyArchive {

    /// The only headers ever archived.
    ///
    /// An allowlist rather than a denylist, because the header that must never
    /// be written to disk is the shared secret Hevy sends on every delivery,
    /// and a denylist fails open the moment a header is renamed. `content-type`
    /// and `user-agent` are the two that help identify a changed sender;
    /// nothing else earns its place next to that risk.
    public static var safeHeaderNames: Swift.Set<String> {
        ["content-type", "user-agent"]
    }

    public static func safeHeaders(from headers: [(name: String, value: String)]) -> [String: String] {
        var safe: [String: String] = [:]
        for header in headers where safeHeaderNames.contains(header.name.lowercased()) {
            safe[header.name.lowercased()] = header.value
        }
        return safe
    }
}

/// In-memory archive. Enough for tests and for a single-process server that is
/// watched; `FileRawBodyArchive` is what survives a restart.
public actor InMemoryRawBodyArchive: RawBodyArchive {
    private(set) public var entries: [ArchivedBody] = []

    public init() {}

    public func archive(_ entry: ArchivedBody) {
        entries.append(entry)
    }
}

/// Writes each unparseable delivery to its own file.
///
/// One file per delivery rather than an appended log: the bodies are small and
/// rare, and a discrete file is what you want to hand back to a replay command
/// without having to split a stream apart first.
public struct FileRawBodyArchive: RawBodyArchive {
    private let directory: URL
    private let now: @Sendable () -> Date

    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
    }

    public func archive(_ entry: ArchivedBody) async {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        // Colons are legal on APFS but awkward in shell arguments, and these
        // filenames exist to be passed to a replay command by hand.
        let stamp = formatter.string(from: entry.receivedAt).replacingOccurrences(of: ":", with: "-")

        let payload: [String: Any] = [
            "receivedAt": formatter.string(from: entry.receivedAt),
            "reason": entry.reason,
            "headers": entry.headers,
            "body": entry.bodyText
        ]

        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            let data = try JSONSerialization.data(
                withJSONObject: payload,
                options: [.prettyPrinted, .sortedKeys]
            )
            try data.write(to: directory.appendingPathComponent("\(stamp)-\(UUID().uuidString).json"))
        } catch {
            // Deliberately swallowed. This runs on the failure path of a
            // request that is already being answered, and a filesystem fault
            // here must not also take down the receiver — that would turn one
            // lost session into every session. The failure is still loud via
            // the ingest ledger and the log.
        }
    }
}
