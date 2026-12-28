# Lane `isolation`: two players never see or change each other's things

Node: `qa-two-user-isolation`, the part that can be done before sign-in exists. No migration. Tests first and mostly tests: production code changes only where a test finds a real leak.

Ironroad has one player today and friends come next. The database already scopes rows by `user_id`, and the rule is in `HANDOVER.md`, "Multi-user seams". Known deliberate exceptions, also there: the Energy timeout sweep, claiming and completing pushes, the dead-letter count, filesystem signals; workout ids are unique across accounts.

Use the account table manifest added by the `account` lane (`git log` for "account" and look for `AccountTableManifest`): it lists every account-owned table.

1. **A shared two-player fixture.** Seed `owner` and a second user through the public stores (reuse and extend existing helpers; the account export and erase tests may already have one), filling as many account-owned tables as practical, with deliberately equal ids where the schema allows (same item, same region, same ordinals, same
   exercise). List the tables it cannot fill and why.
2. **Writes.** For each store, run every mutating public method as one user and assert that a checksum of every account-owned table's rows for the OTHER user is unchanged. Drive it from the manifest so that a new table is covered automatically.
3. **Reads.** For each store, every read as one user returns none of the other's rows, including lists, counts, "latest", ledgers, histories, forecasts, records and notices. Prefer one table of methods over a hundred near-identical tests.
4. **Writers that forget the user.** Several tables altered in migration v9 default `user_id` to `'owner'`. Find every INSERT that omits `user_id` on an account-owned table (scan the source in a test, with a short allow-list) so a new one fails the build.
5. **Routes.** With two different current users resolved for the same credential setup (use the test seams that exist, do not build sign-in), the main read and write routes stay separate: skills, workouts, journey and spend, fights, bag, pile, loot, pets, visitors, diaries, notifications, forecast, energy.
6. **Background work.** The services that run for "the" user (outbox, digests, retries, imports) address the right user's rows, or are on the exception list with a reason.

If you find a real leak, write the failing test, make the smallest fix, and put it first in your report with its consequences today (one player) and later. Do not weaken the known exceptions: test that they are exactly what the handover says.
Keep the suite quick: under 30 seconds in a debug build.

## As it is being built (28 December 2026)

Sign-in, the manifest and the two-player fixture exist now, so the parts above change shape:

- **Parts 1 to 3 and 5 are one test, through the whole server.** `TwoPlayersEveryRouteTests` asks every player's route, taken from the router itself, with each player's own keys: with their own ids and with the other player's. A route with no line in its table fails the test. After every write, every row the other player has in every account table is as it was. Every read is answered the same by a server from which the other player has been taken out, so a sum or a count cannot give one away either. Only the routes can be reached by a player, and every store is behind one.
- **One thing is told of another player, and one route tells it** (Ollie, 28 December 2026: "everyone who has an account should immediately show up in that friends list or the leaderboard"). `GET /friends` may say the name, the total level and the fifteen skill levels of everybody whose account is open, and `Leaderboard` in the same test names those fields. A date, an id, XP, a rank or any other field beside them fails, and so do the same four in any other answer. The route is asked from the day it comes (`sh-friends`). What it may tell is changed only with Ollie's word and the privacy policy.
- **Lifting opens to everybody with an account** (`sh-train-friends`). Its routes are asked for each player with their own things and with the other's. Until it opens a friend is refused all of them; some and not others fails.
- **Part 4 reads updates, deletes and reads as well as inserts** (`AccountScopeScanTests`): a statement that names an account table names `user_id`, or is on a list with its reason.
- **Part 6** is a list in `AccountScopeScanTests`: each background service goes through `EveryPlayer` or says why not. That `EveryPlayer` serves each in turn is tested already (`SkillDecayServiceTests`, `TwoPlayersTests`). The comparison above is not made again after the timed work has run.
- **The phone** is new here: two people can use one phone since sign-in. `PhoneKeepsPlayersApartTests` finds every saved name and every file that does not say whose it is, and wants a reason.
- **Left for later, by card:** each player's own Hevy key (`pl-hevy-per-user`), deleting an account in the app (`pl-data-deletion`), trying a friend's failed workouts again (with `sh-train-friends`; today only the owner's are), and the clean start for a different person on the same iPhone and Watch (step 21 of the sign-in design), which is not built.
