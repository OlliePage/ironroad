# Lane `stall`: the merchant's stall, opened from the Kinetics pouch

Node: `wd-shop-ui`. No migration. Start after `prices` has joined: it owns the ledger, the prices and the off switch. Players see nothing until that switch goes on. It ships after the December release (a2e58c49).

Decisions:
- Junk sells for 0.25, 0.5 or 1 Kinetics, gear for 2, 4 or 8, and the shop charges four times that (`docs/product/2026-12-22-owner-answers.md`, 4).
- Three pieces of gear per player per UTC day (`ShopStock.stock`). Each trade has an id and never replays (`docs/superpowers/plans/2026-09-06-coins-and-shop.md`, 1 and 5; grill decision 4).
- Gear above the player's level can be bought but not worn (`docs/product/2026-09-03-fights-monsters-and-loot.md`, "The shop").
- No spending on the Watch (`docs/product/2026-09-02-world-map-and-journey-progression.md`, invariant 21).

(R) marks a recommendation, not a record. Keep each in one named place.

1. **The door.** `BagPayload` gains `shopOpen`, written only when true, as `mixingAvailable` is. Four answers carry that switch (`WebhookRouter.swift:2291`, `2324`, `2353`, `2379`); all four must carry this one too, or the door vanishes after a wear.
2. **What the phone reads.** `GET /shop` gives the balance, today's prices and a new list, `sellable`: what this player may sell now, how many, and the price of one, from the rule `sell` itself uses. Drop `requirement`: the phone has the catalogue, and the gear branch adds requirements an older app cannot read.
3. **Trades.** The request also carries the total the player saw. If the price has changed, refuse and write nothing. Look the id up before any refusal, so a retry after midnight, or after the shop shuts, gets its first answer.
4. (R) **Spares.** Of a stack being worn, all but one can be sold. Visitor and diary rewards cannot be (`RandomEventVisitors.all`, the `diary_reward` rows).
5. **Shared code** in `Apps/Shared/Orchestration`:
   - `ShopPresentation`: what is for sale, what can be sold (one or all), when the stock changes, a confirmation before each trade, and the closed, empty and unreachable states. (R) Amounts read "0.25", "0.5", "16". (R) While the app's world is closed (`previewsWorld`), leave out food and draughts, and say that gear only counts in fights, which are not open yet. Skip an item this app does not know. Register the words for the copy checks, as `BestiaryPresentation` does.
   - `ShopReply` and `ShopTrader`, modelled on `JourneySpendReply` and `JourneySpender` (`JourneyWalk.swift`). Save the trade before sending it. Clear it only on a matching answer or a named refusal. After a restart, offer "Try again"; never resend unasked. One unanswered trade blocks the next.
6. **Native lines**, not compiled here: `SkillsAPIClient.swift` (read, trade), `PhoneBagStore.swift` (`shopOpen`), `PhoneInventoryScreen.swift:390` (tap the pouch), `PhoneRootScreen.swift:1228` (show the stall; after a trade, refresh bag, skills and equipment), and a new `Apps/iOS/PhoneShopScreen.swift`, which saves the trade per account as `ItemMixIntentStorage` does.
7. (R) **Spare Ironbound Barbells**, last; the rest is complete without it. Sell the oldest unworn copies for 2 each, marked discarded as Drop does. Always keep one.

