import Foundation
import Testing
@testable import Ironroad

@MainActor
@Suite("Durable phone workout receipts")
struct PhoneOutcomeReceiptPersistenceTests {
    @Test("Receipt documents survive reconstruction and separate read scopes")
    func reconstructionAndIsolation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = PhoneOutcomeReceiptPersistence(directory: directory)
        let scope = "https://fixture.test#credential-fixture-secret"
        #expect(try first.load(scope: scope).isEmpty)
        try first.save([phoneEventID(1), phoneEventID(2)], scope: scope)
        try first.save([phoneEventID(3)], scope: "other")
        let restored = PhoneOutcomeReceiptPersistence(directory: directory)
        #expect(try restored.load(scope: scope) == [phoneEventID(1), phoneEventID(2)])
        #expect(try restored.load(scope: "other") == [phoneEventID(3)])
        try restored.save([phoneEventID(2)], scope: scope)
        #expect(try first.load(scope: scope) == [phoneEventID(2)])
        let bytes = try Data(contentsOf: first.fileURL(scope: scope))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("secret"))
        #expect(!first.fileURL(scope: scope).lastPathComponent.contains("secret"))
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "eventIDs"])
    }

    @Test("Corrupt, future and duplicate documents stay intact when save is attempted")
    func unreadableDocumentCannotBeOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = PhoneOutcomeReceiptPersistence(directory: directory)
        let id = phoneEventID(1)
        let documents = [
            "corrupt", "{\"schemaVersion\":2,\"eventIDs\":[]}",
            "{\"schemaVersion\":1,\"eventIDs\":[\"invalid\"]}",
            "{\"schemaVersion\":1,\"eventIDs\":[\"\(id)\",\"\(id)\"]}"
        ]
        for document in documents {
            let data = Data(document.utf8)
            try data.write(to: store.fileURL(scope: "scope"))
            #expect(throws: (any Error).self) { try store.load(scope: "scope") }
            #expect(throws: (any Error).self) { try store.save([], scope: "scope") }
            #expect(try Data(contentsOf: store.fileURL(scope: "scope")) == data)
        }
    }
}

@MainActor
final class FailingPhoneOutcomeReceiptPersistence: PhoneOutcomeReceiptPersisting {
    private(set) var documents: [String: Set<String>] = [:]
    var loadFails = false
    var saveFails = false
    var failRetirement = false

    func load(scope: String) throws -> Set<String> {
        if loadFails { throw CocoaError(.fileReadNoPermission) }
        return documents[scope] ?? []
    }

    func save(_ eventIDs: Set<String>, scope: String) throws {
        if saveFails || (failRetirement && eventIDs.isEmpty) {
            throw CocoaError(.fileWriteNoPermission)
        }
        documents[scope] = eventIDs
    }
}
