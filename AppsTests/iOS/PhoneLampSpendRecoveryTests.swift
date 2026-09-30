import Foundation
import IronroadCore
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("Lamp restart recovery", .serialized)
struct PhoneLampSpendRecoveryTests {
    @Test("A committed spend with a lost reply replays the identical request after restart, even at zero stock")
    func unresolvedRequestSurvivesReconstruction() async throws {
        let fixture = try LampRecoveryFixture()
        let server = LampRecoveryServer()
        let client = SkillsAPIClient(baseURL: URL(string: "https://lamp-test.invalid")!, readKey: "read", appWriteKey: "write",
            transport: { request in try await server.transport(request) })
        let original = fixture.book { request in try await client.spendLamps(request) }
        await original.spend(grade: .lesser, skill: .chest, quantity: 1)
        let first = try #require(original.pendingRequest)
        #expect(await server.stock == 0)
        let reconstructed = fixture.book { request in try await client.spendLamps(request) }
        #expect(reconstructed.pendingRequest == first)
        #expect(reconstructed.needsRecovery) // Recovery does not depend on bag stock.
        await reconstructed.retry()
        #expect(reconstructed.pendingRequest == nil)
        #expect(reconstructed.resultMessage?.contains("earlier") == true)
        #expect(await server.requests == [first, first])
        let wireBodies = await server.wireBodies
        #expect(wireBodies.count == 2 && wireBodies[0] == wireBodies[1])
        let remaining = await server.stock
        let awards = await server.awards
        #expect(remaining == 0 && awards == 1)
        #expect(fixture.book { _ in throw URLError(.badServerResponse) }.pendingRequest == nil)
    }

    @Test("Intent is durable before transport; a different choice cannot replace it")
    func persistBeforeSendAndBlockReplacement() async throws {
        let fixture = try LampRecoveryFixture()
        var sends = 0
        let book = fixture.book { request in
            sends += 1
            #expect(try fixture.storage.load(fixture.scope) == request)
            throw SkillsAPIError.transport
        }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        let first = try #require(book.pendingRequest)
        await book.spend(grade: .greater, skill: .back, quantity: 3)
        #expect(sends == 1 && book.pendingRequest == first)
        let file = fixture.storage.fileURL(scope: fixture.scope)
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(!text.contains("secret-read") && !text.contains("secret-write") && !text.contains("lamp-test.invalid"))
    }

