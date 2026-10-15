import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadContent

/// `ContentFile` against scratch SQLite files only — never the committed
/// `content/ironroad-content.sqlite`, which `BuiltInContentTests` reads
/// read-only.
@Suite("Content file")
struct ContentFileTests {
    private func withScratchFile(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("content-file-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appendingPathComponent("content.sqlite"))
    }

    private static func sampleDocument() -> ContentDocument {
        ContentDocument(
            diaries: [DiaryRow(id: "road", position: 1, name: "Road", motto: "Keep moving forward.", icon: "road")],
            movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench")],
            tasks: [
                DiaryTaskRow(id: "road.easy.run-5km", diaryID: "road", tier: "easy", position: 1,
                             text: "Run 5 km in one outing.", checkKind: "activity_distance",
                             activities: "running", metres: 5_000),
                DiaryTaskRow(id: "road.easy.walk-10km", diaryID: "road", tier: "easy", position: 2,
                             text: "Walk 10 km in one outing.", detail: "On foot.",
                             checkKind: "activity_distance", activities: "walking", metres: 10_000)
            ],
            rewards: [DiaryRewardRow(diaryID: "road", tier: "easy", itemID: "lamp_lesser", quantity: 1)])
    }

    @Test("write then read gives back an equal document")
    func writeThenReadRoundTrips() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let document = Self.sampleDocument()
            try ContentFile.write(document, to: url)

            let result = try ContentFile.read(at: url)
            #expect(result.problems.isEmpty)
            #expect(result.document == document)
        }
    }

    @Test("A second write fully replaces the first, leaving no stale rows")
    func writeReplacesEveryRow() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.sampleDocument(), to: url)

            let replacement = ContentDocument(
                diaries: [DiaryRow(id: "hills", position: 1, name: "Hills", motto: "What goes up.", icon: "hills")],
                movements: [], tasks: [], rewards: [])
            try ContentFile.write(replacement, to: url)

            let result = try ContentFile.read(at: url)
            #expect(result.document == replacement)
        }
    }

    @Test("create sets user_version 3 and reads as the current document version")
    func createSetsSchemaVersion() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            #expect(try userVersion(of: url) == ContentFile.fileVersion)
            let result = try ContentFile.read(at: url)
            #expect(result.document.schemaVersion == ContentDocument.currentSchemaVersion)
            #expect(result.document == ContentDocument())
        }
    }

    private func userVersion(of url: URL) throws -> Int {
        try DatabaseQueue(path: url.path).read { try Int.fetchOne($0, sql: "PRAGMA user_version") ?? -1 }
    }

    private static func itemSample() -> ContentDocument {
        ContentDocument(
            items: [
                ItemRow(id: "iron_sword", position: 10, name: "Iron Sword", kind: "weapon", slot: "mainHand",
                        requirementSkill: "strength", requirementLevel: 5, setID: nil, defence: 0, heals: 0,
                        potion: nil, potionPercent: 0, sellPrice: 120, ledgerSide: false, twoHanded: false,
                        soldInShop: true, assetName: "iron_sword"),
                ItemRow(id: "ale", position: 20, name: "Ale", kind: "potion", slot: nil, requirementSkill: nil,
                        requirementLevel: nil, setID: "pub", defence: 0, heals: 3, potion: "strength",
                        potionPercent: 10, sellPrice: 7, ledgerSide: true, twoHanded: true, soldInShop: false,
                        assetName: "ale")
            ],
            itemMoves: [
                ItemMoveRow(itemID: "iron_sword", position: 1, name: "Slash", power: 4, damageType: "slash",
                            staminaCost: 1, staggerPercent: 0),
                ItemMoveRow(itemID: "iron_sword", position: 2, name: "Cleave", power: 9, damageType: "slash",
                            staminaCost: 2, staggerPercent: 15)
            ],
            gearDrops: [GearDropRow(itemID: "iron_sword", oneIn: 12.5)])
    }

    @Test("item, item_move and gear_drop rows round-trip through create, write and read")
    func itemRowsRoundTrip() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let document = Self.itemSample()
            try ContentFile.write(document, to: url)
            let result = try ContentFile.read(at: url)
            #expect(result.problems.isEmpty, "\(result.problems)")
            #expect(result.document == document)
        }
    }

    @Test("The publish encoding carries exactly the server's five keys, even for a document with attribution and items")
    func publishJSONHasOnlyPublishKeys() throws {
        var document = Self.itemSample()
        document.attribution = [ExerciseAttributionRow(
            templateID: "T1", title: "Bench", movementKey: "bench-press", basis: "direct", confidence: "high")]
        document.citations = [CitationRow(id: "c1", authors: "A", year: 2020, title: "T", url: "https://example.org")]
        let object = try #require(JSONSerialization.jsonObject(with: document.publishJSON()) as? [String: Any])
        #expect(Set(object.keys) == Set(ContentDocument.publishKeys))
    }

    @Test("A published document without the item keys decodes with them empty")
    func oldDocumentDecodesWithoutItems() throws {
        let published = ContentDocument(diaries: Self.sampleDocument().diaries)
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(published)) as? [String: Any])
        for key in ["items", "itemMoves", "gearDrops"] { json[key] = nil }
        let decoded = try JSONDecoder().decode(
            ContentDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded == published)
    }

    /// Built from `create` rather than copied from the repo file, which this
    /// same change upgrades.
    @Test("A version 1 file gains the item tables through upgrade and then reads with no items")
    func upgradeFromVersionOne() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(sql: "DROP TABLE item_recipe_input")
                try db.execute(sql: "DROP TABLE item_recipe")
                try db.execute(sql: "DROP TABLE gear_drop")
                try db.execute(sql: "DROP TABLE item_move")
                try db.execute(sql: "DROP TABLE item")
                try db.execute(sql: "PRAGMA user_version = 1")
            }
            try ContentFile.upgrade(at: url)
            #expect(try userVersion(of: url) == ContentFile.fileVersion)
            let result = try ContentFile.read(at: url)
            #expect(result.problems.isEmpty)
            #expect(result.document.items.isEmpty && result.document.itemMoves.isEmpty
                    && result.document.gearDrops.isEmpty)

            try ContentFile.upgrade(at: url)
            #expect(try userVersion(of: url) == ContentFile.fileVersion)
        }
    }

    @Test("Version 2 upgrades preserve catalogue rows and recipe rows round-trip")
    func upgradeRecipes() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.itemSample(), to: url)
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(sql: "DROP TABLE item_recipe_input")
                try db.execute(sql: "DROP TABLE item_recipe")
                try db.execute(sql: "PRAGMA user_version = 2")
            }
            try ContentFile.upgrade(at: url)
            var document = try ContentFile.read(at: url).document
            #expect(document.items == Self.itemSample().items)
            #expect(document.recipes.isEmpty)
            let id = try #require(document.items.first?.id)
            document.recipes = [.init(id: "fixture", inputs: [.init(itemID: ItemID(rawValue: id), quantity: 2),
                .init(itemID: "fixture-second", quantity: 3)].sorted { $0.itemID.rawValue < $1.itemID.rawValue }, outputID: "fixture-output", outputQuantity: 4, message: "Fixture result.")]
            // The content writer's foreign keys also require the fixture identities.
            let template = try #require(document.items.first)
            var second = template; second.id = "fixture-second"
            var output = template; output.id = "fixture-output"
            document.items += [second, output]
            document.items.sort { $0.position != $1.position ? $0.position < $1.position : $0.id < $1.id }
            try ContentFile.write(document, to: url)
            #expect(try ContentFile.read(at: url).document == document)
        }
    }

    @Test("A blank sell_price is a problem naming the table, the item and the column")
    func blankSellPriceIsAProblem() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO item (id, position, name, kind, sell_price, asset_name) VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: ["ale", 10, "Ale", "food", "  ", "ale"])
            }
            let result = try ContentFile.read(at: url)
            #expect(result.problems.map(\.description) == ["item ale: sell_price must not be blank"])
        }
    }

    @Test("A DataGrip 5.0 in an item integer column reads as 5, and 1/0/true/false read as booleans")
    func itemDataGripQuirks() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO item (id, position, name, kind, sell_price, asset_name, defence, ledger_side, two_handed, sold_in_shop)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["shield", 10.0, "Shield", "armour", 5.0, "shield", "3", "true", "false", "0"])
            }
            let result = try ContentFile.read(at: url)
            let item = try #require(result.document.items.first)
            #expect(result.problems.isEmpty, "\(result.problems)")
            #expect(item.position == 10 && item.sellPrice == 5 && item.defence == 3)
            #expect(item.ledgerSide && !item.twoHanded && !item.soldInShop)
        }
    }

    /// Review Focus 2 of the task brief: a DataGrip-edited row with a blank
    /// cell written as `''`, a cell with surrounding whitespace, a whole
    /// number written as a `REAL`, and two genuinely bad cells.
    @Test("A DataGrip-style row reads leniently, reporting only its two bad cells")
    func dataGripQuirks() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            // Foreign keys off for this one connection: DataGrip's own
            // SQLite driver does not enforce them either, which is exactly
            // how an edit with untrimmed whitespace around a reference
            // (`"  bench  "` below) reaches the file in the first place —
            // GRDB's own default connection (`ContentFile.write`'s) leaves
            // them on.
            var configuration = Configuration()
            configuration.foreignKeysEnabled = false
            let queue = try DatabaseQueue(path: url.path, configuration: configuration)
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO diary (id, position, name, motto, icon) VALUES (?, ?, ?, ?, ?)",
                    arguments: ["road", 1, "Road", "Keep moving forward.", "road"])
                try db.execute(
                    sql: "INSERT INTO movement (id, types, all_of) VALUES (?, ?, ?)",
                    arguments: ["bench", "weight_reps", "bench"])
                try db.execute(
                    sql: """
                        INSERT INTO diary_task
                            (id, diary_id, tier, position, text, detail, check_kind, movement, metres, count, weeks)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["road.easy.quirk", "road", "easy", 1, "A quirky row.", "", "log_lift",
                                "  bench  ", "5 km", 2.0, 2.5])
            }

            let result = try ContentFile.read(at: url)
            let task = try #require(result.document.tasks.first { $0.id == "road.easy.quirk" })
            #expect(task.detail == nil)
            #expect(task.movement == "bench")
            #expect(task.count == 2)
            #expect(task.metres == nil)
            #expect(task.weeks == nil)
            #expect(result.problems.map(\.description) == [
                "diary_task road.easy.quirk: metres must be a number, not \"5 km\"",
                "diary_task road.easy.quirk: weeks must be a whole number, not \"2.5\""
            ])
        }
    }

    /// A blob is unreadable in a text or boolean cell exactly as it is in a
    /// numeric one (review finding 4): reported as a problem, not silently
    /// read as `nil`/`false`. Movements are read before tasks, so a
    /// movement's problem is expected to precede a task's.
    @Test("A blob cell is a problem, not a silent nil or false")
    func blobCellsAreReportedAsProblems() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let blob = Data([0xDE, 0xAD, 0xBE, 0xEF])
            let queue = try DatabaseQueue(path: url.path)
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO diary (id, position, name, motto, icon) VALUES (?, ?, ?, ?, ?)",
                    arguments: ["road", 1, "Road", "Keep moving forward.", "road"])
                try db.execute(
                    sql: "INSERT INTO movement (id, types, all_of, any_title) VALUES (?, ?, ?, ?)",
                    arguments: ["bench", "weight_reps", "bench", blob])
                try db.execute(
                    sql: """
                        INSERT INTO diary_task (id, diary_id, tier, position, text, check_kind, movement, activities)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["road.easy.blob", "road", "easy", 1, "A blob row.", "log_lift", "bench", blob])
            }

            let result = try ContentFile.read(at: url)
            let movement = try #require(result.document.movements.first { $0.id == "bench" })
            let task = try #require(result.document.tasks.first { $0.id == "road.easy.blob" })
            #expect(movement.anyTitle == false)
            #expect(task.activities == nil)
            #expect(result.problems.map(\.description) == [
                "movement bench: any_title must be 0 or 1, not \"<binary data>\"",
                "diary_task road.easy.blob: activities must be text, not \"<binary data>\""
            ])
        }
    }
}
