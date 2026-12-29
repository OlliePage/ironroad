import Foundation
import GRDB
import IronroadCore

/// Reads and writes `game/content/ironroad-content.sqlite`: the spec's four
/// diary tables (`docs/superpowers/specs/2026-09-23-content-pipeline-and-live-diaries-design.md`,
/// section 1), the four exercise attribution tables added on 12 Oct 2026, and
/// the three item tables (`item`, `item_move`, `gear_drop`) added on 14 Oct 2026,
/// and `rest_fact` and the items' prices added on 28 Dec 2026. This is the only place that knows the file's SQL
/// shape — everything else in the pipeline works with `ContentDocument`.
public enum ContentFile {
    public static let defaultPath = "game/content/ironroad-content.sqlite"

    /// The file's own `PRAGMA user_version`: 1 had the diary and attribution
    /// tables, 2 adds items, 3 adds mixing recipes, 4 adds the first five
    /// columns in `itemColumns`, 5 adds rest facts and 6 adds
    /// `sell_thousandths`. Separate from
    /// `ContentDocument.currentSchemaVersion`, which is the shape a publish
    /// carries and stays 1 until items are published.
    public static let fileVersion = 6

    /// Creates a fresh file at `url` holding the empty tables and the
    /// current `fileVersion`. Deletes and replaces anything already at
    /// `url`, so a stale or partially-written file never lingers half
    /// upgraded — `write` is the one place that fills the tables in.
    public static func create(at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        let queue = try DatabaseQueue(path: url.path)
        try queue.write { db in
            try db.execute(sql: """
                CREATE TABLE diary (
                    id       TEXT PRIMARY KEY,
                    position INTEGER NOT NULL,
                    name     TEXT NOT NULL,
                    motto    TEXT NOT NULL,
                    icon     TEXT NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE movement (
                    id                       TEXT PRIMARY KEY,
                    note                     TEXT,
                    types                    TEXT NOT NULL,
                    any_of                   TEXT,
                    all_of                   TEXT,
                    none_of                  TEXT,
                    exact_titles             TEXT,
                    primary_muscles          TEXT,
                    excluded_primary_muscles TEXT,
                    any_title                INTEGER NOT NULL DEFAULT 0
                )
                """)
            try db.execute(sql: """
                CREATE TABLE diary_task (
                    id               TEXT PRIMARY KEY,
                    diary_id         TEXT NOT NULL REFERENCES diary(id),
                    tier             TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
                    position         INTEGER NOT NULL,
                    text             TEXT NOT NULL,
                    detail           TEXT,
                    check_kind       TEXT NOT NULL,
                    movement         TEXT REFERENCES movement(id),
                    movements        TEXT,
                    activities       TEXT,
                    count            INTEGER,
                    repetitions      INTEGER,
                    body_mass_ratio  REAL,
                    kilograms        REAL,
                    metres           REAL,
                    seconds          REAL,
                    minutes          REAL,
                    window_hours     REAL,
                    weeks            INTEGER
                )
                """)
            try db.execute(sql: """
                CREATE TABLE diary_reward (
                    diary_id TEXT NOT NULL REFERENCES diary(id),
                    tier     TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
                    item_id  TEXT NOT NULL,
                    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
                    PRIMARY KEY (diary_id, tier, item_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE exercise_attribution (
                    template_id  TEXT PRIMARY KEY,
                    title        TEXT NOT NULL,
                    movement_key TEXT NOT NULL,
                    basis        TEXT NOT NULL,
                    confidence   TEXT NOT NULL,
                    rationale    TEXT,
                    notes        TEXT,
                    verification TEXT
                )
                """)
            try db.execute(sql: """
                CREATE TABLE exercise_attribution_skill (
                    template_id TEXT NOT NULL REFERENCES exercise_attribution(template_id),
                    skill       TEXT NOT NULL,
                    role        TEXT NOT NULL,
                    PRIMARY KEY (template_id, skill)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE citation (
                    id      TEXT PRIMARY KEY,
                    authors TEXT NOT NULL,
                    year    INTEGER NOT NULL,
                    title   TEXT NOT NULL,
                    source  TEXT,
                    url     TEXT NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE exercise_attribution_citation (
                    template_id TEXT NOT NULL REFERENCES exercise_attribution(template_id),
                    citation_id TEXT NOT NULL REFERENCES citation(id),
                    PRIMARY KEY (template_id, citation_id)
                )
                """)
            try createItemTables(db)
            try createRecipeTables(db)
            try addItemColumns(db)
            try createRestFactTable(db)
            try db.execute(sql: "PRAGMA user_version = \(fileVersion)")
        }
    }

