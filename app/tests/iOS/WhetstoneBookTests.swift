import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Whetstone book", .timeLimit(.minutes(1)))
struct WhetstoneBookTests {
    /// Uses a stone each time but loses its first answer, and lists one at work once told to.
    private actor Server {
        private(set) var requests: [WhetstoneUseRequest] = []
        private var atWork: [WhetstoneAtWork] = []
        private let refuses: Bool

        init(refuses: Bool = false) { self.refuses = refuses }

        func putToWork(_ stones: [WhetstoneAtWork]) { atWork = stones }

        func list() -> WhetstonesPayload { WhetstonesPayload(canUse: true, atWork: atWork, payments: []) }

        func use(_ request: WhetstoneUseRequest) throws -> WhetstoneUseResponse {
            requests.append(request)
            if refuses { throw ItemMixRefusal(code: "whetstone_not_held", message: "Your bag does not hold a Whetstone.") }
            if requests.count == 1 { throw SkillsAPIError.transport }
            return WhetstoneUseResponse(requestID: request.requestID, stone: WhetstoneBookTests.stone, bag: .empty, duplicate: false)
        }
    }

    private nonisolated static let stone = WhetstoneAtWork(
        skill: .chest, level: 94, charge: 413_472, left: 413_472, usedAt: Date(timeIntervalSince1970: 1_788_590_400))

    private func book(_ server: Server) -> (WhetstoneBook, ConnectionSettings) {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://whetstone.example.test"; settings.readKey = "account-a"; settings.appWriteKey = "write-a"
        return (WhetstoneBook(settings: settings, fetch: { _, _ in await server.list() },
                              send: { _, _, _, request in try await server.use(request) }), settings)
    }

    @Test("A lost answer is asked for again under the same request, and the next stone has one of its own")
    func lostAnswer() async {
        let server = Server()
        let (book, _) = book(server)
        #expect(await book.use(on: .chest) == .refused(WhetstonePresentation.unconfirmed))
        #expect(await book.use(on: .chest) == .used(Whetstone.usedMessage(on: .chest, charge: 413_472)))
        _ = await book.use(on: .chest)
        let ids = await server.requests.map(\.requestID)
        #expect(ids.count == 3 && ids[0] == ids[1] && ids[1] != ids[2])
        #expect(ids.allSatisfy(Whetstone.isValidRequestID))
    }

    @Test("A stone seen at work settles the request whose answer was lost")
    func settledByTheList() async {
        let server = Server()
        let (book, _) = book(server)
        await server.putToWork([Self.stone])
        _ = await book.use(on: .chest)
        #expect(book.stone(on: .chest) == Self.stone)
        _ = await book.use(on: .chest)
        let ids = await server.requests.map(\.requestID)
        #expect(ids.count == 2 && ids[0] != ids[1])
    }

    @Test("The server's own words are shown for a refusal, and nothing of one account is shown to another")
    func refusalAndAccounts() async {
        let server = Server(refuses: true)
        let (book, settings) = book(server)
        #expect(await book.use(on: .chest) == .refused("Your bag does not hold a Whetstone."))
        #expect(book.canUse)
        settings.readKey = "account-b"
        #expect(!book.canUse)
    }
}
