import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// `PUT /bag/worn/:slot` answers refusals with `{"error":{"code","message"}}`;
/// the phone shows the server's sentence rather than a generic conflict.
@Suite("Wear API client")
struct SkillsAPIClientWearTests {
    private func client(status: Int, body: String) -> SkillsAPIClient {
        let data = Data(body.utf8)
        return SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
            appWriteKey: "write", transport: { request in
                let response = try #require(HTTPURLResponse(url: request.url!, statusCode: status,
                    httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]))
                return (data, response)
            })
    }

    private func errorBody(code: String, message: String) -> String {
        #"{"error":{"code":"\#(code)","message":"\#(message)"}}"#
    }

    @Test("A 409 requirement refusal carries the server's sentence")
    func requirementNotMet() async throws {
        let wear = client(status: 409, body: errorBody(code: "requirement_not_met", message: "Needs Endurance 25."))
        await #expect(throws: WearRefusal(code: "requirement_not_met", message: "Needs Endurance 25.")) {
            _ = try await wear.wear(itemID: "iron_plate", slot: .body)
        }
    }

    @Test("A 409 not-owned refusal carries the server's sentence")
    func itemNotOwned() async throws {
        let wear = client(status: 409, body: errorBody(code: "item_not_owned", message: "That item is not in your inventory."))
        await #expect(throws: WearRefusal(code: "item_not_owned", message: "That item is not in your inventory.")) {
            _ = try await wear.wear(itemID: "iron_plate", slot: .body)
        }
    }

    @Test("A 400 wrong-slot refusal with no message falls back to a plain sentence")
    func wrongSlotFallback() async throws {
        let wear = client(status: 400, body: errorBody(code: "wrong_slot", message: ""))
        await #expect(throws: WearRefusal(code: "wrong_slot", message: "That doesn't go in that slot.")) {
            _ = try await wear.wear(itemID: "iron_plate", slot: .head)
        }
    }

    @Test("A 404 with no message falls back to a plain sentence")
    func itemNotFoundFallback() async throws {
        let wear = client(status: 404, body: errorBody(code: "item_not_found", message: ""))
        await #expect(throws: WearRefusal(code: "item_not_found", message: "That item can't be worn.")) {
            _ = try await wear.wear(itemID: "nothing", slot: .body)
        }
    }

    @Test("A 409 with no decodable body keeps the existing conflict error")
    func bareConflictUnchanged() async throws {
        let wear = client(status: 409, body: "")
        await #expect(throws: SkillsAPIError.conflict) {
            _ = try await wear.wear(itemID: "iron_plate", slot: .body)
        }
    }

    @Test("A 200 decodes the bag")
    func success() async throws {
        let bag = BagPayload(stacks: [], worn: [], coins: 3)
        let body = String(decoding: try APIJSONCoding.encode(bag), as: UTF8.self)
        let received = try await client(status: 200, body: body).wear(itemID: nil, slot: .body)
        #expect(received == bag)
    }

    @Test("A repair decodes the bag, and a refused one carries the server's sentence")
    func repair() async throws {
        let request = GearRepairRequest(transactionID: GearRepairRequest.newTransactionID(), itemID: "leather_hood", thousandths: 3_000)
        let bag = BagPayload(stacks: [.init(itemID: "leather_hood", quantity: 1)], worn: [], coins: 0)
        let body = String(decoding: try APIJSONCoding.encode(bag), as: UTF8.self)
        #expect(try await client(status: 200, body: body).repair(request) == bag)
        let poor = client(status: 409, body: errorBody(code: "gear_not_enough_kinetics", message: "You do not have enough Kinetics."))
        await #expect(throws: WearRefusal(code: "gear_not_enough_kinetics", message: "You do not have enough Kinetics.")) {
            _ = try await poor.repair(request)
        }
    }

    @Test("A 500 stays a server error")
    func serverError() async throws {
        let wear = client(status: 500, body: errorBody(code: "boom", message: "No."))
        await #expect(throws: SkillsAPIError.server(status: 500)) {
            _ = try await wear.wear(itemID: "iron_plate", slot: .body)
        }
    }
}