    /// The item tables as version 2 made them. `addItemColumns` adds the rest.
    private static func createItemTables(_ db: Database) throws {
        try db.execute(sql: """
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
            )
            """)
        try db.execute(sql: """
            CREATE TABLE item_move (
                item_id         TEXT NOT NULL REFERENCES item(id),
                position        INTEGER NOT NULL,
                name            TEXT NOT NULL,
                power           INTEGER NOT NULL,
                damage_type     TEXT NOT NULL,
                stamina_cost    INTEGER NOT NULL,
                stagger_percent INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (item_id, position)
            )
            """)
        try db.execute(sql: """
            CREATE TABLE gear_drop (
                item_id TEXT PRIMARY KEY REFERENCES item(id),
                one_in  REAL NOT NULL
            )
            """)
    }

    private static func createRecipeTables(_ db: Database) throws {
        try db.execute(sql: """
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
            """)
    }

    private static func createRestFactTable(_ db: Database) throws {
        try db.execute(sql: """
            CREATE TABLE rest_fact (
                id          TEXT PRIMARY KEY,
                position    INTEGER NOT NULL,
                muscle      TEXT,
                text        TEXT NOT NULL,
                citation_id TEXT NOT NULL REFERENCES citation(id),
                evidence    TEXT NOT NULL
            )
            """)
    }

    /// What each item used to need in Swift, as cells: the skills it hits
    /// with, its place in the item log, its description and its rarity. Then
    /// what the shop pays for it, in thousandths of a Kinetic.
    private static let itemColumns = [
        (name: "damage_skills", type: "TEXT"),
        (name: "log_group", type: "TEXT"),
        (name: "log_when_found", type: "INTEGER NOT NULL DEFAULT 0"),
        (name: "examine", type: "TEXT"),
        (name: "rarity", type: "TEXT"),
        (name: "sell_thousandths", type: "INTEGER")
    ]

    /// Adds whichever of `itemColumns` the table lacks, and names them. A file
    /// can have them already without its version saying so, or the other way
    /// round, when SQL was run by hand.
    @discardableResult
    private static func addItemColumns(_ db: Database) throws -> [String] {
        let present = try db.columns(in: "item").map(\.name)
        let missing = itemColumns.filter { !present.contains($0.name) }
        for column in missing {
            try db.execute(sql: "ALTER TABLE item ADD COLUMN \(column.name) \(column.type)")
        }
        return missing.map(\.name)
    }

    /// Brings an older file up to `fileVersion` by adding the tables and item
    /// columns it lacks, leaving every existing row alone. Any other version is
    /// refused rather than guessed at.
    ///
    /// A current file should lack nothing and is then untouched. An item column
    /// it does lack is added blank, because reading the file without it would
    /// stop the whole run, and is returned, because whatever it held is gone.
    public static func upgrade(at url: URL) throws -> [String] {
        let queue = try DatabaseQueue(path: url.path)
        return try queue.write { db in
            let version = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
            if version == fileVersion { return try addItemColumns(db) }
            guard (1..<fileVersion).contains(version) else { throw ContentFileError.unsupportedVersion(version) }
            if version < 2 { try createItemTables(db) }
            if version < 3 { try createRecipeTables(db) }
            try addItemColumns(db)
            if version < 5 { try createRestFactTable(db) }
            try db.execute(sql: "PRAGMA user_version = \(fileVersion)")
            return []
        }
    }