Tests:
- a lost answer is paid once, whether retried at once, after midnight, after a restart or after the shop shuts;
- an answer for another account or trade changes nothing;
- `sell` accepts everything in `sellable`, for every catalogue item, worn or not;
- switched off, the bag's bytes are unchanged; switched on, the door survives a wear, a mix and a drink;
- an older server shows no door;
- buying never ticks Item collection, and a sold Barbell stays in it;
- 1,234,750 thousandths reads "1,234.75", and no `Double` touches money;
- two users;
- `fly.toml`, read as `SignInAddressTests` does, cannot switch the shop on while `NextWearable.obtainable` lacks its gear.

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- The switch is `IRONROAD_SHOP_OPEN` from lane `prices`, off by default. Item 7 (selling spare Ironbound Barbells) is in, at 2 Kinetics each, always keeping one.
- Question 36: may the stall open to players before the world does? **Yes, but not yet. Build it switched off. Open it from the bag once question 34 is answered, the gear it sells has pictures, and players have an app with the stall in it.** (No record allows or forbids it. The forging design leans towards waiting: Kinetics are "banked for future play" while the world is developed (docs/product/2026-09-10-kinetics-forging.md). But the world has no date, and nothing else takes Kinetics. Opening too early has three costs: walking may turn out to cost Kinetics; 18 of the 24 pieces have no picture; and 21 of them are what monsters will drop, useful only in fights. Waiting costs nobody anything. The switch can go off again, but what players spent or sold cannot fairly be handed back.)
- Where does the player open the stall? **By tapping the Kinetics pouch in the Inventory. When the world opens, the merchant's stop can show the same screen.** (The pouch already holds the balance and does nothing when tapped. A tab in the inventory was already refused once, for the Workshop.)
- Can visitor and diary rewards be sold? **No.** (Today's rule would allow it: all thirteen carry a token sell price. A diary reward is given once, so one sold by mistake is gone for good.)
- Should the stall sell food and draughts while fights are closed? **No. The phone leaves them out until its own world is open.** (All six only work in fights, and the stock rule always puts them on the shelf. A player could pay for something they cannot use.)
- Can spare Ironbound Barbells be sold, and for how much? **Yes, for 2 Kinetics each, always keeping one.** (They are what players have too many of: the October audit found Barbells in 13 of 28 slots. The repeat-drops design says spares pile up "until selling exists", but no price in Kinetics is on record. 2 is the lowest gear price, and raising it later hurts nobody. The old reason for refusing, that the Barbell is unique, ended on 22 September.)
- If one of a stack is being worn, can the others be sold? **Yes, all but one.** (The September plan refuses the whole stack, which would leave a player unable to sell plain duplicates.)
- How are quarter Kinetics written? **As decimals: 0.25, 0.5, 12.75. The pouch and the pill keep showing whole Kinetics.** (The recorded prices are written that way. The house font's comma was once mistaken for a full stop, so the look needs checking on a Mac.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- Junk sells for 0.25, 0.5 or 1 Kinetics by rarity, and gear for 2, 4 or 8. The shop charges four times that. (docs/product/2026-12-22-owner-answers.md, answer 4)
- Kinetics is the only currency. Coins are gone. (docs/product/2026-09-24-owner-answers.md, "Coins picture"; card it-coins-removed (live))
- Stock is small and rotates. The exact figures (three pieces of gear per player, changing at midnight UTC, plus food and fight potions) are the September plan's own assumptions, already built. (docs/product/2026-09-02-world-map-and-journey-progression.md, "Coins and the shop"; docs/superpowers/plans/2026-09-06-coins-and-shop.md, decision 1; Sources/IronroadCore/Shop.swift:143)
- Purchases and sales are part of the played world and never replay. Each trade carries an id, so a repeat is not paid twice. (docs/product/2026-09-06-grill-session-decisions.md, decision 4; card in-projection (names sales); docs/superpowers/plans/2026-09-06-coins-and-shop.md, decision 5)
- A level requirement stops a player wearing gear, not buying it. (docs/product/2026-09-03-fights-monsters-and-loot.md, "The shop")
- Armoury pieces are found, never bought. (docs/superpowers/specs/2026-10-14-items-in-content-database-design.md, point 5)
- The balance lives in the Inventory's coin pouch, and there is no Workshop tab in the inventory. (docs/product/2026-09-13-phone-feedback.md, item 3; docs/product/2026-10-03-app-audit-register.json, R-P3)
- A full bag does not block a purchase today. The 28-slot limit is intended, but the server does not enforce it. (ironroad-app-spec.md:808; Sources/IronroadServer/ShopStores.swift)
- The Watch never shows a spending decision. (docs/product/2026-09-02-world-map-and-journey-progression.md, invariant 21)
- The world stays closed to players until it is 3D. (docs/superpowers/specs/2026-10-05-it-visitor-notice-board.md:27)
- When the shop opens, its gear must join the Watch's "Next to wear" list. (card wd-shop-ui; HANDOVER.md:1476)
- A shopkeeper never comments on training. (docs/world/world-contract.md:918)

## What already exists (from the scout, read only: check it)
Server: the day's stock is worked out (Sources/IronroadCore/Shop.swift:143) and GET /shop sends it (Sources/IronroadServer/WebhookRouter.swift:2940). POST /shop/sell and /shop/buy (:2964, :3008) check the key, the body and the id, then refuse every trade as shop_closed (Sources/IronroadPersistence/SQLiteShopStore.swift:40-50). The shop_transaction table exists (Sources/IronroadPersistence/Database.swift:1268). Selling and buying once worked, in coins: the last working version is `git show a59aa402^:Sources/IronroadPersistence/SQLiteShopStore.swift`.

Phone: nothing in Apps calls the shop. The pouch in the Inventory shows the balance and does nothing when tapped (Apps/iOS/PhoneInventoryScreen.swift:346, :390).

Patterns to copy: a switch sent in the bag only when it is on (Sources/IronroadCore/FightPayloads.swift:99-126); a request that is never paid twice (JourneySpendReply and JourneySpender in Apps/Shared/Orchestration/JourneyWalk.swift); a request saved per account (Apps/iOS/ItemMixIntentStorage.swift).

Pictures: only 6 of the 24 pieces of gear the shop can stock have one (Tests/Allowlists/catalogue-art-gaps.txt).

## What a Mac still has to do afterwards (list it in your notes, corrected if you changed anything)
- Regenerate the Xcode project for the new file Apps/iOS/PhoneShopScreen.swift, then build and run the native tests.
- Look at the stall on a phone, and check that amounts such as 0.25 and 1,234.75 read clearly in the house font.
- Pictures for the 18 pieces of gear that have none (listed in Tests/Allowlists/catalogue-art-gaps.txt), before players see the stall. Until then the app draws its bronze box.
- Later, and not needed to open: a drawing of the stall. The only one is a merchant beside a cart (design/world/act-map-tall-alt-shopkeeper.png), kept for the shop but not in the approved list.
