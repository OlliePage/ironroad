import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// `discardEquipment` builds its URL with `appendingPathComponent(copyID)`.
/// `@` is a legal `pchar` under RFC 3986, so the copy id's workout half must
/// reach the server unescaped; this pins the exact wire path against the
/// existing transport-closure stub used throughout `SkillsAPIClient` tests
/// (see `app/tests/Shared/WorkoutSyncClientTests.swift`).
@Suite("Equipment API client")
struct SkillsAPIClientEquipmentTests {
    @Test("The discard URL carries the raw copy id, '@' and all")
    func discardBuildsRawCopyIDPath() async throws {
        let recorder = EquipmentHTTPRecorder(status: 200, body: try JSONEncoder().encode(EquipmentStatePayload.empty))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
            appWriteKey: "write", transport: { try await recorder.send($0) })

        _ = try await client.discardEquipment(copyID: "ironbound_barbell@w-1")

        let request = try #require(await recorder.requests.first)
        let requestURL = try #require(request.url)
        #expect(URLComponents(url: requestURL, resolvingAgainstBaseURL: false)?.percentEncodedPath
            == "/equipment/copies/ironbound_barbell@w-1/discard")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "write")
    }
}

private actor EquipmentHTTPRecorder {
    let status: Int
    let body: Data
    private(set) var requests: [URLRequest] = []
    init(status: Int, body: Data) { self.status = status; self.body = body }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]))
        return (body, response)
    }
}

/// `PhoneEquipmentViewModel` always talks through `URLSession.shared` (it has
/// no injectable transport, unlike `SkillsAPIClient`'s own tests), so proving
/// its 404 handling needs a real `URLProtocol` stub registered on the shared
/// loading system rather than the transport-closure pattern above.
@MainActor
@Suite("Phone equipment view model", .serialized)
struct PhoneEquipmentViewModelTests {
    @Test("A Drop against an old server (404) leaves state unchanged and reports the failure")
    func discardAgainstOldServerLeavesStateUnchanged() async throws {
        let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell,
            sourceWorkoutID: "w-1", acquiredAt: Date(timeIntervalSince1970: 1_700_000_000), isEquipped: false)
        let initialState = EquipmentStatePayload(items: [owned])

        EquipmentDiscardStubURLProtocol.requests = []
        EquipmentDiscardStubURLProtocol.responses = [
            (200, try JSONEncoder().encode(initialState)),
            (404, Data())
        ]
        URLProtocol.registerClass(EquipmentDiscardStubURLProtocol.self)
        defer { URLProtocol.unregisterClass(EquipmentDiscardStubURLProtocol.self) }

        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://equipment-viewmodel.invalid"
        settings.readKey = "read-key"
        settings.appWriteKey = "write-key"
        let viewModel = PhoneEquipmentViewModel(settings: settings)

        await viewModel.refresh()
        #expect(viewModel.state == initialState)

        await viewModel.discard(copyID: owned.copyID)

        #expect(viewModel.state == initialState)
        #expect(viewModel.errorMessage != nil)
        let lastRequestURL = try #require(EquipmentDiscardStubURLProtocol.requests.last?.url)
        #expect(URLComponents(url: lastRequestURL, resolvingAgainstBaseURL: false)?.percentEncodedPath
            == "/equipment/copies/ironbound_barbell@w-1/discard")
    }

    /// Equipping the Barbell makes the server take a worn bag weapon and shield off, so the bag
    /// read has to follow; the hook is how the root does that.
    @Test("Equipping and unequipping the Barbell each tell the bag to read again")
    func barbellWritesRefreshTheBag() async throws {
        func barbell(equipped: Bool) -> OwnedEquipmentItemPayload {
            OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
                acquiredAt: Date(timeIntervalSince1970: 1_700_000_000), isEquipped: equipped)
        }
        EquipmentDiscardStubURLProtocol.requests = []
        EquipmentDiscardStubURLProtocol.responses = [
            (200, try JSONEncoder().encode(EquipmentStatePayload(items: [barbell(equipped: false)]))),
            (200, try JSONEncoder().encode(EquipmentStatePayload(items: [barbell(equipped: true)]))),
            (200, try JSONEncoder().encode(EquipmentStatePayload(items: [barbell(equipped: false)])))
        ]
        URLProtocol.registerClass(EquipmentDiscardStubURLProtocol.self)
        defer { URLProtocol.unregisterClass(EquipmentDiscardStubURLProtocol.self) }

        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://equipment-viewmodel.invalid"
        settings.readKey = "read-key"
        settings.appWriteKey = "write-key"
        let viewModel = PhoneEquipmentViewModel(settings: settings, feedback: CelebrationFeedbackRecorder())
        var bagReads = 0
        viewModel.onBarbellWriteFinished = { bagReads += 1 }

        await viewModel.refresh()
        #expect(bagReads == 0)
        await viewModel.equip(copyID: barbell(equipped: false).copyID)
        #expect(viewModel.equippedWeapon != nil && bagReads == 1)
        await viewModel.unequip(slot: .weapon)
        #expect(viewModel.equippedWeapon == nil && bagReads == 2)
    }
}

private final class EquipmentDiscardStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responses: [(Int, Data)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "equipment-viewmodel.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        guard !Self.responses.isEmpty else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        let (status, data) = Self.responses.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