    /// Replaces every row in `url` with `document`'s, in one transaction:
    /// every table is cleared and reinserted, so a reader never observes a
    /// half-written file. `url` must already hold the schema `create` makes.
    public static func write(_ document: ContentDocument, to url: URL) throws {
        let queue = try DatabaseQueue(path: url.path)
        try queue.write { db in
            try db.execute(sql: "DELETE FROM item_recipe_input")
            try db.execute(sql: "DELETE FROM item_recipe")
            try db.execute(sql: "DELETE FROM gear_drop")
            try db.execute(sql: "DELETE FROM item_move")
            try db.execute(sql: "DELETE FROM item")
            try db.execute(sql: "DELETE FROM exercise_attribution_citation")
            try db.execute(sql: "DELETE FROM exercise_attribution_skill")
            try db.execute(sql: "DELETE FROM exercise_attribution")
            try db.execute(sql: "DELETE FROM rest_fact")
            try db.execute(sql: "DELETE FROM citation")
            try db.execute(sql: "DELETE FROM diary_reward")
            try db.execute(sql: "DELETE FROM diary_task")
            try db.execute(sql: "DELETE FROM movement")
            try db.execute(sql: "DELETE FROM diary")

            for row in document.diaries {
                try db.execute(
                    sql: "INSERT INTO diary (id, position, name, motto, icon) VALUES (?, ?, ?, ?, ?)",
                    arguments: [row.id, row.position, row.name, row.motto, row.icon])
            }
            for row in document.movements {
                try db.execute(
                    sql: """
                        INSERT INTO movement
                            (id, note, types, any_of, all_of, none_of, exact_titles,
                             primary_muscles, excluded_primary_muscles, any_title)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [row.id, row.note, row.types, row.anyOf, row.allOf, row.noneOf,
                                row.exactTitles, row.primaryMuscles, row.excludedPrimaryMuscles, row.anyTitle])
            }
            for row in document.tasks {
                try db.execute(
                    sql: """
                        INSERT INTO diary_task
                            (id, diary_id, tier, position, text, detail, check_kind, movement, movements,
                             activities, count, repetitions, body_mass_ratio, kilograms, metres, seconds,
                             minutes, window_hours, weeks)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [row.id, row.diaryID, row.tier, row.position, row.text, row.detail,
                                row.checkKind, row.movement, row.movements, row.activities, row.count,
                                row.repetitions, row.bodyMassRatio, row.kilograms, row.metres, row.seconds,
                                row.minutes, row.windowHours, row.weeks])
            }
            for row in document.rewards {
                try db.execute(
                    sql: "INSERT INTO diary_reward (diary_id, tier, item_id, quantity) VALUES (?, ?, ?, ?)",
                    arguments: [row.diaryID, row.tier, row.itemID, row.quantity])
            }
            for row in document.citations {
                try db.execute(
                    sql: "INSERT INTO citation (id, authors, year, title, source, url) VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: [row.id, row.authors, row.year, row.title, row.source, row.url])
            }
            for row in document.restFacts {
                try db.execute(
                    sql: "INSERT INTO rest_fact (id, position, muscle, text, citation_id, evidence) VALUES (?, ?, ?, ?, ?, ?)",
                    arguments: [row.id, row.position, row.muscle, row.text, row.citationID, row.evidence])
            }
            for row in document.attribution {
                try db.execute(
                    sql: """
                        INSERT INTO exercise_attribution
                            (template_id, title, movement_key, basis, confidence, rationale, notes, verification)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [row.templateID, row.title, row.movementKey, row.basis, row.confidence,
                                row.rationale, row.notes, row.verification])
            }
            for row in document.attributionSkills {
                try db.execute(
                    sql: "INSERT INTO exercise_attribution_skill (template_id, skill, role) VALUES (?, ?, ?)",
                    arguments: [row.templateID, row.skill, row.role])
            }
            for row in document.attributionCitations {
                try db.execute(
                    sql: "INSERT INTO exercise_attribution_citation (template_id, citation_id) VALUES (?, ?)",
                    arguments: [row.templateID, row.citationID])
            }
            for row in document.items {
                try db.execute(
                    sql: """
                        INSERT INTO item
                            (id, position, name, kind, slot, requirement_skill, requirement_level, set_id,
                             defence, heals, potion, potion_percent, sell_price, ledger_side, two_handed,
                             sold_in_shop, asset_name, damage_skills, log_group, log_when_found, examine, rarity,
                             sell_thousandths)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [row.id, row.position, row.name, row.kind, row.slot, row.requirementSkill,
                                row.requirementLevel, row.setID, row.defence, row.heals, row.potion,
                                row.potionPercent, row.sellPrice, row.ledgerSide, row.twoHanded,
                                row.soldInShop, row.assetName, row.damageSkills, row.logGroup,
                                row.logWhenFound, row.examine, row.rarity, row.sellThousandths])
            }
            for row in document.itemMoves {
                try db.execute(
                    sql: """
                        INSERT INTO item_move
                            (item_id, position, name, power, damage_type, stamina_cost, stagger_percent)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [row.itemID, row.position, row.name, row.power, row.damageType,
                                row.staminaCost, row.staggerPercent])
            }
            for row in document.recipes {
                try db.execute(sql: "INSERT INTO item_recipe (id, output_id, output_quantity, message) VALUES (?, ?, ?, ?)",
                    arguments: [row.id, row.outputID.rawValue, row.outputQuantity, row.message])
                for input in row.inputs {
                    try db.execute(sql: "INSERT INTO item_recipe_input (recipe_id, item_id, quantity) VALUES (?, ?, ?)",
                        arguments: [row.id, input.itemID.rawValue, input.quantity])
                }
            }
            for row in document.gearDrops {
                try db.execute(
                    sql: "INSERT INTO gear_drop (item_id, one_in) VALUES (?, ?)",
                    arguments: [row.itemID, row.oneIn])
            }
        }
    }

    /// Reads `url` read-only, so a check can never modify the tracked file.
    /// Every cell is read leniently: blank (`NULL`, `''` or whitespace-only)
    /// becomes `nil`; a numeric cell holding a whole number written as text
    /// or as a `REAL` (DataGrip's `5.0` in an `INTEGER` column) reads as the
    /// number; anything else unreadable becomes a `ContentProblem` naming
    /// the table, row and column, and the field reads as `nil` (or `0` for a
    /// column with no optional to fall back to) so the rest of the row still
    /// decodes. These are read-time parse problems, distinct from
    /// `ContentChecker`'s business-rule problems, which run on the document
    /// this returns.
    public static func read(at url: URL) throws -> ContentReadResult {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)

        return try queue.read { db in
            var problems: [ContentProblem] = []
            func record(_ problem: ContentProblem?) {
                if let problem { problems.append(problem) }
            }

            // A file at the current file version reads as the current
            // document version; anything else keeps its own number, so the
            // checker still refuses a file from a future schema.
            let userVersion = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? ContentDocument.currentSchemaVersion
            let schemaVersion = userVersion == fileVersion ? ContentDocument.currentSchemaVersion : userVersion

            let diaries = try Row.fetchAll(db, sql: "SELECT * FROM diary ORDER BY id").map { row -> DiaryRow in
                let id = requiredText(row, "id")
                let (position, positionProblem) = requiredInt(row, "position", table: "diary", id: id)
                record(positionProblem)
                return DiaryRow(id: id, position: position, name: requiredText(row, "name"),
                                 motto: requiredText(row, "motto"), icon: requiredText(row, "icon"))
            }

            // Every nullable cell (text or boolean) is read into a `let`
            // first, in the SQL table's own column order, for the same
            // reason the task loop below does: deterministic problem order,
            // independent of Swift's own argument-evaluation order.
            let movements = try Row.fetchAll(db, sql: "SELECT * FROM movement ORDER BY id").map { row -> MovementRow in
                let id = requiredText(row, "id")
                let (note, noteProblem) = textCell(row, "note", table: "movement", id: id)
                record(noteProblem)
                let (anyOf, anyOfProblem) = textCell(row, "any_of", table: "movement", id: id)
                record(anyOfProblem)
                let (allOf, allOfProblem) = textCell(row, "all_of", table: "movement", id: id)
                record(allOfProblem)
                let (noneOf, noneOfProblem) = textCell(row, "none_of", table: "movement", id: id)
                record(noneOfProblem)
                let (exactTitles, exactTitlesProblem) = textCell(row, "exact_titles", table: "movement", id: id)
                record(exactTitlesProblem)
                let (primaryMuscles, primaryMusclesProblem) = textCell(row, "primary_muscles", table: "movement", id: id)
                record(primaryMusclesProblem)
                let (excludedPrimaryMuscles, excludedPrimaryMusclesProblem) =
                    textCell(row, "excluded_primary_muscles", table: "movement", id: id)
                record(excludedPrimaryMusclesProblem)
                let (anyTitle, anyTitleProblem) = boolCell(row, "any_title", table: "movement", id: id)
                record(anyTitleProblem)
                return MovementRow(
                    id: id, note: note, types: requiredText(row, "types"), anyOf: anyOf, allOf: allOf, noneOf: noneOf,
                    exactTitles: exactTitles, primaryMuscles: primaryMuscles,
                    excludedPrimaryMuscles: excludedPrimaryMuscles, anyTitle: anyTitle)
            }

            // Every nullable or numeric cell is read into a `let` first, in
            // the SQL table's own column order, before `DiaryTaskRow` is
            // built from those already-computed values — so a row with more
            // than one bad cell always reports its problems in that same
            // fixed order, independent of Swift's own argument-evaluation
            // order.
            let tasks = try Row.fetchAll(db, sql: "SELECT * FROM diary_task ORDER BY id").map { row -> DiaryTaskRow in
                let id = requiredText(row, "id")
                let (position, positionProblem) = requiredInt(row, "position", table: "diary_task", id: id)
                record(positionProblem)

                let (detail, detailProblem) = textCell(row, "detail", table: "diary_task", id: id)
                record(detailProblem)
                let (movement, movementProblem) = textCell(row, "movement", table: "diary_task", id: id)
                record(movementProblem)
                let (movements, movementsProblem) = textCell(row, "movements", table: "diary_task", id: id)
                record(movementsProblem)
                let (activities, activitiesProblem) = textCell(row, "activities", table: "diary_task", id: id)
                record(activitiesProblem)

                let (count, countProblem) = intCell(row, "count", table: "diary_task", id: id)
                record(countProblem)
                let (repetitions, repetitionsProblem) = intCell(row, "repetitions", table: "diary_task", id: id)
                record(repetitionsProblem)
                let (bodyMassRatio, bodyMassRatioProblem) = doubleCell(row, "body_mass_ratio", table: "diary_task", id: id)
                record(bodyMassRatioProblem)
                let (kilograms, kilogramsProblem) = doubleCell(row, "kilograms", table: "diary_task", id: id)
                record(kilogramsProblem)
                let (metres, metresProblem) = doubleCell(row, "metres", table: "diary_task", id: id)
                record(metresProblem)
                let (seconds, secondsProblem) = doubleCell(row, "seconds", table: "diary_task", id: id)
                record(secondsProblem)
                let (minutes, minutesProblem) = doubleCell(row, "minutes", table: "diary_task", id: id)
                record(minutesProblem)
                let (windowHours, windowHoursProblem) = doubleCell(row, "window_hours", table: "diary_task", id: id)
                record(windowHoursProblem)
                let (weeks, weeksProblem) = intCell(row, "weeks", table: "diary_task", id: id)
                record(weeksProblem)

                return DiaryTaskRow(
                    id: id, diaryID: requiredText(row, "diary_id"), tier: requiredText(row, "tier"),
                    position: position, text: requiredText(row, "text"), detail: detail,
                    checkKind: requiredText(row, "check_kind"), movement: movement,
                    movements: movements, activities: activities,
                    count: count, repetitions: repetitions, bodyMassRatio: bodyMassRatio, kilograms: kilograms,
                    metres: metres, seconds: seconds, minutes: minutes, windowHours: windowHours, weeks: weeks)
            }

            let rewards = try Row.fetchAll(db, sql: "SELECT * FROM diary_reward ORDER BY diary_id, tier, item_id")
                .map { row -> DiaryRewardRow in
                    let diaryID = requiredText(row, "diary_id")
                    let tier = requiredText(row, "tier")
                    let itemID = requiredText(row, "item_id")
                    let (quantity, quantityProblem) = requiredInt(
                        row, "quantity", table: "diary_reward", id: "\(diaryID).\(tier).\(itemID)")
                    record(quantityProblem)
                    return DiaryRewardRow(diaryID: diaryID, tier: tier, itemID: itemID, quantity: quantity)
                }

            let attribution = try Row.fetchAll(db, sql: "SELECT * FROM exercise_attribution ORDER BY template_id")
                .map { row -> ExerciseAttributionRow in
                    let id = requiredText(row, "template_id")
                    let (rationale, rationaleProblem) = textCell(row, "rationale", table: "exercise_attribution", id: id)
                    record(rationaleProblem)
                    let (notes, notesProblem) = textCell(row, "notes", table: "exercise_attribution", id: id)
                    record(notesProblem)
                    let (verification, verificationProblem) = textCell(row, "verification", table: "exercise_attribution", id: id)
                    record(verificationProblem)
                    return ExerciseAttributionRow(
                        templateID: id, title: requiredText(row, "title"), movementKey: requiredText(row, "movement_key"),
                        basis: requiredText(row, "basis"), confidence: requiredText(row, "confidence"),
                        rationale: rationale, notes: notes, verification: verification)
                }
            let attributionSkills = try Row.fetchAll(
                db, sql: "SELECT * FROM exercise_attribution_skill ORDER BY template_id, skill"
            ).map { row in
                ExerciseAttributionSkillRow(
                    templateID: requiredText(row, "template_id"), skill: requiredText(row, "skill"),
                    role: requiredText(row, "role"))
            }
            let citations = try Row.fetchAll(db, sql: "SELECT * FROM citation ORDER BY id").map { row -> CitationRow in
                let id = requiredText(row, "id")
                let (year, yearProblem) = requiredInt(row, "year", table: "citation", id: id)
                record(yearProblem)
                let (source, sourceProblem) = textCell(row, "source", table: "citation", id: id)
                record(sourceProblem)
                return CitationRow(id: id, authors: requiredText(row, "authors"), year: year,
                                   title: requiredText(row, "title"), source: source, url: requiredText(row, "url"))
            }
            let attributionCitations = try Row.fetchAll(
                db, sql: "SELECT * FROM exercise_attribution_citation ORDER BY template_id, citation_id"
            ).map { row in
                ExerciseAttributionCitationRow(
                    templateID: requiredText(row, "template_id"), citationID: requiredText(row, "citation_id"))
            }

            // Every cell is read into a `let` first, in the SQL table's own
            // column order, so a row with several bad cells reports them in
            // one fixed order.
            let items = try Row.fetchAll(db, sql: "SELECT * FROM item ORDER BY position, id").map { row -> ItemRow in
                let id = requiredText(row, "id")
                let (position, positionProblem) = mandatoryInt(row, "position", table: "item", id: id)
                record(positionProblem)
                let (slot, slotProblem) = textCell(row, "slot", table: "item", id: id)
                record(slotProblem)
                let (requirementSkill, requirementSkillProblem) =
                    textCell(row, "requirement_skill", table: "item", id: id)
                record(requirementSkillProblem)
                let (requirementLevel, requirementLevelProblem) =
                    intCell(row, "requirement_level", table: "item", id: id)
                record(requirementLevelProblem)
                let (setID, setIDProblem) = textCell(row, "set_id", table: "item", id: id)
                record(setIDProblem)
                let (defence, defenceProblem) = requiredInt(row, "defence", table: "item", id: id)
                record(defenceProblem)
                let (heals, healsProblem) = requiredInt(row, "heals", table: "item", id: id)
                record(healsProblem)
                let (potion, potionProblem) = textCell(row, "potion", table: "item", id: id)
                record(potionProblem)
                let (potionPercent, potionPercentProblem) = requiredInt(row, "potion_percent", table: "item", id: id)
                record(potionPercentProblem)
                let (sellPrice, sellPriceProblem) = mandatoryInt(row, "sell_price", table: "item", id: id)
                record(sellPriceProblem)
                let (ledgerSide, ledgerSideProblem) = boolCell(row, "ledger_side", table: "item", id: id)
                record(ledgerSideProblem)
                let (twoHanded, twoHandedProblem) = boolCell(row, "two_handed", table: "item", id: id)
                record(twoHandedProblem)
                let (soldInShop, soldInShopProblem) = boolCell(row, "sold_in_shop", table: "item", id: id)
                record(soldInShopProblem)
                let (damageSkills, damageSkillsProblem) = textCell(row, "damage_skills", table: "item", id: id)
                record(damageSkillsProblem)
                let (logGroup, logGroupProblem) = textCell(row, "log_group", table: "item", id: id)
                record(logGroupProblem)
                let (logWhenFound, logWhenFoundProblem) = boolCell(row, "log_when_found", table: "item", id: id)
                record(logWhenFoundProblem)
                let (examine, examineProblem) = textCell(row, "examine", table: "item", id: id)
                record(examineProblem)
                let (rarity, rarityProblem) = textCell(row, "rarity", table: "item", id: id)
                record(rarityProblem)
                let (sellThousandths, sellThousandthsProblem) = intCell(row, "sell_thousandths", table: "item", id: id)
                record(sellThousandthsProblem)
                return ItemRow(
                    id: id, position: position, name: requiredText(row, "name"), kind: requiredText(row, "kind"),
                    slot: slot, requirementSkill: requirementSkill, requirementLevel: requirementLevel, setID: setID,
                    defence: defence, heals: heals, potion: potion, potionPercent: potionPercent,
                    sellPrice: sellPrice, ledgerSide: ledgerSide, twoHanded: twoHanded, soldInShop: soldInShop,
                    assetName: requiredText(row, "asset_name"), damageSkills: damageSkills, logGroup: logGroup,
                    logWhenFound: logWhenFound, examine: examine, rarity: rarity,
                    sellThousandths: sellThousandths.map(Int64.init))
            }
            let itemMoves = try Row.fetchAll(db, sql: "SELECT * FROM item_move ORDER BY item_id, position")
                .map { row -> ItemMoveRow in
                    let itemID = requiredText(row, "item_id")
                    let (position, positionProblem) = mandatoryInt(
                        row, "position", table: "item_move", id: "\(itemID).?")
                    record(positionProblem)
                    let id = "\(itemID).\(position)"
                    let (power, powerProblem) = mandatoryInt(row, "power", table: "item_move", id: id)
                    record(powerProblem)
                    let (staminaCost, staminaCostProblem) = mandatoryInt(row, "stamina_cost", table: "item_move", id: id)
                    record(staminaCostProblem)
                    let (staggerPercent, staggerPercentProblem) =
                        requiredInt(row, "stagger_percent", table: "item_move", id: id)
                    record(staggerPercentProblem)
                    return ItemMoveRow(
                        itemID: itemID, position: position, name: requiredText(row, "name"), power: power,
                        damageType: requiredText(row, "damage_type"), staminaCost: staminaCost,
                        staggerPercent: staggerPercent)
                }
            let gearDrops = try Row.fetchAll(db, sql: "SELECT * FROM gear_drop ORDER BY item_id")
                .map { row -> GearDropRow in
                    let itemID = requiredText(row, "item_id")
                    let (oneIn, oneInProblem) = doubleCell(row, "one_in", table: "gear_drop", id: itemID)
                    record(oneInProblem)
                    if oneIn == nil && oneInProblem == nil {
                        record(problem("gear_drop", itemID, "one_in must not be blank"))
                    }
                    return GearDropRow(itemID: itemID, oneIn: oneIn ?? 0)
                }

            let recipes = try Row.fetchAll(db, sql: "SELECT * FROM item_recipe ORDER BY id").map { row -> ItemRecipe in
                let id = requiredText(row, "id")
                let (quantity, issue) = mandatoryInt(row, "output_quantity", table: "item_recipe", id: id)
                record(issue)
                let inputs = try Row.fetchAll(db, sql: "SELECT * FROM item_recipe_input WHERE recipe_id = ? ORDER BY item_id", arguments: [id]).map { input -> ItemStack in
                    let (count, issue) = mandatoryInt(input, "quantity", table: "item_recipe_input", id: id)
                    record(issue)
                    return ItemStack(itemID: ItemID(rawValue: requiredText(input, "item_id")), quantity: count)
                }
                return ItemRecipe(id: id, inputs: inputs, outputID: ItemID(rawValue: requiredText(row, "output_id")),
                    outputQuantity: quantity, message: requiredText(row, "message"))
            }
            let restFacts = try Row.fetchAll(db, sql: "SELECT * FROM rest_fact ORDER BY position, id").map { row -> RestFactRow in
                let id = requiredText(row, "id")
                let (position, positionProblem) = mandatoryInt(row, "position", table: "rest_fact", id: id)
                record(positionProblem)
                let (muscle, muscleProblem) = textCell(row, "muscle", table: "rest_fact", id: id)
                record(muscleProblem)
                return RestFactRow(id: id, position: position, muscle: muscle, text: requiredText(row, "text"),
                                   citationID: requiredText(row, "citation_id"), evidence: requiredText(row, "evidence"))
            }
            let document = ContentDocument(
                schemaVersion: schemaVersion, diaries: diaries, movements: movements, tasks: tasks, rewards: rewards,
                attribution: attribution, attributionSkills: attributionSkills, citations: citations,
                attributionCitations: attributionCitations, items: items, itemMoves: itemMoves,
                gearDrops: gearDrops, recipes: recipes, restFacts: restFacts)
            return ContentReadResult(document: document, problems: problems)
        }
    }

    // MARK: - Cell reading

    /// A `NOT NULL TEXT` column: the trimmed text, or `""` if somehow blank
    /// or unreadable (the schema's own `NOT NULL` already keeps this from
    /// happening for a file `write` produced; a hand-edited file that
    /// violated it, including a blob in a structural column no editor would
    /// plausibly put one in, would have been refused by SQLite itself at
    /// write time). Deliberately not problem-aware like `textCell` below:
    /// these are id/diary_id/tier/check_kind/name/motto/icon/text/types,
    /// where there is no previously-read row id to blame a problem on in
    /// the first place.
    private static func requiredText(_ row: Row, _ column: String) -> String {
        switch (row[column] as DatabaseValue).storage {
        case .null: return ""
        case .string(let value): return value.trimmingCharacters(in: .whitespacesAndNewlines)
        case .int64(let value): return String(value)
        case .double(let value): return String(value)
        case .blob: return ""
        }
    }

    /// A nullable `TEXT` column: trimmed, with `NULL` and blank/whitespace
    /// cells both reading as `nil` (the DataGrip-quirks rule); a blob is a
    /// problem, exactly like an unreadable numeric cell.
    private static func textCell(_ row: Row, _ column: String, table: String, id: String) -> (String?, ContentProblem?) {
        switch (row[column] as DatabaseValue).storage {
        case .null: return (nil, nil)
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed.isEmpty ? nil : trimmed, nil)
        case .int64(let value): return (String(value), nil)
        case .double(let value): return (String(value), nil)
        case .blob: return (nil, problem(table, id, "\(column) must be text, not \"<binary data>\""))
        }
    }

    private static func boolCell(_ row: Row, _ column: String, table: String, id: String) -> (Bool, ContentProblem?) {
        switch (row[column] as DatabaseValue).storage {
        case .null: return (false, nil)
        case .int64(let value): return (value != 0, nil)
        case .double(let value): return (value != 0, nil)
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!trimmed.isEmpty && trimmed != "0" && trimmed != "false", nil)
        case .blob: return (false, problem(table, id, "\(column) must be 0 or 1, not \"<binary data>\""))
        }
    }

    /// A `NOT NULL INTEGER` column with no `Int?` to fall back to: `0` on an
    /// unreadable cell, alongside the same problem `intCell` would report.
    private static func requiredInt(_ row: Row, _ column: String, table: String, id: String) -> (Int, ContentProblem?) {
        let (value, problem) = intCell(row, column, table: table, id: id)
        return (value ?? 0, problem)
    }

    /// A `NOT NULL INTEGER` column with no default, where a blank cell is
    /// itself the mistake (DataGrip writes `''` or leaves it empty): reported
    /// as a problem and read as `0`, so the row still decodes.
    private static func mandatoryInt(_ row: Row, _ column: String, table: String, id: String) -> (Int, ContentProblem?) {
        let (value, problem) = intCell(row, column, table: table, id: id)
        guard let value else {
            return (0, problem ?? Self.problem(table, id, "\(column) must not be blank"))
        }
        return (value, problem)
    }

    /// A nullable `INTEGER` column. Blank reads as `nil`; a whole number —
    /// however SQLite actually stored it, `INTEGER` or a whole-valued
    /// `REAL` (DataGrip's `5.0`), or text that parses as one — reads as
    /// that `Int`; anything else is a problem.
    private static func intCell(_ row: Row, _ column: String, table: String, id: String) -> (Int?, ContentProblem?) {
        switch (row[column] as DatabaseValue).storage {
        case .null:
            return (nil, nil)
        case .int64(let value):
            return (Int(value), nil)
        case .double(let value):
            guard value.isFinite, value.truncatingRemainder(dividingBy: 1) == 0 else {
                return (nil, problem(table, id, "\(column) must be a whole number, not \"\(String(value))\""))
            }
            return (Int(value), nil)
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return (nil, nil) }
            if let whole = Int(trimmed) { return (whole, nil) }
            guard let parsed = Double(trimmed) else {
                return (nil, problem(table, id, "\(column) must be a number, not \"\(trimmed)\""))
            }
            guard parsed.isFinite, parsed.truncatingRemainder(dividingBy: 1) == 0 else {
                return (nil, problem(table, id, "\(column) must be a whole number, not \"\(trimmed)\""))
            }
            return (Int(parsed), nil)
        case .blob:
            return (nil, problem(table, id, "\(column) must be a number, not \"<binary data>\""))
        }
    }

    /// A nullable `REAL` column: blank is `nil`, an `INTEGER` or `REAL`
    /// storage class is that number, text that parses as a number is that
    /// number, and anything else is a problem.
    private static func doubleCell(_ row: Row, _ column: String, table: String, id: String) -> (Double?, ContentProblem?) {
        switch (row[column] as DatabaseValue).storage {
        case .null:
            return (nil, nil)
        case .int64(let value):
            return (Double(value), nil)
        case .double(let value):
            return (value, nil)
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return (nil, nil) }
            guard let parsed = Double(trimmed) else {
                return (nil, problem(table, id, "\(column) must be a number, not \"\(trimmed)\""))
            }
            return (parsed, nil)
        case .blob:
            return (nil, problem(table, id, "\(column) must be a number, not \"<binary data>\""))
        }
    }

    private static func problem(_ table: String, _ row: String, _ message: String) -> ContentProblem {
        ContentProblem(table: table, row: row, message: message)
    }
}

public enum ContentFileError: Error, CustomStringConvertible {
    case unsupportedVersion(Int)

    public var description: String {
        switch self {
        case .unsupportedVersion(let version): return "content file has user_version \(version), which this tool cannot upgrade"
        }
    }
}

/// A document read from a content file, paired with any cell-level parse
/// problems (never business-rule problems — those are `ContentChecker`'s).
public struct ContentReadResult: Sendable {
    public let document: ContentDocument
    public let problems: [ContentProblem]

    public init(document: ContentDocument, problems: [ContentProblem]) {
        self.document = document
        self.problems = problems
    }
}
