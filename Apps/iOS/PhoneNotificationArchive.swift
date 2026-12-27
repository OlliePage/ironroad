import CryptoKit
import Foundation
import IronroadCore

/// Tray history is independent of delivery acknowledgements and workout data.
@MainActor
final class PhoneNotificationArchive {
    struct Document: Codable, Equatable {
        var entries: [ProgressionInboxItem] = []
        var readIDs: Set<String> = []
        var clearedIDs: Set<String> = []
        var pendingAcknowledgementIDs: Set<String> = []
        /// Results whose forge has yet to play here. Nil in a file saved before
        /// a player could have two devices.
        var waitingForgeIDs: Set<String>?
        /// Unread results from such a file. Their copies never said who had seen
        /// them, so the server's answer would prove nothing about another device.
        var unaskedIDs: Set<String>?
    }

    private let directory: URL?
    private var memory: [String: Document] = [:]

    init(directory: URL? = nil) { self.directory = directory }

    static func persistent() -> PhoneNotificationArchive {
        .init(directory: FileManager.default.urls(for: .applicationSupportDirectory,
            in: .userDomainMask)[0].appendingPathComponent("Ironroad/NotificationHistory"))
    }

    func load(scope: String) throws -> Document {
        guard let directory else { return memory[scope] ?? .init() }
        let url = fileURL(directory: directory, scope: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return .init() }
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        guard Set(document.entries.map(\.id)).count == document.entries.count,
              document.entries.allSatisfy({ WorkoutOutcomeIdentifiers.isValidEventID($0.id) }),
              document.readIDs.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID),
              document.clearedIDs.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID),
              document.pendingAcknowledgementIDs.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID) else {
            throw PhoneOutcomeReceiptPersistence.PersistenceError.invalidDocument
        }
        return document
    }

    func save(_ document: Document, scope: String) throws {
        guard let directory else { memory[scope] = document; return }
        // Preserve unreadable history instead of replacing it with an empty tray.
        _ = try load(scope: scope)
        let data = try JSONEncoder().encode(document)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(directory: directory, scope: scope),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func fileURL(directory: URL, scope: String) -> URL {
        let digest = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest + ".json")
    }
}
