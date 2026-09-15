import CryptoKit
import Foundation
import IronroadCore

@MainActor
protocol PhoneOutcomeReceiptPersisting {
    func load(scope: String) throws -> Set<String>
    func save(_ eventIDs: Set<String>, scope: String) throws
}

@MainActor
final class MemoryPhoneOutcomeReceiptPersistence: PhoneOutcomeReceiptPersisting {
    private var documents: [String: Set<String>] = [:]

    func load(scope: String) -> Set<String> { documents[scope] ?? [] }
    func save(_ eventIDs: Set<String>, scope: String) { documents[scope] = eventIDs }
}

/// Only rendered event IDs live here. Outcome facts remain on the server, and
/// the pending document survives process death and ordinary cache eviction.
@MainActor
final class PhoneOutcomeReceiptPersistence: PhoneOutcomeReceiptPersisting {
    private struct Document: Codable {
        let schemaVersion: Int
        let eventIDs: [String]
    }

    enum PersistenceError: Error, LocalizedError {
        case invalidDocument

        var errorDescription: String? {
            "The saved workout receipts couldn't be read. Their file has been preserved."
        }
    }

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0].appendingPathComponent("Ironroad/OutcomeReceipts", isDirectory: true)
    }

    func fileURL(scope: String) -> URL {
        let digest = SHA256.hash(data: Data(scope.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("receipts-\(digest).json")
    }

    func load(scope: String) throws -> Set<String> {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL(scope: scope))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        guard let document = try? JSONDecoder().decode(Document.self, from: data),
              document.schemaVersion == 1,
              document.eventIDs.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID),
              Set(document.eventIDs).count == document.eventIDs.count else {
            throw PersistenceError.invalidDocument
        }
        return Set(document.eventIDs)
    }

    func save(_ eventIDs: Set<String>, scope: String) throws {
        // Refuse to overwrite an unreadable document, including if it became
        // unreadable since the inbox's last successful load.
        _ = try load(scope: scope)
        guard eventIDs.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID) else {
            throw PersistenceError.invalidDocument
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(schemaVersion: 1, eventIDs: eventIDs.sorted()))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(scope: scope), options: [
            .atomic, .completeFileProtectionUntilFirstUserAuthentication
        ])
    }
}
