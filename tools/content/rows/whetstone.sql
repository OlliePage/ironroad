-- The Whetstone's row (`it-charged-items`), for a join: Git cannot merge
-- content/ironroad-content.sqlite, so when another branch's copy of that file
-- is kept, put this row back and compile again:
--
--   sqlite3 -bail content/ironroad-content.sqlite < tools/content/rows/whetstone.sql
--   python3 tools/content/content.py check
--
-- It can run any number of times, and leaves every other row alone.
INSERT INTO item (id, position, name, kind, sell_price, ledger_side, two_handed, sold_in_shop,
                  asset_name, log_group, log_when_found, examine, rarity)
VALUES ('whetstone', 557, 'Whetstone', 'whetstone', 0, 1, 0, 0,
        'Item_whetstone', 'workouts', 1,
        'Use it on a skill. All the XP that skill earns counts twice, until the stone has added half a level.',
        'legendary')
ON CONFLICT(id) DO UPDATE SET
    position = excluded.position, name = excluded.name, kind = excluded.kind, sell_price = excluded.sell_price,
    ledger_side = excluded.ledger_side, two_handed = excluded.two_handed, sold_in_shop = excluded.sold_in_shop,
    asset_name = excluded.asset_name, log_group = excluded.log_group, log_when_found = excluded.log_when_found,
    examine = excluded.examine, rarity = excluded.rarity;
