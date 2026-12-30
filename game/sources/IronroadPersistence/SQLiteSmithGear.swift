import GRDB
import IronroadCore

/// The forge sets terms for future offers. A granted cuirass keeps the terms
/// shown to its owner, even if the forge changes before they next train.
func migrateSmithGear(in db: Database) throws {
    let stats = """
        bonus_percent INTEGER NOT NULL CHECK (typeof(bonus_percent) = 'integer' AND bonus_percent BETWEEN 1 AND 200),
        workouts INTEGER NOT NULL CHECK (typeof(workouts) = 'integer' AND workouts BETWEEN 4 AND 400),
        repair_cost INTEGER NOT NULL CHECK (typeof(repair_cost) = 'integer' AND repair_cost BETWEEN 1 AND 10000)
        """
    try db.execute(sql: """
        CREATE TABLE smith_gear (
            product_id TEXT PRIMARY KEY NOT NULL,
            \(stats)
        );
        CREATE TABLE smith_owned_gear (
            user_id TEXT NOT NULL,
            product_id TEXT NOT NULL REFERENCES smith_gear(product_id),
            \(stats),
            PRIMARY KEY (user_id, product_id)
        );
        """)
    for gear in SmithArmour.products {
        try db.execute(sql: "INSERT INTO smith_gear VALUES (?, ?, ?, ?)",
                       arguments: [gear.productID, gear.bonusPercent, gear.workouts, gear.repairCost])
    }
}

private enum SmithGearError: Error { case unknownProduct(String) }

func smithGear(productID: String, in db: Database, for user: UserID? = nil) throws -> SmithGear {
    let id = ItemID(rawValue: productID)
    guard let product = SmithArmour.piece(id), let row = try Row.fetchOne(db, sql: """
        SELECT COALESCE(owned.bonus_percent, forge.bonus_percent) AS bonus_percent,
               COALESCE(owned.workouts, forge.workouts) AS workouts,
               COALESCE(owned.repair_cost, forge.repair_cost) AS repair_cost
        FROM smith_gear forge
        LEFT JOIN smith_owned_gear owned ON owned.product_id = forge.product_id AND owned.user_id = ?
        WHERE forge.product_id = ?
        """, arguments: [user?.rawValue, productID]) else {
        throw SmithGearError.unknownProduct(productID)
    }
    return SmithGear(productID: productID, name: product.name, bonusPercent: row["bonus_percent"],
                     workouts: row["workouts"], repairCost: row["repair_cost"])
}

func bindSmithGear(_ gear: SmithGear, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO smith_owned_gear (user_id, product_id, bonus_percent, workouts, repair_cost)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(user_id, product_id) DO UPDATE SET
            bonus_percent = excluded.bonus_percent, workouts = excluded.workouts, repair_cost = excluded.repair_cost
        """, arguments: [user.rawValue, gear.productID, gear.bonusPercent, gear.workouts, gear.repairCost])
}

func smithPiece(_ id: ItemID?, in db: Database, for user: UserID) throws -> SmithGear? {
    guard let id, SmithArmour.piece(id) != nil else { return nil }
    return try smithGear(productID: id.rawValue, in: db, for: user)
}
