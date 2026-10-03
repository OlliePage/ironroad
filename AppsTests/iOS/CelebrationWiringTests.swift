import Foundation
import IronroadCore
import Testing

@testable import Ironroad

@MainActor
@Suite("Celebration wiring", .serialized)
struct CelebrationWiringTests {
    private func settings() throws -> ConnectionSettings {
        let defaults = try #require(UserDefaults(suiteName: "CelebrationWiring." + UUID().uuidString))
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                          bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        settings.serverURLString = "https://celebration-wiring.invalid"
        settings.readKey = "read-key"
        settings.appWriteKey = "write-key"
        return settings
    }

    private nonisolated static func http(_ request: URLRequest, status: Int, body: Data) -> (Data, URLResponse) {
        (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                               headerFields: ["Content-Type": "application/json"])!)
    }

    // MARK: Equipping

    private func equipment(status: Int) throws -> (PhoneEquipmentViewModel, CelebrationFeedbackRecorder, String) {
        let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
            acquiredAt: Date(timeIntervalSince1970: 1_700_000_000), isEquipped: false)
        let body = try JSONEncoder().encode(EquipmentStatePayload(items: [owned]))
        let recorder = CelebrationFeedbackRecorder()
        let model = PhoneEquipmentViewModel(settings: try settings(), transport: { request in
            // Reads succeed so the item is present; only the equip write varies.
            Self.http(request, status: request.httpMethod == "GET" ? 200 : status, body: request.httpMethod == "GET" || status == 200 ? body : Data())
        }, feedback: recorder)
        return (model, recorder, owned.copyID)
    }

    @Test("Equipping is a small celebration once the server confirms")
    func equipConfirmed() async throws {
        let (model, recorder, copyID) = try equipment(status: 200)
        await model.refresh()
        await model.equip(copyID: copyID)
        #expect(recorder.sizes == [.small])
    }

    @Test("A failed equip celebrates nothing")
    func equipFailed() async throws {
        let (model, recorder, copyID) = try equipment(status: 500)
        await model.refresh()
        await model.equip(copyID: copyID)
        #expect(model.errorMessage != nil)
        #expect(recorder.sizes.isEmpty)
    }

    // MARK: Lamps

    private func lampResponse(_ request: LampSpendRequest, duplicate: Bool) -> LampSpendResponse {
        .init(requestID: request.requestID, itemID: request.itemID, skill: request.skill, quantity: request.quantity,
              xpByLamp: Array(repeating: 12, count: request.quantity), levelBefore: 1, levelAfter: 1,
              bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
    }

    private func lampBook(grade: LampGrade, duplicate: Bool) throws -> (PhoneLampSpendBook, CelebrationFeedbackRecorder) {
        let recorder = CelebrationFeedbackRecorder()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lamp-wiring-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let book = PhoneLampSpendBook(settings: try settings(), storage: .init(directory: directory),
                                      send: { _, _, _, request in self.lampResponse(request, duplicate: duplicate) },
                                      feedback: recorder)
        return (book, recorder)
    }

    @Test("A fresh rub celebrates at the grade's size", arguments: [
        (LampGrade.lesser, CelebrationSize.small), (.standard, .small), (.greater, .medium), (.radiant, .large),
    ])
    func freshRub(grade: LampGrade, size: CelebrationSize) async throws {
        let (book, recorder) = try lampBook(grade: grade, duplicate: false)
        await book.spend(grade: grade, skill: .chest, quantity: 1)
        #expect(book.resultMessage != nil)
        #expect(recorder.sizes == [size])
    }

    @Test("A replayed rub, after a lost reply, is not celebrated again")
    func replayedRub() async throws {
        let (book, recorder) = try lampBook(grade: .radiant, duplicate: true)
        await book.spend(grade: .radiant, skill: .chest, quantity: 1)
        #expect(book.resultMessage?.hasPrefix("Your earlier rub had landed.") == true)
        #expect(recorder.sizes.isEmpty)
    }
}
