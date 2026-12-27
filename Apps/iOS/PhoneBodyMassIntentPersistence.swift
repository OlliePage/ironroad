import CryptoKit
import Foundation

@MainActor
protocol PhoneBodyMassIntentPersisting {
    func load(scope: String) throws -> PreparedBodyMassReading?
    func save(_ reading: PreparedBodyMassReading, scope: String) throws
    func remove(_ reading: PreparedBodyMassReading, scope: String) throws
}

enum PhoneBodyMassPersistenceError: Error, LocalizedError {
    case unreadable, cannotSave, pendingReadingExists

    var errorDescription: String? {
        switch self {
        case .unreadable: "The saved pending reading could not be read. Its file has been preserved."
        case .cannotSave: "The pending reading could not be saved on this \(DeviceWords.plainKind). Try again."
        case .pendingReadingExists: "Confirm the pending reading before recording another one."
        }
    }
}

@MainActor
final class PhoneBodyMassIntentPersistence: PhoneBodyMassIntentPersisting {
    private struct Document: Codable {
        let schemaVersion: Int
        let scope: String
        let body: Data
    }
    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0].appendingPathComponent("Ironroad/BodyMassIntents", isDirectory: true)
    }

    func fileURL(scope: String) -> URL {
        let digest = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("reading-\(digest).json")
    }

    func load(scope: String) throws -> PreparedBodyMassReading? {
        let data: Data
        do { data = try Data(contentsOf: fileURL(scope: scope)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        catch { throw PhoneBodyMassPersistenceError.unreadable }
        guard data.count <= 8 * 1_024,
              let document = try? JSONDecoder().decode(Document.self, from: data),
              document.schemaVersion == 1, document.scope == scope,
              let reading = try? PreparedBodyMassReading.restore(body: document.body) else {
            throw PhoneBodyMassPersistenceError.unreadable
        }
        return reading
    }

    func save(_ reading: PreparedBodyMassReading, scope: String) throws {
        // Validate the existing document before every replacement, including
        // when it has become unreadable since the model's initial load.
        let existing = try load(scope: scope)
        guard existing == nil || existing == reading else { throw PhoneBodyMassPersistenceError.pendingReadingExists }
        guard !scope.isEmpty, scope != "unconfigured",
              (try? PreparedBodyMassReading.restore(body: reading.body)) == reading else {
            throw PhoneBodyMassPersistenceError.cannotSave
        }
        do {
            let data = try JSONEncoder().encode(Document(schemaVersion: 1, scope: scope, body: reading.body))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: fileURL(scope: scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { throw PhoneBodyMassPersistenceError.cannotSave }
    }

    func remove(_ reading: PreparedBodyMassReading, scope: String) throws {
        guard let existing = try load(scope: scope) else { return }
        guard existing == reading else { throw PhoneBodyMassPersistenceError.pendingReadingExists }
        do { try FileManager.default.removeItem(at: fileURL(scope: scope)) }
        catch { throw PhoneBodyMassPersistenceError.cannotSave }
    }
}
