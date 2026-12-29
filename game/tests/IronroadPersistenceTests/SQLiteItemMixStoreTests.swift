import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Atomic inventory mixing")
struct SQLiteItemMixStoreTests {
    private let instant = Date(timeIntervalSince1970: 1_800_000_000)
    private func request(_ first: ItemID = "creatine_salts", _ second: ItemID = "whey_shake", id: String = UUID().uuidString) -> ItemMixRequest {
        ItemMixRequest(requestID: id, firstItemID: first, secondItemID: second)
    }
    private func seed(_ database: IronroadDatabase, user: UserID = .owner, salts: Int = 2, whey: Int = 2) async throws {
        try await database.writer.write { db in
            try bagAdjust(db, item: "creatine_salts", by: salts, at: instant, for: user)
            try bagAdjust(db, item: "whey_shake", by: whey, at: instant, for: user)
        }
    }
    private func bag(_ database: IronroadDatabase, user: UserID = .owner) async throws -> BagPayload {
        try await database.writer.read { db in try bagReadBag(db, for: user) }
    }
    @Test("Mixing debits exact inputs and credits once; lost-response retry returns current bag")
    func retry() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let store = SQLiteItemMixStore(database: database)
        let action = request()
        let result = try await store.mix(action, at: instant, for: .owner)
        guard case .mixed(let reply) = result else { Issue.record("Mix refused"); return }
        #expect(reply.output == ItemStack(itemID: "creatine_shake", quantity: 1))
        #expect(!reply.duplicate)
        #expect(reply.bag.stacks.contains(ItemStack(itemID: "whey_shake", quantity: 1)))
        #expect(reply.bag.stacks.contains(ItemStack(itemID: "creatine_salts", quantity: 1)))
        try await database.writer.write { db in try bagAdjust(db, item: "whey_lump", by: 1, at: instant, for: .owner) }
        guard case .mixed(let retry) = try await store.mix(action, at: instant, for: .owner) else { Issue.record("Retry refused"); return }
        #expect(retry.duplicate)
        #expect(retry.bag.stacks.contains(ItemStack(itemID: "creatine_shake", quantity: 1)))
        #expect(retry.bag.stacks.contains(ItemStack(itemID: "whey_lump", quantity: 1)))
        let reversed = request("whey_shake", "creatine_salts", id: action.requestID)
        guard case .mixed(let reversedReply) = try await store.mix(reversed, at: instant, for: .owner) else { Issue.record("Reverse retry refused"); return }
        #expect(reversedReply.duplicate)
        #expect(try await store.mix(request("whey_lump", "whey_shake", id: action.requestID), at: instant, for: .owner) == .requestConflict)
    }
    @Test("Unknown combinations and missing quantities cannot change the bag")
    func refusals() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, salts: 0, whey: 1)
        let store = SQLiteItemMixStore(database: database)
        let before = try await bag(database)
        #expect(try await store.mix(request(), at: instant, for: .owner) == .insufficientIngredients)
        guard case .mixed(let reply) = try await store.mix(request("stew", "whey_shake"), at: instant, for: .owner) else { Issue.record("No-match refused"); return }
        #expect(reply.message == "Nothing interesting happens.")
        #expect(reply.output == nil)
        #expect(try await bag(database) == before)
    }
    @Test("A failed credit rolls back both debits and the retry receipt")
    func rollback() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let store = SQLiteItemMixStore(database: database)
        let before = try await bag(database)
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_mix BEFORE INSERT ON bag_item WHEN NEW.item_id = 'creatine_shake' BEGIN SELECT RAISE(ABORT, 'fixture credit failure'); END")
        }
        let action = request()
        await #expect(throws: (any Error).self) { _ = try await store.mix(action, at: instant, for: .owner) }
        #expect(try await bag(database) == before)
        let receipts = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item_mix_operation") }
        #expect(receipts == 0)
        try await database.writer.write { db in try db.execute(sql: "DROP TRIGGER refuse_mix") }
        guard case .mixed(let reply) = try await store.mix(action, at: instant, for: .owner) else { Issue.record("Rollback retry refused"); return }
        #expect(!reply.duplicate)
    }
    @Test("Concurrent identical requests spend once and operation identities are account scoped")
    func concurrentAccounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let other = try UserID("mix-other")
        try await seed(database, user: other)
        let store = SQLiteItemMixStore(database: database)
        let action = request()
        async let first = store.mix(action, at: instant, for: .owner)
        async let second = store.mix(action, at: instant, for: .owner)
        let results = try await [first, second]
        let replies = results.compactMap { if case .mixed(let reply) = $0 { reply } else { nil } }
        #expect(replies.count == 2)
        #expect(replies.filter(\.duplicate).count == 1)
        #expect(try await bag(database, user: other).stacks.contains(ItemStack(itemID: "whey_shake", quantity: 2)))
        guard case .mixed(let reply) = try await store.mix(action, at: instant, for: other) else { Issue.record("Other account refused"); return }
        #expect(!reply.duplicate)
    }
    @Test("A new recipe row and quantities work without adding a code branch")
    func customRecipe() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let recipe = ItemRecipe(id: "fixture", inputs: [.init(itemID: "whey_shake", quantity: 2), .init(itemID: "creatine_salts", quantity: 2)], outputID: "fortified_creatine_shake", outputQuantity: 3, message: "Fixture recipe.")
        let store = SQLiteItemMixStore(database: database, recipes: ItemRecipeBook(recipes: [recipe]))
        guard case .mixed(let reply) = try await store.mix(request(), at: instant, for: .owner) else { Issue.record("Data recipe refused"); return }
        #expect(reply.bag.stacks == [ItemStack(itemID: "fortified_creatine_shake", quantity: 3)])
    }
    @Test("Mixing leaves every ledger, loot and other table unchanged")
    func noSideEffects() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        func snapshot() async throws -> [String: [String]] {
            try await database.writer.read { db in
                let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type='table' AND name NOT IN ('bag_item','item_mix_operation','sqlite_sequence') ORDER BY name")
                var result: [String: [String]] = [:]
                for table in tables {
                    let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
                    let columns = try Row.fetchAll(db, sql: "PRAGMA table_info(\"\(escaped)\")").map { row -> String in
                        let name: String = row["name"]
                        return "quote(\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\")"
                    }.joined(separator: " || ',' || ")
                    result[table] = try String.fetchAll(db, sql: "SELECT \(columns) FROM \"\(escaped)\" ORDER BY 1")
                }
                return result
            }
        }
        let before = try await snapshot()
        _ = try await SQLiteItemMixStore(database: database).mix(request(), at: instant, for: .owner)
        #expect(try await snapshot() == before)
    }
}
