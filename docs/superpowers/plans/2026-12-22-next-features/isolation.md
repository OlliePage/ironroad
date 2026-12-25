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
