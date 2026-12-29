import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

struct SQLiteOwnRoutineStoreTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000.123)

    private struct World {
        let database: IronroadDatabase
        let store: SQLiteOwnRoutineStore

        init() async throws {
            database = try .inMemory()
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: at)
            store = SQLiteOwnRoutineStore(database: database)
        }

        func save(_ routine: RoutineDocument, base: Int = 0, after seconds: Double = 0, for user: UserID = .owner) async throws -> OwnRoutineSaving {
            try await store.save(routine, baseRevision: base, at: at.addingTimeInterval(seconds), for: user)
        }
        func titles(for user: UserID = .owner) async throws -> [String] { try await store.live(for: user).map(\.title) }
    }

    private static func routine(_ title: String = "Push A", id: String = RoutineDocument.newID(), source: String? = nil) -> RoutineDocument {
        RoutineDocument(id: id, sourceRoutineID: source, title: title, createdAt: at, exercises: [
            .init(templateID: "BENCH", title: "Bench", notes: "Slowly", restSeconds: 150, supersetID: 1, sets: [
                .init(set: LoggedSet(kind: "warmup", weightKilograms: 40, repetitions: 10)),
                .init(set: LoggedSet(kind: "normal", weightKilograms: 82.5, repetitions: 8), weightTypedAt: at),
            ]),
        ])
    }

    @Test("A routine is kept as it was sent, and each change of it is one revision more")
    func keeps() async throws {
        let world = try await World()
        var routine = Self.routine()
        guard case .saved(let first) = try await world.save(routine) else { Issue.record("not saved"); return }
        #expect(first.revision == 1 && first.exercises == routine.exercises)
        #expect(try await world.store.live(for: .owner).map(\.revision) == [1])
        // The answer was lost, and the same one is sent again.
        #expect(try await world.save(routine) == .saved(first))
        routine.title = "Push B"
        guard case .saved(let second) = try await world.save(routine, base: 1) else { Issue.record("not saved"); return }
        #expect(second.revision == 2 && second.title == "Push B")
        #expect(try await world.save(routine, base: 1) == .saved(second))
    }

    @Test("A change made from an older copy is refused with the newest one")
    func changedElsewhere() async throws {
        let world = try await World()
        let routine = Self.routine()
        _ = try await world.save(routine)
        var theirs = routine, mine = routine
        theirs.title = "Theirs"
        mine.title = "Mine"
        guard case .saved(let newest) = try await world.save(theirs, base: 1) else { Issue.record("not saved"); return }
        #expect(try await world.save(mine, base: 1) == .changed(newest))
        #expect(try await world.titles() == ["Theirs"])
    }

    @Test("One of Hevy's has one version of the player's, and a second device is shown the first")
    func oneForEachSource() async throws {
        let world = try await World()
        guard case .saved(let first) = try await world.save(Self.routine("First", source: "hevy-1")) else { Issue.record("not saved"); return }
        #expect(try await world.save(Self.routine("Second", source: "hevy-1")) == .changed(first))
        #expect(try await world.store.delete(id: first.id, andHevys: true, at: Self.at, for: .owner))
        guard case .saved(let second) = try await world.save(Self.routine("Second", source: "hevy-1")) else { Issue.record("not saved"); return }
        #expect(try await world.store.restore(id: first.id, for: .owner) == .changed(second))
        // Another player's own of the same is their own business.
        try await world.database.writer.write {
            try $0.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                           arguments: [String(repeating: "f", count: 64)])
        }
        guard case .saved = try await world.save(Self.routine("Theirs", source: "hevy-1"), for: UserID("friend")) else {
            Issue.record("not saved"); return
        }
        #expect(try await world.titles() == ["Second"])
    }

    @Test("Only restoring brings a deleted one back, at the revision it had")
    func deleting() async throws {
        let world = try await World()
        let routine = Self.routine()
        guard case .saved(let kept) = try await world.save(routine) else { Issue.record("not saved"); return }
        #expect(try await world.store.delete(id: routine.id, andHevys: true, at: Self.at, for: .owner))
        #expect(try await world.store.delete(id: routine.id, andHevys: true, at: Self.at, for: .owner))
        #expect(try await world.titles() == [])
        #expect(try await world.save(routine) == .gone)
        #expect(try await world.save(routine, base: 1) == .gone)
        #expect(try await world.store.restore(id: routine.id, for: .owner) == .saved(kept))
        #expect(try await world.titles() == ["Push A"])
        #expect(try await world.save(Self.routine(), base: 4) == .gone)
        let nobody = RoutineDocument.newID()
        #expect(try await world.store.delete(id: nobody, andHevys: true, at: Self.at, for: .owner) == false)
        #expect(try await world.store.restore(id: nobody, for: .owner) == nil)
    }

    @Test("The newest made is first, a hundred is the most, and a deleted one makes room")
    func most() async throws {
        let world = try await World()
        for index in 0..<100 { _ = try await world.save(Self.routine("\(index)"), after: Double(index)) }
        #expect(try await world.titles().prefix(2) == ["99", "98"])
        #expect(try await world.save(Self.routine("One more"), after: 100) == .tooMany)
        let oldest = try #require(try await world.store.live(for: .owner).last)
        _ = try await world.store.delete(id: oldest.id, andHevys: true, at: Self.at, for: .owner)
        guard case .saved = try await world.save(Self.routine("One more"), after: 100) else { Issue.record("not saved"); return }
    }

    @Test("A ready-made one that is deleted stays away until it is brought back")
    func starters() async throws {
        let world = try await World()
        for _ in 0..<2 { #expect(try await world.store.delete(id: "starter-push", andHevys: true, at: Self.at, for: .owner)) }
        #expect(try await world.store.starters(for: .owner) == StartersLeft(routines: Array(StarterRoutines.all.dropFirst()), stay: false))
        #expect(try await world.store.starters(for: UserID("friend")).routines.count == 3)
        #expect(try await world.titles() == [])
        guard case .saved(let back) = try await world.store.restore(id: "starter-push", for: .owner) else { Issue.record("not restored"); return }
        #expect(back.title == "Push" && back.exercises.count == 4)
        #expect(try await world.store.starters(for: .owner).routines.count == 3)
    }

    @Test("One made the player's own leaves the others, and does not come back when it is deleted")
    func keptStarter() async throws {
        let world = try await World()
        let own = StarterRoutines.all[0].document(at: Self.at).ownVersion(at: Self.at)
        #expect(own.sourceRoutineID == "starter-push" && !own.isFromHevy)
        guard case .saved = try await world.store.save(own.validated(), baseRevision: 0, at: Self.at, for: .owner) else { Issue.record("not saved"); return }
        let left = StartersLeft(routines: Array(StarterRoutines.all.dropFirst()), stay: true)
        #expect(try await world.store.starters(for: .owner) == left)
        #expect(left.offered(besideNone: false).map(\.title) == ["Pull", "Legs"])
        // An old page of the ready-made one deletes what it became.
        #expect(try await world.store.delete(id: "starter-push", andHevys: true, at: Self.at, for: .owner))
        #expect(try await world.titles() == [])
        #expect(try await world.store.starters(for: .owner) == left)
        guard case .saved = try await world.store.restore(id: own.id, for: .owner) else { Issue.record("not restored"); return }
        #expect(try await world.titles() == ["Push"])
    }
}
