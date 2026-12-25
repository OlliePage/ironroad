# Build plans for the features still to come

Written on 22 December 2026 and saved here on 25 December, when the session that
held them closed. None of these is built. Each plan says what to build, which of
Ollie's decisions it rests on, what to test, and which choices were made without
asking, so that Ollie can overrule them.

| Plan | What it builds | Roadmap card | Build first |
|---|---|---|---|
| [`signinroutes`](signinroutes.md) | signing in, signing out, and letting people in (sign-in steps 6 and 7) | `pl-auth` |  |
| [`qasignin`](qasignin.md) | the test server can be signed in to (sign-in step 8) | `pl-auth` |  |
| [`pushsignin`](pushsignin.md) | notifications follow the sign-in (sign-in step 12) | `pl-auth` |  |
| [`second`](second.md) | the game is right for a second player (sign-in steps 18, 19 and 20) | `pl-auth` |  |
| [`deleteaccount`](deleteaccount.md) | a player can delete their own account (sign-in steps 22, 23 and 24) | `pl-data-deletion` |  |
| [`friends`](friends.md) | friends see each other's levels, ranked on total level | `sh-friends`, `sh-leaderboard` | `qasignin`, for the look on a real iPhone |
| [`hevykey`](hevykey.md) | a friend gives Ironroad their own Hevy key, and can take it back | `pl-hevy-per-user` | `signinroutes` |
| [`hevysync`](hevysync.md) | a friend's gym sessions arrive and score by themselves | `pl-hevy-per-user` | `hevykey`, `second` |
| [`isolation`](isolation.md) | two players never see or change each other's things | `qa-two-user-isolation` |  |
| [`prices`](prices.md) | a Kinetics ledger, and things you can sell and buy | `wd-move-point-economy` |  |
| [`stall`](stall.md) | the merchant's stall, opened from the Kinetics pouch | `wd-shop-ui` | `prices` |
| [`petwon`](petwon.md) | a pet you win says so | `nt-pet-won` |  |
| [`whetstone`](whetstone.md) | a rare stone that doubles one skill's XP until half a level is paid | `it-charged-items` |  |
| [`tiers`](tiers.md) | beating a boss opens the next region | `wd-region-tiers` |  |
| [`dens`](dens.md) | every later road has monsters at home and places to gather | `wd-region-tiers` |  |
| [`wild`](wild.md) | something steps onto the road | `fi-wild-encounters` |  |
| [`visitors`](visitors.md) | the Stoker, the Willow and the Floating Llama, server side | `it-random-events-health` |  |
| [`forwarder`](forwarder.md) | production copies each scored workout to the dev server | `pl-dev-forwarder` |  |

**Before you build one:**

- Check it against the code. Master has moved on since 22 December: Servers v38 to
  v40, the outfits and scoring version 9 came afterwards. Where a plan and the code
  or a recorded decision disagree, the plan is wrong.
- Take the next free migration number from `Database.swift`, whatever a plan says.
- A "lane" is one of these plans, or a piece that was being built beside them.
  Every other lane they name is on master: `who`, `accounts`, `account`, `brews`,
  `items`, `prayers`.
- Give every new table a line in `AccountTableManifest.tables`, and send every
  player's route through `PlayerRoutes`.
- Do not leave anything built and switched off without a card that says so. Ollie:
  "something built and switched off is forgotten", as the outfits session recorded it.

The sign-in plans follow `docs/superpowers/specs/2026-12-22-sign-in-design.md`, whose
first five steps are on master and switched off.