    @Test("Corrupt or tampered storage blocks new spends and preserves the evidence")
    func corruptStorageFailsClosed() async throws {
        let fixture = try LampRecoveryFixture()
        let request = fixture.request()
        try fixture.storage.save(request, fixture.scope)
        let file = fixture.storage.fileURL(scope: fixture.scope)
        let valid = try Data(contentsOf: file)
        var object = try #require(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        var body = try #require(object["request"] as? [String: Any])
        body["quantity"] = 2
        object["request"] = body
        for bytes in [Data("broken".utf8), try JSONSerialization.data(withJSONObject: object)] {
            try bytes.write(to: file, options: .atomic)
            var sends = 0
            let book = fixture.book { request in sends += 1; return lampResponse(request) }
            #expect(book.needsRecovery && book.isStorageBlocked)
            await book.spend(grade: .lesser, skill: .chest, quantity: 1)
            await book.retry()
            #expect(sends == 0)
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test("A write failure blocks transport, and a settlement-write failure keeps the same retry")
    func writeFailures() async throws {
        let fixture = try LampRecoveryFixture()
        var writesFail = true
        var sends = 0
        let storage = LampSpendIntentStorage(directory: fixture.directory,
            write: { data, url in
                if writesFail { throw CocoaError(.fileWriteNoPermission) }
                try data.write(to: url, options: .atomic)
            })
        let book = fixture.book(storage: storage) { request in
            sends += 1
            writesFail = true // Server confirms; local settlement now fails.
            return lampResponse(request)
        }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(sends == 0 && book.isStorageBlocked)
        writesFail = false
        book.reload()
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        let pending = try #require(book.pendingRequest)
        #expect(sends == 1 && book.needsRecovery)
        let reconstructed = fixture.book { request in
            #expect(request == pending)
            return lampResponse(request, duplicate: true)
        }
        await reconstructed.retry()
        #expect(reconstructed.pendingRequest == nil)
    }

    @Test("Account switches hide pending UI immediately; late answers leave the old intent recoverable")
    func accountSwitchAndLateResponse() async throws {
        let fixture = try LampRecoveryFixture()
        let gate = LampResponseGate()
        let book = fixture.book { request in await gate.wait(request) }
        let task = Task { await book.spend(grade: .lesser, skill: .chest, quantity: 1) }
        await gate.started()
        let old = try #require(book.pendingRequest)
        fixture.settings.readKey = "account-b"
        #expect(book.pendingRequest == nil && book.resultMessage == nil)
        book.reload()
        #expect(book.pendingRequest == nil)
        let otherAccount = fixture.book { _ in throw SkillsAPIError.transport }
        await otherAccount.spend(grade: .greater, skill: .back, quantity: 2)
        let otherPending = try #require(otherAccount.pendingRequest)
        await gate.release()
        await task.value
        #expect(book.resultMessage == nil && book.pendingRequest == nil)
        #expect(try fixture.storage.load(fixture.scope) == otherPending)
        fixture.settings.readKey = "secret-read"
        book.reload()
        #expect(book.pendingRequest == old)
        fixture.settings.readKey = ""
        #expect(!book.needsRecovery && book.pendingRequest == nil)
    }

    @Test("Uncertain errors and mismatched success never erase the original intent")
    func uncertainResponsesRemainPending() async throws {
        for failure in [SkillsAPIError.transport, .conflict, .unauthorised, .malformedResponse, .server(status: 503)] {
            let fixture = try LampRecoveryFixture()
            let book = fixture.book { _ in throw failure }
            await book.spend(grade: .lesser, skill: .chest, quantity: 1)
            let request = try #require(book.pendingRequest)
            #expect(try fixture.storage.load(fixture.scope) == request)
        }
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { request in lampResponse(.init(requestID: request.requestID,
            itemID: request.itemID, skill: .back, quantity: request.quantity)) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(book.pendingRequest != nil)
    }

    @Test("Known authoritative no-write refusals settle; an unknown or ID conflict does not")
    func typedRefusalDecoding() async throws {
        for (status, code, settles) in [(409, "lamps_not_held", true), (409, "skill_at_maximum_level", true),
            (400, "not_a_lamp", true), (400, "lamp_request_invalid", true),
            (409, "lamp_request_conflict", false), (409, "future_code", false), (503, "lamps_not_held", false)] {
            let fixture = try LampRecoveryFixture()
            let book = fixture.book { request in
                let client = SkillsAPIClient(baseURL: URL(string: "https://lamp-test.invalid")!,
                    readKey: "read", appWriteKey: "write", transport: { wire in
                        let bytes = Data("{\"error\":{\"code\":\"\(code)\"}}".utf8)
                        return (bytes, HTTPURLResponse(url: wire.url!, statusCode: status,
                            httpVersion: "HTTP/1.1", headerFields: nil)!)
                    })
                return try await client.spendLamps(request)
            }
            await book.spend(grade: .lesser, skill: .chest, quantity: 1)
            #expect((book.pendingRequest == nil) == settles)
        }
    }

    @Test("Production recovery panel remains readable without a lamp stack")
    func recoveryPanelRendering() async throws {
        let fixture = try LampRecoveryFixture()
        let book = fixture.book { _ in throw SkillsAPIError.transport }
        await book.spend(grade: .lesser, skill: .conditioning, quantity: 1)
        for typeSize in [DynamicTypeSize.large, .accessibility3] {
            let view = PhoneLampRecoveryPanel(book: book, onRecovered: {})
                .padding().frame(width: 320).background(IronroadStyle.background)
                .environment(\.dynamicTypeSize, typeSize)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.uiImage)
            let data = try #require(image.pngData())
            #expect(image.size.height > 100 && data.count > 1000)
            try data.write(to: fixture.root.appendingPathComponent("recovery-\(typeSize).png"))
        }
    }
}

@MainActor
private struct LampRecoveryFixture {
    let settings = ConnectionSettings.preview()
    let root: URL
    var directory: URL { root.appendingPathComponent("intent") }
    var storage: LampSpendIntentStorage { .init(directory: directory) }
    var scope: String { ReadRequestIdentity.current(settings).scope }
    init() throws {
        let base = ProcessInfo.processInfo.environment["IRONROAD_LAMP_RECOVERY_TEST_ROOT"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
        root = base.appendingPathComponent("lamp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        settings.serverURLString = "https://lamp-test.invalid"
        settings.readKey = "secret-read"
        settings.appWriteKey = "secret-write"
    }
    func request() -> LampSpendRequest {
        .init(requestID: LampSpendPendingRequests.newRequestID(), itemID: LampGrade.lesser.itemID.rawValue, skill: .chest, quantity: 1)
    }
    func book(storage: LampSpendIntentStorage? = nil,
              send: @escaping @MainActor (LampSpendRequest) async throws -> LampSpendResponse) -> PhoneLampSpendBook {
        .init(settings: settings, storage: storage ?? self.storage, send: { _, _, _, request in try await send(request) })
    }
}

private func lampResponse(_ request: LampSpendRequest, duplicate: Bool = false) -> LampSpendResponse {
    .init(requestID: request.requestID, itemID: request.itemID, skill: request.skill, quantity: request.quantity,
        xpByLamp: Array(repeating: 12, count: request.quantity), levelBefore: 1, levelAfter: 1,
        bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
}

private actor LampRecoveryServer {
    private(set) var requests: [LampSpendRequest] = []
    private(set) var wireBodies: [Data] = []
    func transport(_ wire: URLRequest) throws -> (Data, URLResponse) {
        guard let body = wire.httpBody else { throw URLError(.badServerResponse) }
        wireBodies.append(body)
        let request = try APIJSONCoding.decode(LampSpendRequest.self, from: body)
        let response = try spend(request)
        return (try APIJSONCoding.encode(response), HTTPURLResponse(url: wire.url!, statusCode: 200,
            httpVersion: "HTTP/1.1", headerFields: nil)!)
    }
    private(set) var stock = 1
    private(set) var awards = 0
    private var accepted: LampSpendRequest?
    func spend(_ request: LampSpendRequest) throws -> LampSpendResponse {
        requests.append(request)
        if let accepted {
            guard accepted == request else { throw SkillsAPIError.conflict }
            return lampResponse(request, duplicate: true)
        }
        guard stock >= request.quantity else { throw LampSpendRefusal.insufficientHeld }
        stock -= request.quantity; awards += 1; accepted = request
        throw SkillsAPIError.transport
    }
}
private actor LampResponseGate {
    private var request: LampSpendRequest?
    private var continuation: CheckedContinuation<LampSpendResponse, Never>?
    func wait(_ request: LampSpendRequest) async -> LampSpendResponse {
        self.request = request
        return await withCheckedContinuation { continuation = $0 }
    }
    func started() async { while continuation == nil { await Task.yield() } }
    func release() { continuation?.resume(returning: lampResponse(request!)); continuation = nil }
}
