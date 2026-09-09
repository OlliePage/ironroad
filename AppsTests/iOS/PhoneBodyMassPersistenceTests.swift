import Foundation
import Testing
@testable import Ironroad

@Suite("Durable manual reading intent", .serialized)
@MainActor
struct PhoneBodyMassPersistenceTests {
    @Test("A reconstructed scoped file retains the exact reading bytes until matching retirement")
    func reconstructsExactReadingAndIsolatesScopes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PhoneBodyMassIntentPersistence(directory: root)
        let reading = try massPreparedFixture()
        try store.save(reading, scope: "mass-scope-a")
        let restarted = PhoneBodyMassIntentPersistence(directory: root)
        #expect(try restarted.load(scope: "mass-scope-a") == reading)
        #expect(try restarted.load(scope: "mass-scope-b") == nil)
        try restarted.remove(reading, scope: "mass-scope-a")
        #expect(try store.load(scope: "mass-scope-a") == nil)
    }

    @Test("An unresolved reading cannot be overwritten or retired by a different body")
    func rejectsReplacementAndWrongRetirement() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PhoneBodyMassIntentPersistence(directory: root)
        let first = try massPreparedFixture()
        let changed = try massPreparedFixture(kilograms: 85)
        try store.save(first, scope: "mass-scope")
        #expect(throws: PhoneBodyMassPersistenceError.self) { try store.save(changed, scope: "mass-scope") }
        #expect(throws: PhoneBodyMassPersistenceError.self) { try store.remove(changed, scope: "mass-scope") }
        try store.save(first, scope: "mass-scope")
        #expect(try store.load(scope: "mass-scope") == first)
    }

    @Test("An unreadable file remains intact and cannot be silently replaced")
    func preservesUnreadableFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PhoneBodyMassIntentPersistence(directory: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let original = Data("unreadable pending reading".utf8)
        try original.write(to: store.fileURL(scope: "mass-scope"))
        #expect(throws: PhoneBodyMassPersistenceError.self) { try store.load(scope: "mass-scope") }
        #expect(throws: PhoneBodyMassPersistenceError.self) { try store.save(massPreparedFixture(), scope: "mass-scope") }
        #expect(try Data(contentsOf: store.fileURL(scope: "mass-scope")) == original)
    }
}
