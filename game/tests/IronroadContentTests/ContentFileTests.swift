import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadContent

/// `ContentFile` against scratch SQLite files only — never the committed
/// `game/content/ironroad-content.sqlite`, which `BuiltInContentTests` reads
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

    @Test("create sets the current user_version and reads as the current document version")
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
                        soldInShop: true, assetName: "iron_sword", damageSkills: "back|shoulders",
                        logGroup: "workouts", logWhenFound: true, examine: "Plain, and sharp enough.",
                        rarity: "rare", sellThousandths: 2_000),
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

    @Test("Rest facts round-trip in the file's order, a blank muscle meaning any")
    func restFactRowsRoundTrip() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            let document = ContentDocument(
                citations: [CitationRow(id: "c1", authors: "A", year: 2020, title: "T", url: "https://example.org")],
                restFacts: [RestFactRow(id: "z-first", position: 10, muscle: "chest", text: "First.", citationID: "c1", evidence: "Table 1."),
                            RestFactRow(id: "a-second", position: 20, muscle: nil, text: "Second.", citationID: "c1", evidence: "Table 2.")])
            // Twice: the second write must clear the facts before their citations.
            try ContentFile.write(document, to: url)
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
        document.restFacts = [RestFactRow(id: "f", position: 1, text: "F.", citationID: "c1", evidence: "E.")]
        let object = try #require(JSONSerialization.jsonObject(with: document.publishJSON()) as? [String: Any])
        #expect(Set(object.keys) == Set(ContentDocument.publishKeys))
    }

    @Test("A published document without the item keys decodes with them empty")
    func oldDocumentDecodesWithoutItems() throws {
        let published = ContentDocument(diaries: Self.sampleDocument().diaries)
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(published)) as? [String: Any])
        for key in ["items", "itemMoves", "gearDrops", "restFacts"] { json[key] = nil }
        let decoded = try JSONDecoder().decode(
            ContentDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded == published)
    }

    @Test("An item written before the six newest columns existed decodes with them blank")
    func oldItemDecodesWithoutNewColumns() throws {
        let item = ItemRow(id: "ale", position: 20, name: "Ale", kind: "food", sellPrice: 7, assetName: "ale")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        for key in ["damageSkills", "logGroup", "logWhenFound", "examine", "rarity", "sellThousandths"] { json[key] = nil }
        #expect(try JSONDecoder().decode(ItemRow.self, from: JSONSerialization.data(withJSONObject: json)) == item)
    }

    /// The item tables as versions 2 and 3 made them, written out because the
    /// tool no longer makes them this way.
    private static let versionTwoTables = """
        CREATE TABLE item (
            id                TEXT PRIMARY KEY,
            position          INTEGER NOT NULL,
            name              TEXT NOT NULL,
            kind              TEXT NOT NULL,
            slot              TEXT,
            requirement_skill TEXT,
            requirement_level INTEGER,
            set_id            TEXT,
            defence           INTEGER NOT NULL DEFAULT 0,
            heals             INTEGER NOT NULL DEFAULT 0,
            potion            TEXT,
            potion_percent    INTEGER NOT NULL DEFAULT 0,
            sell_price        INTEGER NOT NULL,
            ledger_side       INTEGER NOT NULL DEFAULT 0,
            two_handed        INTEGER NOT NULL DEFAULT 0,
            sold_in_shop      INTEGER NOT NULL DEFAULT 1,
            asset_name        TEXT NOT NULL
        );
        CREATE TABLE item_move (
            item_id         TEXT NOT NULL REFERENCES item(id),
            position        INTEGER NOT NULL,
            name            TEXT NOT NULL,
            power           INTEGER NOT NULL,
            damage_type     TEXT NOT NULL,
            stamina_cost    INTEGER NOT NULL,
            stagger_percent INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (item_id, position)
        );
        CREATE TABLE gear_drop (
            item_id TEXT PRIMARY KEY REFERENCES item(id),
            one_in  REAL NOT NULL
        );
        INSERT INTO item (id, position, name, kind, slot, requirement_skill, requirement_level, sell_price, asset_name)
            VALUES ('iron_sword', 10, 'Iron Sword', 'weapon', 'weapon', 'back', 5, 120, 'iron_sword');
        INSERT INTO item (id, position, name, kind, heals, sell_price, ledger_side, sold_in_shop, asset_name)
            VALUES ('ale', 20, 'Ale', 'food', 3, 7, 1, 0, 'ale');
        INSERT INTO item_move VALUES ('iron_sword', 1, 'Slash', 4, 'slash', 1, 0), ('iron_sword', 2, 'Cleave', 9, 'slash', 2, 15);
        INSERT INTO gear_drop VALUES ('iron_sword', 12.5);
        """

    private static let versionThreeTables = """
        CREATE TABLE item_recipe (
            id TEXT PRIMARY KEY,
            output_id TEXT NOT NULL REFERENCES item(id),
            output_quantity INTEGER NOT NULL,
            message TEXT NOT NULL
        );
        CREATE TABLE item_recipe_input (
            recipe_id TEXT NOT NULL REFERENCES item_recipe(id),
            item_id TEXT NOT NULL REFERENCES item(id),
            quantity INTEGER NOT NULL,
            PRIMARY KEY (recipe_id, item_id)
        );
        INSERT INTO item_recipe VALUES ('ale', 'ale', 2, 'You wait.');
        INSERT INTO item_recipe_input VALUES ('ale', 'iron_sword', 1);
        """

    private static let versionFiveTables = """
        CREATE TABLE rest_fact (
            id          TEXT PRIMARY KEY,
            position    INTEGER NOT NULL,
            muscle      TEXT,
            text        TEXT NOT NULL,
            citation_id TEXT NOT NULL REFERENCES citation(id),
            evidence    TEXT NOT NULL
        );
        INSERT INTO citation (id, authors, year, title, url) VALUES ('c1', 'A', 2020, 'T', 'https://example.org');
        INSERT INTO rest_fact VALUES ('rest', 10, 'chest', 'Rest.', 'c1', 'Table 1.');
        """

    /// A file as the tool left it at `version`, with rows in every table that
    /// version had, and the document those rows make.
    private func makeOldFile(version: Int, at url: URL) throws -> ContentDocument {
        try ContentFile.create(at: url)
        var document = Self.sampleDocument()
        try ContentFile.write(document, to: url)
        try DatabaseQueue(path: url.path).write { db in
            for table in ["rest_fact", "item_recipe_input", "item_recipe", "gear_drop", "item_move", "item"] {
                try db.execute(sql: "DROP TABLE \(table)")
            }
            if version >= 2 { try db.execute(sql: Self.versionTwoTables) }
            if version >= 3 { try db.execute(sql: Self.versionThreeTables) }
            if version >= 5 { try db.execute(sql: Self.versionFiveTables) }
            try db.execute(sql: "PRAGMA user_version = \(version)")
        }
        if version >= 2 {
            document.items = [
                ItemRow(id: "iron_sword", position: 10, name: "Iron Sword", kind: "weapon", slot: "weapon",
                        requirementSkill: "back", requirementLevel: 5, sellPrice: 120, assetName: "iron_sword"),
                ItemRow(id: "ale", position: 20, name: "Ale", kind: "food", heals: 3, sellPrice: 7,
                        ledgerSide: true, soldInShop: false, assetName: "ale")
            ]
            document.itemMoves = Self.itemSample().itemMoves
            document.gearDrops = Self.itemSample().gearDrops
        }
        if version >= 3 {
            document.recipes = [ItemRecipe(id: "ale", inputs: [ItemStack(itemID: "iron_sword", quantity: 1)],
                                           outputID: "ale", outputQuantity: 2, message: "You wait.")]
        }
        if version >= 5 {
            document.citations = [CitationRow(id: "c1", authors: "A", year: 2020, title: "T", url: "https://example.org")]
            document.restFacts = [RestFactRow(id: "rest", position: 10, muscle: "chest", text: "Rest.", citationID: "c1", evidence: "Table 1.")]
        }
        return document
    }

    private func itemColumns(of url: URL) throws -> [String] {
        try DatabaseQueue(path: url.path).read { db in
            try Row.fetchAll(db, sql: "PRAGMA table_info(item)").map { "\($0)" }
        }
    }

    @Test("A file at every older version keeps every row through an upgrade, with the new cells blank",
          arguments: 1..<ContentFile.fileVersion)
    func upgradesFromEveryOlderVersion(_ version: Int) throws {
        try withScratchFile { url in
            let expected = try makeOldFile(version: version, at: url)
            for _ in 1...2 {
                #expect(try ContentFile.upgrade(at: url) == [])
                #expect(try userVersion(of: url) == ContentFile.fileVersion)
                let result = try ContentFile.read(at: url)
                #expect(result.problems.isEmpty, "\(result.problems)")
                #expect(result.document == expected)
            }
            // An upgraded file is laid out like a new one, and takes new rows.
            try withScratchFile { fresh in
                try ContentFile.create(at: fresh)
                #expect(try itemColumns(of: url) == itemColumns(of: fresh))
            }
            try ContentFile.write(Self.itemSample(), to: url)
            #expect(try ContentFile.read(at: url).document == Self.itemSample())
        }
    }

    /// Either order works: the columns by hand and then the check, or the
    /// check first.
    @Test("An upgrade adds only the item columns that are missing, and keeps what was typed in the others")
    func upgradeAddsOnlyMissingColumns() throws {
        try withScratchFile { url in
            _ = try makeOldFile(version: 3, at: url)
            try DatabaseQueue(path: url.path).write { db in
                try db.execute(sql: "ALTER TABLE item ADD COLUMN damage_skills TEXT; ALTER TABLE item ADD COLUMN rarity TEXT")
                try db.execute(sql: "UPDATE item SET damage_skills = 'back|shoulders', rarity = 'rare' WHERE id = 'iron_sword'")
            }
            #expect(try ContentFile.upgrade(at: url) == [])
            #expect(try userVersion(of: url) == ContentFile.fileVersion)
            let result = try ContentFile.read(at: url)
            #expect(result.problems.isEmpty, "\(result.problems)")
            #expect(result.document.items.map(\.damageSkills) == ["back|shoulders", nil])
            #expect(result.document.items.map(\.rarity) == ["rare", nil])
            #expect(result.document.items.map(\.logGroup) == [nil, nil])
        }
    }

    /// A column dropped by hand, or a version typed in by hand.
    @Test("A current file that lacks an item column gets it back blank, and says so",
          arguments: ["damage_skills", "log_group", "log_when_found", "examine", "rarity", "sell_thousandths"])
    func currentFileLacksAColumn(_ column: String) throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.itemSample(), to: url)
            try DatabaseQueue(path: url.path).write { try $0.execute(sql: "ALTER TABLE item DROP COLUMN \(column)") }
            #expect(try ContentFile.upgrade(at: url) == [column])
            // Reading a file that lacks one stops the whole run, so ask first.
            let columns = try DatabaseQueue(path: url.path).read { try $0.columns(in: "item").map(\.name) }
            try #require(columns.contains(column))

            var expected = Self.itemSample()
            switch column {
            case "damage_skills": expected.items[0].damageSkills = nil
            case "log_group": expected.items[0].logGroup = nil
            case "log_when_found": expected.items[0].logWhenFound = false
            case "examine": expected.items[0].examine = nil
            case "rarity": expected.items[0].rarity = nil
            default: expected.items[0].sellThousandths = nil
            }
            #expect(try ContentFile.read(at: url).document == expected)
        }
    }

    @Test("A current file with every column is left exactly as it was")
    func currentFileIsUntouched() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.itemSample(), to: url)
            let before = try Data(contentsOf: url)
            #expect(try ContentFile.upgrade(at: url) == [])
            #expect(try Data(contentsOf: url) == before)
        }
    }

    @Test("A file with no version, or one from a newer tool, is refused and left alone", arguments: [0, ContentFile.fileVersion + 1])
    func unknownVersionIsRefused(_ version: Int) throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try DatabaseQueue(path: url.path).write { try $0.execute(sql: "PRAGMA user_version = \(version)") }
            #expect(throws: ContentFileError.self) { try ContentFile.upgrade(at: url) }
            #expect(try userVersion(of: url) == version)
        }
    }

    @Test("Recipe rows round-trip")
    func recipeRowsRoundTrip() throws {
        try withScratchFile { url in
            try ContentFile.create(at: url)
            try ContentFile.write(Self.itemSample(), to: url)
            var document = try ContentFile.read(at: url).document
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
                        INSERT INTO item (id, position, name, kind, sell_price, asset_name, defence, ledger_side, two_handed, sold_in_shop,
                                          damage_skills, log_group, log_when_found, examine, rarity, sell_thousandths)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: ["shield", 10.0, "Shield", "armour", 5.0, "shield", "3", "true", "false", "0",
                                "", " workouts ", "1", "  ", "rare\n", 2000.0])
            }
            let result = try ContentFile.read(at: url)
            let item = try #require(result.document.items.first)
            #expect(result.problems.isEmpty, "\(result.problems)")
            #expect(item.position == 10 && item.sellPrice == 5 && item.defence == 3)
            #expect(item.ledgerSide && !item.twoHanded && !item.soldInShop)
            #expect(item.damageSkills == nil && item.logGroup == "workouts" && item.logWhenFound)
            #expect(item.examine == nil && item.rarity == "rare" && item.sellThousandths == 2_000)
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
