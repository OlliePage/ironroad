import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Deleting one kind of data in Settings", .serialized)
@MainActor
struct DataDeletionStoreTests {
    private actor Server: PlayerDataAPI {
        private(set) var asked: [PlayerDataTarget] = []
        private(set) var deleted: [(PlayerDataTarget, String)] = []
        private var count = 3
        private var refusal: (any Error)?
        private var held: CheckedContinuation<Void, Never>?
        private var holds = false

        func refuse(_ error: (any Error)?) { refusal = error }
        func arrive() { count += 1 }
        func hold() { holds = true }
        func isHolding() -> Bool { held != nil }
        func letGo() { holds = false; held?.resume(); held = nil }

        private func answer(_ target: PlayerDataTarget) -> PlayerDataDeletionPayload {
            PlayerDataDeletionPayload(kind: target.kind, count: count, firstAt: nil, lastAt: nil, xpBefore: 5, xpAfter: 4, levels: [],
                                      stamp: "stamp-\(count)")
        }
        func weighIns() -> WeighInsPayload {
            WeighInsPayload(weighIns: ["mass-1", "mass-2"].map {
                .init(readingID: $0, kilograms: 80, measuredAt: Date(timeIntervalSince1970: 1_798_804_800), source: .manual)
            })
        }
        func deletionPreview(of target: PlayerDataTarget) async throws -> PlayerDataDeletionPayload {
            asked.append(target)
            if let refusal { throw refusal }
            let answer = answer(target)
            if holds { await withCheckedContinuation { held = $0 } }
            return answer
        }
        func delete(_ target: PlayerDataTarget, stamp: String) throws -> PlayerDataDeletionPayload {
            if let refusal { throw refusal }
            guard stamp == "stamp-\(count)" else { throw PlayerDataRefusal.changedSinceAsked }
            deleted.append((target, stamp))
            return answer(target)
        }
    }

    private let settings: ConnectionSettings = {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://deletion-test.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        return settings
    }()

    private func store(_ server: Server) -> DataDeletionStore { DataDeletionStore(settings: settings, clientProvider: { server }) }

    @Test("Nothing goes until the player has been told what would and has said yes")
    func asksFirst() async {
        let server = Server(), data = store(server)
        #expect(await !data.delete(), "there is no question to say yes to")
        await data.ask(.all(.mindfulness))
        guard case .question(let answer) = data.stage else { Issue.record("Expected a question, not \(data.stage)"); return }
        #expect(answer.count == 3)
        data.keep()
        #expect(data.stage == .closed && data.target == nil)
        #expect(await !data.delete())
        #expect(await server.deleted.isEmpty)

        await data.ask(.all(.mindfulness))
        #expect(await data.delete())
        #expect(data.stage == .done(answer))
        #expect(await server.deleted.map { $0.0 } == [.all(.mindfulness)])
    }

    @Test("If something has arrived since, nothing goes and the player is asked again with the new figures")
    func asksAgain() async {
        let server = Server(), data = store(server)
        await data.ask(.all(.healthWorkouts))
        await server.arrive()
        #expect(await !data.delete())
        guard case .question(let answer) = data.stage else { Issue.record("Expected a new question, not \(data.stage)"); return }
        #expect(answer.count == 4 && data.problem == DataDeletionCopy.refused(.changedSinceAsked))
        #expect(await server.deleted.isEmpty)
        #expect(await data.delete())
    }

    @Test("What went wrong is said as it is: refused, not reached, or never answered")
    func problems() async {
        let server = Server(), data = store(server)
        await server.refuse(PlayerDataRefusal.hevyIsOn)
        await data.ask(.all(.hevy))
        #expect(data.stage == .closed && data.problem == DataDeletionCopy.refused(.hevyIsOn))
        await server.refuse(SkillsAPIError.transport)
        await data.ask(.all(.hevy))
        #expect(data.problem == DataDeletionCopy.noSignal)
        await server.refuse(nil)
        for (error, words) in [(SkillsAPIError.transport, DataDeletionCopy.noAnswer), (.server(status: 504), DataDeletionCopy.noAnswer),
                               (.server(status: 503), DataDeletionCopy.failed)] {
            await data.ask(.all(.hevy))
            await server.refuse(error)
            #expect(await !data.delete())
            #expect(data.stage == .closed && data.problem == words)
            await server.refuse(nil)
        }
    }

    @Test("A weigh-in that is deleted leaves the list")
    func weighIns() async {
        let server = Server(), data = store(server)
        await data.loadWeighIns()
        #expect(data.weighIns.map(\.readingID) == ["mass-1", "mass-2"])
        await data.ask(.weighIn("mass-1"))
        #expect(await data.delete())
        #expect(data.weighIns.map(\.readingID) == ["mass-2"])
    }

    @Test("An answer for the player before is dropped when somebody else signs in")
    func anotherPlayer() async throws {
        let suite = "DataDeletionStoreTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileLoader: { .missing }, phoneProfileWriter: { _ in 0 })
        let server = Server(), data = DataDeletionStore(settings: settings, clientProvider: { server })
        await data.loadWeighIns()
        #expect(!data.weighIns.isEmpty)
        await server.hold()
        let asking = Task { await data.ask(.all(.weight)) }
        while await !server.isHolding() { await Task.yield() }
        #expect(settings.save(serverURLString: "https://deletion-test.invalid", readKey: "somebody-else"))
        await server.letGo()
        await asking.value
        #expect(data.stage == .closed && data.target == nil && data.weighIns.isEmpty)
        #expect(await !data.delete())
    }
}
