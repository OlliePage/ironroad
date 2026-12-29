import Combine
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

    private func equipment(status: Int, returnsEquipped: Bool = true) throws -> (PhoneEquipmentViewModel, CelebrationFeedbackRecorder, String) {
        let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
            acquiredAt: Date(timeIntervalSince1970: 1_700_000_000), isEquipped: false)
        let body = try JSONEncoder().encode(EquipmentStatePayload(items: [owned]))
        let equipped = OwnedEquipmentItemPayload(item: owned.item, sourceWorkoutID: owned.sourceWorkoutID, acquiredAt: owned.acquiredAt, isEquipped: returnsEquipped)
        let writeBody = try JSONEncoder().encode(EquipmentStatePayload(items: [equipped]))
        let recorder = CelebrationFeedbackRecorder()
        let model = PhoneEquipmentViewModel(settings: try settings(), transport: { request in
            // Reads succeed so the item is present; only the equip write varies.
            Self.http(request, status: request.httpMethod == "GET" ? 200 : status, body: request.httpMethod == "GET" ? body : (status == 200 ? writeBody : Data()))
        }, feedback: recorder)
        return (model, recorder, owned.copyID)
    }

    @Test("Equipping is a small celebration once the server confirms")
    func equipConfirmed() async throws {
        let (model, recorder, copyID) = try equipment(status: 200)
        await model.refresh()
        await model.equip(copyID: copyID)
        #expect(recorder.sizes == [.small])
        #expect(model.lastSmallCelebration?.text == "Equipped: Ironbound Barbell")
        let notice = model.lastSmallCelebration
        await model.equip(copyID: copyID)
        #expect(model.lastSmallCelebration == notice && recorder.sizes == [.small])
    }

    @Test("A failed equip celebrates nothing")
    func equipFailed() async throws {
        let (model, recorder, copyID) = try equipment(status: 500)
        await model.refresh()
        await model.equip(copyID: copyID)
        #expect(model.errorMessage != nil)
        #expect(model.lastSmallCelebration == nil)
        #expect(recorder.sizes.isEmpty)
    }

    @Test("An accepted payload that did not equip the requested copy celebrates nothing")
    func equipUnchanged() async throws {
        let (model, recorder, copyID) = try equipment(status: 200, returnsEquipped: false)
        await model.refresh()
        await model.equip(copyID: copyID)
        #expect(model.lastSmallCelebration == nil && recorder.sizes.isEmpty)
    }

    private actor EquipGate {
        var entered = false
        var continuation: CheckedContinuation<Void, Never>?
        func wait() async { entered = true; await withCheckedContinuation { continuation = $0 } }
        func finish() { continuation?.resume(); continuation = nil }
    }

    @Test("A retired account's accepted equip cannot announce or tap in the new account")
    func staleEquipIsSilent() async throws {
        let settings = try settings()
        let gate = EquipGate()
        let initial = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "old-account",
            acquiredAt: .distantPast, isEquipped: false)
        let worn = OwnedEquipmentItemPayload(item: initial.item, sourceWorkoutID: initial.sourceWorkoutID,
            acquiredAt: initial.acquiredAt, isEquipped: true)
        let body = try JSONEncoder().encode(EquipmentStatePayload(items: [worn]))
        let feedback = CelebrationFeedbackRecorder()
        let model = PhoneEquipmentViewModel(settings: settings, request: { _, _ in .init(items: [initial]) },
            transport: { request in await gate.wait(); return Self.http(request, status: 200, body: body) },
            feedback: feedback)
        await model.refresh()
        let write = Task { await model.equip(copyID: initial.copyID) }
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while await !gate.entered, ContinuousClock.now < deadline { await Task.yield() }
        let entered = await gate.entered
        #expect(entered)
        settings.readKey = "different-account"
        await model.refresh()
        await gate.finish()
        await write.value
        #expect(model.lastSmallCelebration == nil && feedback.sizes.isEmpty)
    }

    @Test("A configuration replacement during accepted-state publication cannot relabel the old equip", arguments: ["read", "write"])
    func replacementDuringAcceptedEquipPublicationIsSilent(keyKind: String) async throws {
        let settings = try settings()
        let initial = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "old-account",
            acquiredAt: .distantPast, isEquipped: false)
        let worn = OwnedEquipmentItemPayload(item: initial.item, sourceWorkoutID: initial.sourceWorkoutID,
            acquiredAt: initial.acquiredAt, isEquipped: true)
        let body = try JSONEncoder().encode(EquipmentStatePayload(items: [worn]))
        let feedback = CelebrationFeedbackRecorder()
        let model = PhoneEquipmentViewModel(settings: settings, request: { _, _ in .init(items: [initial]) },
            transport: { request in Self.http(request, status: 200, body: body) }, feedback: feedback)
        await model.refresh()
        let replacement = model.$state.dropFirst().sink { payload in
            if payload.items.contains(where: \.isEquipped) {
                if keyKind == "read" { settings.readKey = "replacement-account" }
                else { settings.appWriteKey = "replacement-write-key" }
            }
        }
        defer { replacement.cancel() }
        await model.equip(copyID: initial.copyID)
        #expect(keyKind == "read" ? settings.readKey == "replacement-account" : settings.appWriteKey == "replacement-write-key")
        #expect(model.lastSmallCelebration == nil && feedback.sizes.isEmpty)
    }

    // MARK: Lamps

    private func lampResponse(_ request: LampSpendRequest, duplicate: Bool, levels: (Int, Int)) -> LampSpendResponse {
        .init(requestID: request.requestID, itemID: request.itemID, skill: request.skill, quantity: request.quantity,
              xpByLamp: Array(repeating: 12, count: request.quantity), levelBefore: levels.0, levelAfter: levels.1,
              bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
    }

    private func lampBook(grade: LampGrade, duplicate: Bool,
                          levels: (Int, Int) = (1, 1)) throws -> (PhoneLampSpendBook, CelebrationFeedbackRecorder) {
        let recorder = CelebrationFeedbackRecorder()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lamp-wiring-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let book = PhoneLampSpendBook(settings: try settings(), storage: .init(directory: directory),
                                      send: { _, _, _, request in self.lampResponse(request, duplicate: duplicate, levels: levels) },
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

    @Test("A small lamp that brings a skill to 99 is the largest reward there is")
    func rubToNinetyNine() async throws {
        let (book, recorder) = try lampBook(grade: .lesser, duplicate: false, levels: (98, 99))
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(recorder.sizes == [.large])
    }

    @Test("A replayed rub, after a lost reply, is not celebrated again")
    func replayedRub() async throws {
        let (book, recorder) = try lampBook(grade: .radiant, duplicate: true)
        await book.spend(grade: .radiant, skill: .chest, quantity: 1)
        #expect(book.resultMessage?.hasPrefix("Your earlier rub had landed.") == true)
        #expect(recorder.sizes.isEmpty)
    }
}
