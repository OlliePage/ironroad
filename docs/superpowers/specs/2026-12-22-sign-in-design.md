# Signing in with Apple — design

**Date:** 2026-12-22 · **Status:** adopted by Claude on Ollie's behalf, after
Ollie asked for initiative to be used; Ollie may overrule any choice
([D6](../../product/2026-12-22-decisions-made-for-ollie.md)). Built so far: steps
1 to 5 of section 12, though nothing hands out a key or calls step 5 yet ·
**Roadmap node:** `pl-auth`

**Changed on 28 December 2026, by Ollie** (`pl-sign-in-every-device`): choice 5 is now one sign-in for each *kind* of
device, so an iPhone, an iPad and a Watch are signed in side by side; choice 10 is settled by giving the Watch Apple's
button, with its bundle id as a second `aud`; step 16's button is first in Settings › Connection; and step 15's switch,
`IRONROAD_SIGN_IN=owner`, is in `fly.toml`. Migration v102. The same day `sh-first-run-on` put the button in the first run
and switched that on for new installs, which finishes step 16. Where the text below says otherwise, this wins.

**Changed on 29 December 2026, by Ollie** (`pl-open-sign-up`): "it creates the account, and that's it. No sending 2
words to the developer." Choice 2 is overruled. `IRONROAD_SIGN_IN` has a fifth value, `open`: whoever signs in with
Apple and has no account gets one, up to 50 new ones in a day (503 `too_many_new_players` after that). Like `friends`,
it is refused while the three shared keys are on. The words are only for `owner` and `friends`.

The first part is for Ollie; the appendix is for whoever builds it. Facts about
Apple are from its own pages, read on 22 December. "To confirm" marks what they
leave unclear.

## The problem

The server knows one player. Three shared keys open it, and any iPhone that
holds them is you: it sees your record and can change it. Each friend needs
their own way in and their own record, with no way to reach yours.

## What is decided, suggested and open

- **Decided.** Friends sign in with Apple, not with an invite code
  ([your answers of 22 December](../../product/2026-12-22-owner-answers.md),
  answer 1). They see each other's total level and skill grid, and are ranked on
  total level ([decision 26](../../product/2026-09-06-grill-session-decisions.md)).
- **Carried over from earlier plans.** The app is given out only through
  TestFlight ([roadmap plan](../../roadmap/production-schematic.md)), and your
  record keeps its name on the server, `owner`
  ([2 September plan](../plans/2026-09-02-multi-user-seams.md)). Say so if either
  is wrong.
- **Open, and not settled here.** Friends' Hevy keys, the names they see, what
  happens to deleted data, and the privacy policy
  ([questions 17 to 22 and 24](../../product/2026-12-22-questions-for-ollie.md)).
- **Chosen by Claude for you.** Everything else here. Say so if you want any of
  it changed.

## Approaches

All three start with Apple's own button on the iPhone.

1. **Ask Apple once, then use Ironroad's own keys (recommended).** Apple gives
   the phone a signed note saying who this is. The server checks it and gives
   that phone its own keys. It is the least to build, needs no Apple secret to
   let people in, and players already in do not depend on Apple. The price: if
   someone removes Ironroad from their Apple Account, the server finds out only
   when their app next opens.
2. **The same, and keep checking with Apple.** The server also keeps a secret
   from Apple for each player and checks it daily, as Apple's guidance describes.
   A removal shows within a day. The price: those secrets to guard, and another
   daily job that can fail.
3. **Use a sign-in company.** Less to write at first. The price: another firm
   holds your friends' identities, and the server still needs its own keys.

I recommend the first: the smallest thing that is safe for a handful of friends.
If Apple's reviewers insist on the second (to confirm), it can be added later,
with one more sign-in each.

## How it would work

```
  iPhone ── "who is this?" ──▶ Apple
  iPhone ◀─ a signed note ──── Apple
  iPhone ── the note ────────▶ Ironroad server, which checks Apple's signature

      Not let in yet:  "waiting: amber otter"
      Let in:          three keys, for this phone only
                         to read the record      iPhone and Watch
                         for notifications       iPhone and Watch
                         to change the record    iPhone only
```

The server keeps Apple's identifier for that person, a label you type, some
dates, and a one-way fingerprint of each key, so a stolen copy of the database
cannot be used to sign in. It never keeps Apple's note, an email address or the
keys themselves. If you never let someone in, it forgets them after 14 days.

**Letting a friend in.** They install from TestFlight, tap the button and see
that they are waiting, with two words such as *amber otter*. They read you the
words, you type them into one guided command, as you do to grant an item, and
they tap again. The command asks first whether this person already plays, so
nobody ends up with two records. The words open nothing. They only tell you which
request is theirs, so this is not an invite code by another name.

**Your own record.** You go through the same door once, then run the command
that says "this is me". Only someone who can already get into your Fly account
can run it, and it refuses a second time unless you add a deliberate override.
Your record does not move, and your phone keeps its files. The shared keys go on
working until a day you pick. Until then anyone with a copy of them can open your
record, so the server will not let friends in while they work.

**Phones and the Watch.** One iPhone per player at a time; the newest takes over.
The Watch gets its keys from the iPhone, as today, and never the one that changes
progress. Signing out stops notifications to both and clears what they show; with
no signal, the phone tells the server later. Settings never shows these keys, so
nobody can copy them from an unlocked phone.

**A change to something you asked for.** On 9 September you asked for Ironroad on
the Watch to work without the iPhone, and later that day for all set-up to be on
the iPhone. The Watch app is marked as one that can be installed on its own, and
Apple says such an app must have its own sign-in. I suggest marking it as needing
the iPhone app (choice 10). It should still show your skills, history and results
with the phone off: the mark is about having the iPhone app installed, not nearby.
A real Watch is tested early on, and nothing changes until the first build for
friends. If the test fails, the Watch gets its own button, in two or three more
pieces.

## When something goes wrong

| What happens | What follows |
|---|---|
| Apple cannot be reached | New sign-ins wait. Everyone already in plays on. |
| A sign-in message is copied, or a false server passes it on | It is useless. Each works once, within ten minutes, and only on the server it was made for. |
| A phone is lost | They sign in on the new one, or you sign them out with one command. The old phone's keys and notifications stop at once. |
| Two people share one iPhone | Apple only offers the Apple Account the iPhone is signed in to. If that changes, the app signs out and the second person starts clean. |
| You restore a backup | One command signs everyone out before the server reopens. You match each person to their record again, so anyone you had removed stays out. |
| A stranger floods the sign-in, or a friend's app misbehaves | Others carry on, because each player has their own limit. Only a flood big enough to swamp the whole server would slow everyone. |

## Before the first friend

The server was built round one player. For a second one today, the main faults are:

- their gym sessions would fail to score, and your weight would stand in until
  they record their own;
- your custom exercises and Hevy routines could turn up in their account;
- their skills would never fade, and some of their Health activities would never
  count;
- on a shared iPhone, the last player's notifications could reach the next one;
- their key would open the server's private health report.

They are fixed at different points, all before a friend is let in. The appendix
has the full list.

## The order it would be built

Twenty-five pieces, each meant to take a day or less and safe to release as soon
as it is done. Nine need your Mac. Nothing changes for you until you turn a
setting or use the button.

1. The server works out who is asking in one place.
2. It learns to sign people in, switched off and tested with made-up people.
3. The app gets the button. You move over, and later the shared keys retire.
4. The rest of the faults above are fixed, and players can delete their account.
5. After the other friend work (their Hevy keys, the friends list, the privacy
   policy and Apple's review), you open the door.

## What it costs

No new money: Sign in with Apple and TestFlight come with the Apple developer
membership you already pay for, and this needs no new server. Not free: each
friend needs their own Hevy Pro to have a Hevy key. Apple reviews the first build
sent to friends, and every TestFlight build stops after 90 days, so friends need
a fresh one at least that often.

## Two of Apple's rules to settle early

Either could change the plans for friends, and both are to confirm. An app may
not keep "credentials or tokens to social networks" off the phone, and the plan
keeps each friend's Hevy key on the server: does Apple count Hevy as one? And an
app sent through TestFlight "should be intended for public distribution", but no
App Store release is planned. It is worth asking Apple both before work on
friends' Hevy keys starts.

## Choices made for Ollie

These are being built as they stand. Say which numbers to change, at any time.

| | Choice | What was chosen | Why |
|---|---|---|---|
| 1 | Which of the three ways? | The first. | Least to guard, least to go wrong. |
| 2 | Who may join? (question 16) | Only people you let in, by the two words. | A stranger gets nothing, and there is no code to leak. |
| 3 | How does your record become your account? | You sign in once and run one command. The shared keys go off on a day you pick, about a week later. | Nobody can claim it first, and you can go back if something is wrong. |
| 4 | How long does a sign-in last? | Until they sign out, or 180 days without use. A year at most. | One tap a year. A forgotten phone or a copied key stops by itself. |
| 5 | One iPhone per player at a time? | Yes. | Energy is only built for one, and signing in on a new phone shuts out a lost one. |
| 6 | Someone removes Ironroad at Apple? | Sign them out. Keep their progress until they ask for deletion. | People tidy that list by mistake. To confirm: Apple may want deletion. |
| 7 | What stays on a signed-out iPhone? | Nothing shows. Unsent progress waits for the same person. Anyone else starts clean. | Otherwise a walk not yet sent would be lost. |
| 8 | Ask Apple for name and email? | Neither. | The server has no use for them, and we would have to look after them. |
| 9 | How do friends get the app? (question 23) | As outside testers in TestFlight, invited by email address. | Inside testers must belong to your organisation. Outside ones mean Apple's review and a policy page. |
| 10 | May the Watch app be marked as needing the iPhone app? | Yes, if it still works as you asked with the phone off. If not, build the button there too. | It is the least work that keeps what you asked for. |

---

# Appendix: for whoever builds it

Line numbers are from commit `ae92c05b` and will drift. New names are
suggestions. "Step" means a row in section 12. Section 13 lists which Apple facts
are confirmed and which are to confirm.

## 1. The sign-in exchange

1. **Get a ticket.** `POST /auth/apple/challenge`, no key, empty body. The
   server first makes sure it holds Apple's public keys, so nobody is sent to
   Apple's sheet for nothing. It answers with a `nonce`, 32 random bytes in
   base64url, and a `ticket`, good for ten minutes. The ticket is the nonce and
   its expiry time, signed (HMAC-SHA256) with a key the server makes at start-up.
   The server stores nothing at this point, so a stranger has nothing to fill or
   use up, and a restart just means asking again.
2. **Ask Apple.** The app makes an `ASAuthorizationAppleIDRequest` with no
   `requestedScopes`. The nonce it gives Apple is the SHA-256, in lower-case hex,
   of the server's address, a line feed and the server's `nonce`. The address is
   the one built into the app (`Apps/Shared/ServerWorld.swift`), exactly as
   written there.
3. **Send the note.** `POST /auth/apple/sign-in`, no key, body
   `{"schemaVersion":1,"ticket":"…","identityToken":"…"}`. The app does not send
   Apple's authorisation code, a name or an email address.
4. **Check it**, in this order:

| Check | Rule | If it fails |
|---|---|---|
| Size and shape | At most 16 KB, strict JSON, exactly these fields | 413 or 400 |
| Ticket | Signed by this server since it last started, and not expired | 409 `ticket_expired`; the app starts again |
| Algorithm | The token's `alg` is the one value the code accepts (expected `RS256`). Nothing else in the token's header is followed, such as a link to a key. | 401 |
| Key | The token's `kid` is in Apple's set | 401, or 503 as below |
| Signature | RSA with SHA-256, over the first two parts exactly as received | 401 |
| Issuer | `iss` is exactly `https://appleid.apple.com` | 401 |
| Audience | `aud` is exactly `uk.co.ollie.ironroad`, the iPhone app's bundle id | 401 |
| Time | `exp` is later than now | 401 |
| Nonce | Present, and equal to the hash in item 2 made with this server's own address (`IRONROAD_PUBLIC_URL`) and the ticket's nonce. Always, whatever `nonce_supported` says. | 401 |
| Person | `sub` is 1 to 255 printable ASCII characters | 401 |
| Once only | The ticket has not been used. Looking and marking are one action, so two copies cannot both pass. The mark comes off only if the server itself then fails with a 503. | 409 `ticket_expired` |

Every 401 here says `sign_in_refused`. The caller never learns which check
failed; the log does. A used ticket is remembered until it expires, and only a
ticket that came with a valid note gets that far.

5. **Answer**, always with `Cache-Control: no-store`:

```json
{"schemaVersion":1,"status":"signedIn","accountTag":"<64 hex>",
 "readKey":"irk1_…","appWriteKey":"irk1_…","notificationWriteKey":"irk1_…"}
```

   for a player who has been let in (200), or for anyone else (202):

```json
{"schemaVersion":1,"status":"waiting","words":["amber","otter"]}
```

**Why the address is in the nonce.** A setup code can point the app at any https
server (`Apps/Shared/SetupCode.swift:127`), and the test server shares
production's bundle id. Without the address, a false server could ask production
for a ticket, have a player's phone sign for it, and collect that player's keys.
With it, a note made for any other server fails the nonce check. As a second
guard, the button shows only when the phone is connected to one of the two
built-in addresses, or to nothing, when it means production. Deleting an account
uses the same checks (section 8).

**Apple's public keys** come from `GET https://appleid.apple.com/auth/keys`:
fixed address, no redirects, five seconds for the whole answer, 64 KB limit. Keep only RSA
signing keys of at least 2,048 bits.

- Replace a set more than a day old when someone next asks for a ticket or signs
  in, one fetch at a time, and wait 30 seconds after a failed one. An answer
  that is not all here after five seconds counts as failed, and nobody waits for
  a call that will not stop. Nothing fetches keys on a timer.
- Replace the set only when the new one has at least one usable key. An empty or
  unreadable list counts as Apple being unreachable.
- On an unknown `kid`, fetch again, at most once every five minutes. While that
  is not yet allowed, answer 503, not 401.
- If Apple cannot be reached, use the last set for up to seven days, then answer
  503 `apple_unreachable`.
- Never put a key in the source or on disk.

**Clock differences.** `exp` is checked strictly, as Apple words it: the note is
used seconds after it is made. `iat` is not checked, because the nonce already
proves the note is newer than the ticket. If the server's clock ran far ahead,
every sign-in would be refused and the log would say "expired". The test server's
clock is moved ahead on purpose (`docs/operations/dev-server.md`), so there `exp`
is checked against the real clock. Its movable clock is for tickets, the 180 days
and the year.

**Email and private relay.** The app never asks for an address. Apple may still
put one in the note, real or relay, so the server ignores `email`,
`email_verified`, `is_private_email` and `real_user_status` without reading
them.

**Never stored or logged:** the note, the ticket, the nonce, a name from Apple,
an email address, an IP address, or a key in readable form. The Apple identifier
is stored, because it is how a player is recognised, but never logged. It is not
a secret: on its own it opens nothing. The log does get one line per attempt: the
result, which check failed, and the account id once it is known. Refusals stop at
  30 lines a minute. When that minute ends, one line gives the count of the rest
  and the time the minute began.

**Library.** `Crypto` and `CryptoExtras` from swift-crypto 4.5.2:
`_RSA.Signing.PublicKey(n:e:)` and `isValidSignature` with `.insecurePKCS1v1_5`
for the note, and `HMAC` for tickets. It is already pinned in `Package.resolved`
through APNSwift; add it as a direct dependency of `IronroadServer`. The
padding's alarming name is the library's own, and it is what `RS256` means. One
algorithm, one issuer and one audience do not need a token library.
`IronroadServer` has no HTTP client, so pass the key fetch in as a closure, as
`Sources/IronroadServer/DevServerClient.swift:12` does.

## 2. Tables

The migrations are **v86** and **v90**: v80 to v85 and v87 to v89 are taken by other work.
Check `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift` on the day and
add each name there.

```sql
-- v86-accounts
CREATE TABLE account (
    user_id TEXT PRIMARY KEY NOT NULL CHECK (length(user_id) BETWEEN 1 AND 64),
    local_tag TEXT NOT NULL UNIQUE CHECK (length(local_tag) = 64),
    label TEXT CHECK (label IS NULL OR length(label) BETWEEN 1 AND 40),
    apple_subject TEXT UNIQUE
        CHECK (apple_subject IS NULL OR length(apple_subject) BETWEEN 1 AND 255),
    apple_linked_at DOUBLE,
    joined_at DOUBLE NOT NULL,
    shared_keys_used_at DOUBLE,
    closed_at DOUBLE,
    erase_requested_at DOUBLE,
    CHECK (erase_requested_at IS NULL OR closed_at IS NOT NULL)
);
CREATE TABLE join_request (
    words TEXT PRIMARY KEY NOT NULL,
    apple_subject TEXT NOT NULL UNIQUE
        CHECK (length(apple_subject) BETWEEN 1 AND 255),
    requested_at DOUBLE NOT NULL
);

-- v90-sign-in-keys
CREATE TABLE sign_in (
    sign_in_id TEXT PRIMARY KEY NOT NULL CHECK (length(sign_in_id) = 36),
    user_id TEXT NOT NULL REFERENCES account (user_id),
    created_at DOUBLE NOT NULL,
    last_used_at DOUBLE NOT NULL,
    ended_at DOUBLE,
    ended_reason TEXT,
    CHECK ((ended_at IS NULL) = (ended_reason IS NULL))
);
CREATE UNIQUE INDEX idx_sign_in_one_open ON sign_in (user_id) WHERE ended_at IS NULL;
CREATE TABLE access_key (
    key_hash BLOB PRIMARY KEY NOT NULL
        CHECK (typeof(key_hash) = 'blob' AND length(key_hash) = 32),
    user_id TEXT NOT NULL REFERENCES account (user_id),
    sign_in_id TEXT NOT NULL REFERENCES sign_in (sign_in_id),
    scope TEXT NOT NULL CHECK (scope IN ('read', 'app_write', 'notification_write')),
    UNIQUE (sign_in_id, scope)
);
```

- **`account`.** `owner` keeps its id; everyone else gets a random UUID. Never
  use Apple's identifier as the id: `UserID` refuses the dots in it. `label` is
  only for the commands in section 5. `joined_at` is for later rules that count
  from joining; for `owner` it is only when the row was made, so nothing may read
  it. `shared_keys_used_at` is set on the `owner` row when a shared key works, at
  most once a day. An account is open while `closed_at` is empty.
  `erase_requested_at` is explained in section 8.
- **`local_tag`** names a player's files on their own phone (section 7). For
  `owner` it is the SHA-256 of today's `READ_API_KEY`, trimmed, in lower-case
  hex, which is what the phone already uses. For anyone else it is 32 random
  bytes in hex.
- **The `owner` row** is written by the running server at start-up, not by the
  migration, because only the running server is sure to see `READ_API_KEY`.
  Until an Apple Account is first linked, start-up also keeps the tag in step with
  that key. After that the tag never changes, so `apple_linked_at` stays when a
  link is taken away. With no `owner` row and no key to
  make one from, the server refuses to start and says why. That can only happen
  with a backup from before step 3, so keep the old read key in the password
  manager.
- **`join_request`** holds people who are not players yet. At most 20 rows, gone
  after 14 days. Asking again returns the same words. The words come from a
  fixed list of 256 plain ones that sound different read aloud.
- **`ended_reason`** is `signed_out`, `replaced`, `unused`, `expired`, `apple`,
  `operator` or `closed`, held in code. SQLite cannot widen a CHECK without
  rebuilding the table. Ended rows stay; they hold only dates.
- **No table defaults to `owner`.** The v9 columns do, and an INSERT that forgets
  the user then writes to Ollie's record. `access_key` repeats `user_id` because
  the export and erase list needs that column on every table a player owns.
- **Nothing is added to `device_push_registration`.** With one iPhone per player,
  every registration belongs to the current sign-in (section 3).
- **Export and erase.** Give every new table its line in `AccountTableManifest`,
  which `pl-data-deletion` is adding: `account`, `sign_in` and `access_key`
  belong to an account, and `join_request` is special. It works out the order to
  erase in. Export hides `apple_subject`, `local_tag` and `key_hash`.

## 3. Keys, and who is asking

**A key** is `irk1_` followed by 32 random bytes in base64url, 48 characters in
all, sent as the raw `Authorization` value like today's. The prefix means a key
is looked up in exactly one place, so start-up refuses a shared key or webhook
secret that begins with it. The table holds only its SHA-256. That is enough for
a random 256-bit key, so no slow password hash is needed.

**Issued:** three per sign-in, one for each of today's scopes: read, app write
and notification write. A key opens its own scope only, as now. The server shows
each key once, in the answer to the sign-in.

**Renewed:** only by signing in again. There is no silent renewal, because the
phone, the Watch and the complication would race for the new key.

**Ended:** by signing out, by a newer sign-in, after 180 days without use, a year
after it began, by the app finding the Apple sign-in gone, or by command. One
transaction marks the `sign_in` ended, deletes its keys, and switches off every
notification registration the player has, with the reason `signed_out`. Nothing is
cached, so it takes effect on the next request.

**A new sign-in switches them all off too**, even when no earlier one was open.
Otherwise a device registered with a shared key, such as Ollie's own today or an
old one in a drawer, would keep getting his notifications after he signs out. The
phone and Watch in use register again by themselves (section 7).

**The daily pass** (`AccountUpkeepService`, modelled on `SkillDecayService`) runs
at start-up and once a day. It ends sign-ins that are 180 days unused or a year
old, deletes old waiting requests, and finishes any erase (section 8). Both ages
are also checked when a key is used; the daily pass is for phones nobody opens.
`last_used_at` is written only when it is more than a day old, and a failed write
there never fails the request.

**Signing out** is `POST /auth/sign-out` with the app-write key and
`{"schemaVersion":1,"reason":"player"}`, or `"apple"` when the app found the Apple
sign-in gone. It answers 204. The phone treats 401 as done, because the key had
already ended. A shared key has no sign-in to end and gets 409.

**Looked up** by the SHA-256 of the whole header value, together with its scope.
An ended sign-in's keys are gone from the table, so there is no "ended" case to
forget in the query.

**Several phones for one player.** The tables allow it; only the index
`idx_sign_in_one_open` stops it. If Ollie wants several, drop the index, stop
ending the older sign-in, and record on each registration which sign-in made it.
Energy needs its own work first, because the server takes the newest reading from
any phone ([Energy spec](2026-10-05-en-multiplier-on.md), risk 7).

**Who is asking** becomes one step in place of two. Today every route checks the
key with `AppAuthenticator`, which says yes or no but not who, and then asks
`CurrentUserResolving`, which always says `owner`.

```swift
public struct Caller: Sendable, Equatable {
    public let user: UserID
    public let signInID: String?   // nil for a shared key
}
public enum CallerCheck: Sendable, Equatable {
    case caller(Caller), missing, mismatch, unavailable, tooMany
}
public protocol CallerIdentifying: Sendable {
    func identify(scope: AppAuthenticator.Scope, cost: RequestCost, header: String?) async -> CallerCheck
}
```

`cost` is what the route says about itself, for the limits in section 10.

Phones will read 401 as "signed out" and 503 as "try later", so 401 is only for a
key the server is sure is no good. One helper, used by every player route, turns
the result into an answer and marks every answer `Cache-Control: no-store`:

| Result | When | Answer |
|---|---|---|
| `missing`, `mismatch` | No key, or one that opens nothing. With the shared keys off, that is every key that does not begin `irk1_`. | 401, with each route's present body |
| `unavailable` | The database cannot be read, or a personal key arrives while its player is switched off (section 4) | 503 |
| `tooMany` | The player is over the limit (section 10) | 429, `Retry-After: 60` |

Today every route turns anything but a yes into 401, `unavailable` included.

## 4. Settings

| Setting | Values | Default | Effect |
|---|---|---|---|
| `IRONROAD_SIGN_IN` | `off`, `owner`, `friends`, `closed` | `off` | `off`: the `/auth` routes and all personal keys answer 503. `owner`: people can join the waiting list, but only `owner` can be given or use keys; anyone else who has been let in gets 503 `not_open_yet`. `friends`: everyone let in can play. `closed`: keys already given out go on working, but signing in and deleting an account answer 503, in case a fault is found in the routes a stranger can reach. |
| `IRONROAD_SHARED_KEYS` | `true`, `false` | `true` | `false`: `READ_API_KEY`, `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` are no longer required or accepted, so their Fly secrets can go. |
| `IRONROAD_PUBLIC_URL` | an https address | not set | This server's own address, exactly as `ServerWorld.swift` has it. Not a secret: it goes in `[env]` in `fly.toml` and `fly.dev.toml`. |
| `OPERATOR_API_KEY` | a secret | not set | Opens `GET /health/report`, `GET /reconciliation` and a new `GET /operator/summary`, and nothing else. Optional, like `CONTENT_PUBLISH_API_KEY`, and under the same rules: at least 32 characters, and different from every other key. |

The running server refuses to start with:

- any other value, as with every other setting;
- shared keys and sign-in both off, because then nobody could get in;
- `friends` while the shared keys are on, because they open Ollie's record and
  have no sign-in to end;
- sign-in on without `IRONROAD_PUBLIC_URL`.

The test server keeps its shared keys beside made-up players, so its program
skips the third rule. It leaves sign-in off except when sign-in itself is being
tested.

**`GET /operator/summary`** takes over from the shared keys in the checks made at
every release. For `owner` only, it gives the number of skills, total level, the
latest workout's id and XP, equipment ids and which are worn, how many entries
wait in the two Energy feeds, everything `GET /sync` says (the state of Hevy
imports and the scoring policy in force), and whether the write stores are ready.

## 5. Commands for Ollie

Run through a guided script, `scripts/player_accounts.py`, built like
`scripts/grant_item.py`: it asks for each value, prints the command before it
runs, and wants a typed "yes" before a change. It asks first whether to use the
live server or the test one. Like `grant-item`, the commands need only the
database, and take effect without a restart. They cannot see the settings in
section 4.

| Command | What it does |
|---|---|
| `account-list` | Players, with label, whether linked to Apple, last use, how the last sign-in ended and when the shared keys were last used; then the waiting list with words and time. |
| `account-admit --words amber-otter --label Sam` | Makes the account and its notification settings row, links the Apple Account and removes the request, in one transaction. Refuses a label that an open account already has. The script lists the players first and asks "Does this person already play?"; a yes leads to `account-link`. |
| `account-link --words amber-otter --user owner` | Links the request to an existing account, and opens it again if it was closed. Refused if one is already linked, unless `--replace` is given, which also ends the open sign-in. Refused once an erase has been asked for. |
| `account-refuse --words amber-otter` | Deletes the request. |
| `account-sign-out --user <id>`, or `--all` | Ends the sign-in. For `owner` it adds that the shared keys, if they are still on, open the record all the same. |
| `account-sign-out --all --unlink` | For a restored backup: also clears every Apple link and empties the waiting list. |
| `account-close --user <id>` | Ends the sign-in, removes the Apple link and stops background work for that player. The data stays until `account-erase`. Refused for `owner`. |

**Linking `owner` exactly once.** One transaction updates `account` only where
`apple_subject` is still empty, checks that exactly one row changed, and deletes
the request. SQLite takes one writer at a time, so two attempts cannot both win,
and the `UNIQUE` column stops one Apple Account opening two records. The first
person to sign in never becomes the owner by default.

**After restoring a backup.** A backup brings back keys that had ended, players
who had been closed and players who had been erased, all with working Apple links.
So the runbook's restore steps (section 7, "Bad data or SQLite corruption is
proven") gain two:

1. After the runbook's step 5, while the recovery machine is still out of
   service, run `account-sign-out --all --unlink` on it. Only then promote it (the
   runbook's step 6).
2. Everyone signs in again, Ollie first, and is matched to their record with
   `account-link`. Ask each friend, then erase any record nobody claims: it may
   belong to someone who had deleted theirs since the backup.

**Other ways to let people in, and why not.** A one-use link is an invite code
again, and reopens the link work deferred on 15 October. A list of email
addresses fails for anyone who hides theirs from us, and means asking for
addresses. Opening the door for ten minutes would not show who came in.

## 6. Every place that assumes one player

**Where this stands (29 December 2026).** All of it is built. The tables below
are the list as it was on 22 December, and say what each place did then. Those
left for later are done as well: each player's own Hevy (`pl-hevy-per-user`), the
diaries and the weight for a workout, which follow the workout's player
(`HevyAssembly`), and lifting for everybody (`sh-train-friends`). The last look
through them (`pl-accounts-rest`) mended four more:

- Somebody with no Hevy waited for ever for their older Hevy history, so they had
  no records, no marks to beat and no past sets.
- A player with their own Hevy who also logs lifts in Ironroad has two queues. No
  two workouts of theirs are scored at once, and one queue does not take up what
  the other is scoring.
- An exercise that a player made up in their own Hevy could not be planned, and
  had no figures, until they had lifted it once.
- Deleting an account in the app ends the Hevy key at once, as closing it by
  command did.

Still the owner's alone, on purpose: the server's own Hevy key, the operator's
pages, `BODY_MASS_KG`, the copy to the test server, and being asked for the runs,
walks and rides of the years before Ironroad, which the privacy policy does not
allow for anybody else. `TwoPlayersEveryRouteTests` asks every player's route as
two players and as somebody let in that day.

**Requests.** `WebhookRouter.swift` has 72 key checks and
`XPForecastRoutes.swift` has 11 routes behind one: 80 player routes, 2 for the
operator, and 1 for publishing content, which keeps its own key. Work under way
adds more, so take the number from the route test in section 11, not from here.

| Place | Today | Change | Step |
|---|---|---|---|
| Every player route | Checks a shared key, then `SingleOwnerUserResolver` (`CurrentUser.swift:41`) says `owner` | One call to `identify` | 1 |
| 33 write routes, such as `WebhookRouter.swift:1700`, and the 4 forecast writes, through `writeConfigured` (`:225`, `XPForecastRoutes.swift:37`) | Ask first whether the shared key is set, and answer 503 if not | Move that answer into `identify`. Otherwise retiring the shared keys turns these writes into a 503. | 1 |
| `WebhookRouter.swift:1087` and `:1116` (reconciliation, health report) | Open to the read key | The operator key, still through `AppAuthenticator`. Never a player's. | 2 |
| `Sources/IronroadQA/QAProjectionRoutes.swift:39`, on the test server | Asks for "the" player | Keep today's key check and act on `owner` | 1 |

**Background work** (`Sources/IronroadServer/ServerComposition.swift`).

| Place | Today | Change | Step |
|---|---|---|---|
| `:471` decay and weekly digest, `:481` bonus weekend notices, `:488` forecast nudges, `:534` activity settlement | One player, fixed at start-up | Each pass reads the open accounts and does them in turn. One player's failure is logged and does not stop the next. | 19 |
| `:344` workout import, `:372` lift history, `:502` reconciliation, failed-workout retry, and recovery at start-up (`:321`) | One player, one Hevy key | Stay `owner` until `pl-hevy-per-user` | Later |
| `:270` diaries after a workout, `:286` weight for a workout | One player | Take the player of the workout, with `pl-hevy-per-user` | Later |

**Tied to one Hevy account**, all left to `pl-hevy-per-user`: the client and the
process-wide user (`Sources/ironroad-server/Entrypoint.swift:340`, `:157`), the
webhook secret (`WebhookIngestService.swift:91`), the ledger, processor and score
store (`IngestLedger.swift:26`, `WorkoutProcessor.swift:14`,
`ScoringWorkoutProcessor.swift:12`, all bound in `SQLiteStoreSet.swift:152`), the
forecast's routine library (`Entrypoint.swift:466`), the copy to the test server
(`DevForwarding.swift:20`) and the archive of unreadable deliveries
(`RawBodyArchive.swift:76`). Build one set of these per connected player. Also
move the Hevy download out of `ScoringSerializationGate`
(`ScoringWorkoutProcessor.swift:672`, `:706`), or one friend's slow Hevy would
hold up everyone. The copy to the test server should stay `owner` only.

**Wrong for a second player today.**

| Place | What would go wrong | Fix | Step |
|---|---|---|---|
| `Database.swift:843`, `SQLiteWorkoutOutcomeFinalizer.swift:564` | Only `owner` starts with a notification settings row, and scoring a workout throws without one | `account-admit` calls `provisionDefaultNotificationPreferences` (`SQLiteHealthOutcome.swift:58`), which today only runs when a Health activity arrives | 7 |
| `ServerConfiguration.swift:168`, used in `Entrypoint.swift` at `:186`, `:218`, `:247`, `:284`, `:357`, `:384` and `:471` | With no reading, anyone gets Ollie's `BODY_MASS_KG` | Only `owner` falls back to it. Others use their latest reading, or their first one for an older workout. With none, the workout fails and is retried until there is one, and the health report counts it meanwhile. `sh-onboarding` already plans to ask for a weight on joining. | 18 |
| `SQLiteLiftRecordsStore.swift:91`, `LiftRecords.swift:32` | The shared exercise table puts one player's custom exercise names in another's "never tried" list | Leave out custom exercises that the player's own workouts have never used. Not for `owner`, whose list must not change. `pl-hevy-per-user` then records whose each one is. The collection log, strength standards and diaries already skip custom exercises. | 18 |
| `XPForecastService.swift:216` | Refreshing saves Ollie's routines into the caller's account | Only `owner` may refresh until `pl-hevy-per-user` | 18 |
| `Database.swift:83`: `xp_award` has no player in its key | The same Health sample sent under two accounts is refused: 409 from `/awards/derived`, 503 from `/activities/health`, which the phone retries for ever | Answer 409 from both. The phone already stops retrying on a 409. | 18 |
| `SQLiteDevicePushRegistrationStore.swift:53` | A token moves between installations of one account only, so the last player's notices could reach the next player's phone | The newest registration of a token wins across all accounts | 12 |
| `PerSkillLevelUpNotificationMigration.swift:62` | A second account on the same installation id can be refused | A new installation id when the person changes (section 7) | 21 |
| `SQLiteMonitoringStore.swift:56` | The health report measures one player | Measure each and report the worst | 20 |
| `SQLiteRecoveryEnergyXPStore.swift:374` | 100 rows that keep failing would hold up every other player's | Page past failures, as `SQLiteRecoveryEnergyCheck.swift:284` does | 19 |
| `knownUsers()` in `SQLiteOperatorItemGrantStore.swift` | Finds players by scanning every table | Read `account` | 3 |
| `rescore`, `reattribute` and `activity-correction` | Always act on `owner` | Add `--user`, default `owner`. `energy-reprice` already re-prices everybody, and `--user` narrows it to one | 20 |
| `scripts/update_push.py:36` | One player's devices in its settings | Leave; it is Ollie's own tool | – |

**For every player on purpose, so leave alone:** the Energy sweeps
(`SQLiteRecoveryEnergyXPStore.swift:374`, `SQLiteRecoveryEnergyCheck.swift:284`),
claiming notifications (`SQLiteProgressionNotificationOutbox.swift:46`), the
count of failed notifications, disk checks, feature settings, the Energy and
Kinetics rules, and the dates of bonus weekends.

**Fine while everyone lives in the UK:** days and weeks are counted in London
time (`DiaryModel.swift:322`, `WeeklyXPPayload.swift:16`,
`DecayDigest.swift:168`, `SQLiteActivityAwards.swift:9`,
`PushNotifications.swift:414`, `XPForecastNudgeService.swift:22`).

**Friends' pages** (`sh-friends`) need a small answer of their own, not
`GET /skills`, which also carries the wallet and the decay forecast.

## 7. iPhone, Watch and widgets

**A stable name for a player's files comes first.** The phone names its files,
queues and Energy record after the server address and a hash of the read key
(`Apps/Shared/Orchestration/RecoveryEnergyScopeIdentity.swift`). A new key would
therefore look like a new player, and leave everything behind. Use `accountTag`
in place of the hash when the connection has one. There are 19 direct calls in
17 files; route them all through one property on `ConnectionSettings`. Ollie's
tag equals today's hash, so his names do not change, and going back to the
shared keys finds the same files. Use the project's own `SHA256.hexDigest`
(`Sources/IronroadCore/Avatar/SHA256.swift:89`) on every platform: today Linux
gets a different hash (`:43`), so a test there could prove nothing. **Ship this
before any personal key.**

**Keys and tag travel together.** The tag goes wherever the keys go:

| Where | Added |
|---|---|
| The saved connection (`PhoneConnectionProfile`, `ConnectionSettings.swift:407`) | `accountTag`, and Apple's user identifier (`credential.user`), which `getCredentialState` needs |
| The keys remembered for each server (`ServerWorldCredentials`, `ServerWorld.swift:78`) | The same two |
| The Watch's saved connection (`ConnectionSettings.swift:103`) and what the phone sends it | `accountTag` |
| A setup code (`SetupCode.swift`) | An optional tag, for a made-up player on the test server |

`save` takes the tag as a required argument, so the two can only change together.
Without this, switching Prod to Dev and back would bring the keys back without
their tag, and the app would look empty. A personal key with no tag, perhaps left
by an older build, means "sign in again", never a new player. Leave the schema
numbers at 3: older builds ignore new fields but refuse a new number (`:1641`).
Everything stays in the same Keychain items, on this device only, so a new iPhone
means signing in again. Reset the Energy snapshot only when the tag changes, not
the key.

**Signing in makes the phone forget the shared keys** for that server: it
replaces the remembered entry, removes any under the old ids `production` and
`practice`, and stops falling back to keys inside the build (`fields(for:)`,
`ConnectionSettings.swift:2123`). Otherwise two taps in Developer settings would
bring them back on a lost phone.

**What Settings shows.** For a Sign in with Apple connection, only that it is
signed in, and Sign out. Today the three keys are plain text fields
(`SettingsScreen.swift:473`, `:482`, `:491`) that anyone could copy. From step 17
the app also refuses typed keys and setup codes for anything but the test server,
debug builds aside. That stops someone handing a friend a code that would send
their weight and walks to another person's record or server.

**The server's address** is already in `ServerWorld.swift`, so a friend types
nothing.

**Watch.** The phone sends the read and notification keys as now, plus the tag.
`watchApplicationContext` still has no field for the app-write key. The Watch
needs the tag because three things compare names on both sides: equipment
discovery (`ConnectionSettings.swift:1901`), moving items in the bag (`:1009`)
and the lamp rub (`Apps/Shared/Orchestration/LampRelay.swift:8`). An older Watch
app is refused by all three, so update it before step 15. A separate Watch key
was left out on purpose: one sign-in ends both devices.
**[26 December 2026: the Watch has a narrow
[key of its own](2026-12-26-watch-key-design.md), which the iPhone asks for and
passes on. It ends with the sign-in it came from, so one sign-in still ends both.]**

**The Watch mark** is `INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp`
(`project.yml:302`). It touches the request recorded in the
[9 September plan](../plans/2026-09-09-independent-watch-workouts.md); the
[later one that day](../plans/2026-09-09-watch-phone-parity.md) put all set-up on
the iPhone. Test `false` in a private build at step 10. With the phone off, does a
real Watch still show skills, history, a new result and a notification? What
happens to a Watch app already installed?

Change it for good in `pl-friend-build`, the first build Apple reviews, together
with `scripts/verify-push-build-metadata.py:54`, which requires `true` and runs on
every device build. If the test fails, the Watch app gets Apple's button (watchOS
has it), the server accepts its bundle id as a second `aud`, and a player may have
one open sign-in on each kind of device.

**Complication and widgets.** The complication gets the read key through its
shared Keychain group, as now. The Skills widget reads a file the app writes, and
the notification extensions hold nothing. No change, except that both are emptied
as below.

**The button** goes in Settings under Connection, and in the first-run `connect`
step (`Apps/Shared/Orchestration/FirstRunFlow.swift`). Until step 16 it stays in
the folded Developer settings. A waiting phone remembers its two words and shows
them until the person taps again; nothing else on it changes. Signing in as the
player already on the phone replaces the connection without asking; anyone else
gets today's confirmation.

**After every sign-in, register for notifications again.** The server has just
switched the old registrations off. Do what the Retry button does
(`retryRegistration` on the branch of `nt-push-registration-recovery`), on the
iPhone at once and on the Watch when it takes its new keys.

**A refused key.** On 401 with a personal key: stop sending, keep the keys, files
and queues, empty the widget file and the complication, clear the app's delivered
notices, and say "This iPhone was signed out. Sign in again to carry on." Nothing
is deleted, so a mistake or a server rollback loses nothing. The Watch says "Sign
in again on your iPhone."

**Signing out**, in this order:

1. Unregister with Apple for notifications and clear the delivered notices.
   Nothing in `Apps` does either today. Both should work with no signal; try it at
   step 13.
2. `POST /auth/sign-out`. If the server cannot be reached, keep only the
   app-write key, in a separate Keychain item called "sign-out owed", and send it
   again at each launch until the answer is 204 or 401, even if someone else has
   signed in since.
3. Clear the saved connection and that server's remembered keys. This needs new
   code: `save` refuses an empty key today. Keep the last player's tag, to know
   the same person when they return.
4. Send the Watch an empty connection with a higher generation. On receiving it
   the Watch empties its complication and does item 1 for itself.
5. Empty the widget file.

A signed-out phone must not reconnect itself from bundled keys
(`connectToDefaultWorldIfUnconfigured`).

**A different person on the same iPhone** is one whose tag differs from the last
player's on that server. Before saving the new connection, delete the last
player's files and saved settings, the three things kept per phone rather than
per player (the unanswered walk, `ironroad.journey.pendingSpend`; the first-run
mark; the push installation id, `NotificationInstallation.swift:371`) and the
shared network cache, and tell the Watch to renew its own installation id. Say
first if anything unsent will be lost.

## 8. Removed at Apple, and deleting an account

**Removed at Apple.** At launch and on coming to the front, the app calls
`getCredentialState`, which is local and free, and it listens for
`credentialRevokedNotification`. On `revoked` or `notFound` it signs out with the
reason `apple`, and `account-list` shows it, so Ollie can ask his friend what they
meant. On anything else, an error included, it does nothing. A made-up player
connected by a setup code has no Apple identifier, so the check is skipped.

To confirm: Apple's note on deletion (TN3194) lists deleting the person's data
among the steps after such a notice, in a passage about account deletion. If
reviewers want that every time, erase after a set number of days instead.

**Delete my account** belongs with `pl-data-deletion`. It is four pieces, steps
22 to 25:

1. **Close it.** The person confirms, and signs in with Apple again, which Apple
   allows here. The app sends `POST /account/delete` with the app-write key, a new
   ticket and note, and this time Apple's one-use authorisation code. The server
   makes every check in section 1 and that it is the same person. It always needs
   the note, so a copied key cannot delete anyone. One transaction then ends the
   keys and notifications, removes the Apple link, and sets `closed_at` and
   `erase_requested_at`. Background work skips a closed account.
2. **Tell Apple.** The server swaps the code for a token, revokes it, and keeps
   neither. If its own call to Apple fails, deletion carries on and the answer
   says so; the phone then shows how to remove Ironroad in the Apple Account
   settings by hand, as Apple's note advises for an app with no token.
3. **Answer** 202: deletion has started. The phone clears itself completely. If
   the answer is lost, it takes a later 401 to mean the same.
4. **Erase the rows** straight after, in one transaction, with the same row
   deletion as `account-erase`. Do it again at start-up if a restart got in the
   way, and once more in the next daily pass at least an hour later. That last
   time catches anything a request already under way wrote late, and only then
   does the `account` row itself go.

- **No rebuild of the file.** `account-erase` rebuilds the whole database so that
  deleted text is really gone. That stops every save while it runs and upsets the
  Energy check. In the running server use SQLite's `secure_delete` instead, which
  blanks each row as it goes, and then empty the write-ahead log. Ubuntu's SQLite
  has it on by default (checked on 24.04; the server image is 22.04, so check
  `PRAGMA secure_delete` there). Agree this with `pl-data-deletion`; its command
  may not need the rebuild either.
- **Someone who cannot sign in to Apple** asks Ollie, who runs `account-close`
  and then `account-erase`. Apple allows deletion by hand if people are told how
  long it takes and when it is done.
- **The button is refused for `owner`.** That record is erased only by the
  command, which has its own extra flag for it.
- **The Apple private key** is used only here. It adds two Fly secrets, a key id
  and the key, set up like `APNS_KEY_ID` and `APNS_PRIVATE_KEY_BASE64`, at step 24
  and not before. The team id is already there as `APNS_TEAM_ID`.
- **A waiting period** is question 17, Ollie's. If he wants one, item 4 starts
  that many days later.

**Optional, later: Apple's own notices.** `POST /auth/apple/notices`, checked
with the same keys, issuer and audience, treats `consent-revoked` and
`account-deleted` as "removed at Apple" and logs anything else. It closes the gap
until the phone next opens.

## 9. Failure cases

| Case | Server | Phone |
|---|---|---|
| Server cannot reach Apple | 503 from the challenge if it has no usable key set: older than seven days, or none since a restart. Only deleting an account also calls Apple. | "Apple can't be reached. Try again soon." |
| Phone cannot reach Apple | Sees nothing | Apple's sheet fails; nothing is sent |
| The same note sent twice | 409: the ticket is used up | Starts again |
| A copied note with someone else's ticket | 401: the nonce differs | – |
| A note made for another server, sent to production | 401: that server's address is in the nonce, not production's | No button on an unknown server |
| The answer is lost on the way back | The keys were made but never arrived | Tapping again ends them and makes new ones |
| Lost iPhone | A new sign-in or `account-sign-out` ends the old keys and notifications | Old phone and Watch show "signed out" |
| A key is copied | It works until that sign-in ends, a year at most. It cannot delete the account. | Sign out and in again to stop it |
| Signed out with no signal | Hears at the next launch with a signal, or ends the sign-in after 180 days | Notices stop on the iPhone at once, and on the Watch when it next hears from the iPhone |
| Apple Account deleted | Nothing, unless notices are on | `getCredentialState` reports it; signs out |
| Closed or erased player signs in | No link is left, so they join the waiting list. Ollie can link them back to a closed record, never an erased one. | Waiting |
| Server restarts during a deletion | Finishes it at start-up | Already cleared |
| A player changes to another Apple Account | They join the waiting list, and `account-link --user <id> --replace` gives them their own record back | Signs in again; the tag is the same, so nothing is lost |
| Database cannot be read | 503, never 401 | Keeps its keys and tries later |
| Backup restored | `account-sign-out --all --unlink` before it goes back into service (section 5) | Everyone signs in again |
| Server rolled back past step 4 | Personal keys get 401 | Keeps its keys, which work again after rolling forward |

## 10. Limits

All but the waiting list are in memory, so they start again with the server. A
stranger cannot use up anyone's turn, and no IP address is needed. The waiting
list is the one thing strangers share. Filling it takes twenty Apple Accounts,
and `account-refuse` makes room.

| What | Limit |
|---|---|
| Tickets | None. Handing one out costs almost nothing and stores nothing. |
| Sign-in body | 16 KB |
| Waiting list | 20 people, 14 days, then 503 `waiting_list_full` |
| Fetching Apple's keys for an unknown `kid` | Once every five minutes |
| One player's requests, iPhone and Watch together | 300 a minute, then 429 |
| Of those, `/awards/derived` and `/activities/health` | 30 a minute and 300 a day, then 429 |

The last two are for a friend's faulty app or a copied key. Every award replays
that player's history inside the server's one write slot
(`SQLiteDerivedAwardStore.swift`, `SQLiteProjectionStore.swift:115`) and adds rows
for good, so a loop would hold up everyone. The phone sends at most 20 a pass
(`CardioAwardStore.swift:55`), keeps what a 429 refuses and sends it later, so
nothing is lost. The count is made inside `identify`, for personal keys only, and
leaves out a request that is refused. The numbers are a first guess: check them
against a busy launch at step 11.

## 11. Tests, and what needs a Mac

**On Linux, without Apple.** Tests make an RSA key pair and pass its public half
in where Apple's key set would be. They cover:

- every row of the check table in section 1, each broken on its own, plus `alg`
  set to `none` and a key set with keys that are too small or the wrong kind;
- a note made for one server's address, passed on to another with that server's
  own ticket: refused;
- one ticket used twice at the same moment: exactly one wins;
- key set: unknown `kid`, an empty list from Apple, Apple down with a fresh set,
  an old one and none;
- that the address in `ServerWorld.swift` and in each `fly` file is the same;
- linking `owner` twice at once, and one Apple Account to two records;
- every route with no key, each wrong scope, an old shared key with the shared
  keys off, an ended key, a key 180 days unused or a year old, a player over the
  limit, and a database fault. Read the list off `router.routes`, as
  `Tests/IronroadQATests/QADevRouteAuthParityTests.swift` does, so a new route
  cannot be missed. Only `/health`, the webhook and the two sign-in routes may
  answer without a key;
- each setting and the refused combinations;
- the whole exchange with the log captured: no note, key, nonce or Apple
  identifier appears in it;
- devices registered with a shared key, then a sign-in, then a sign-out: nothing
  is left switched on;
- a restored copy after `--all --unlink`: no old key works and no Apple Account
  opens anything;
- a deletion cut short by a restart, and a write that lands just after the erase:
  no row is left;
- that a phone moving from shared keys to a personal key keeps the same file
  names, with one known result pinned, and does so after Prod to Dev to Prod and
  after a relaunch (`Tests/IronroadAppOrchestrationTests`).

**The test server** needs four things before anyone can sign in there (step 8):

- **A stand-in for Apple**, in `IronroadQA`, which never links into production. It
  signs notes for made-up people. Its key is made at start-up, never saved, and
  accepted only for identifiers that begin `test.`, so it cannot sign as a real
  person. Its route needs the webhook secret like the other ten, so the count in
  `QADevRouteAuthParityTests` becomes eleven. Apple's real keys are accepted
  beside it, so a real iPhone can sign in there before production is touched.
- **The commands in section 5.** Its image holds only `ironroad-qa-server`, which
  reads no commands today, and may never hold code that names Hevy's address. So
  keep the commands in a shared library and offer them from both programs.
- **An HTTP client** for Apple's one address, set up as step 6 in section 12 says.
- **The real clock** for `exp` (section 1).

The two-player run there covers Health activities, Energy, items and queued
notifications, with the fixture from `qa-two-user-isolation`. A second player's
gym sessions wait for `pl-hevy-per-user`.

**On a Mac, or in Ollie's developer account.**

| What | Where |
|---|---|
| Turn on Sign in with Apple for the iPhone app's App ID, as a primary | Developer account, or Xcode's automatic signing |
| Entitlement `com.apple.developer.applesignin`. Let Xcode write its value once, and copy that. | `Apps/iOS/Ironroad.entitlements` only |
| Make the iPhone app's distribution profile again; changing the App ID ends the old one | Developer account |
| Refuse a build without the entitlement | `audit()` in `scripts/prepare_testflight.py:143` |
| Sign-in screen, sign-out, `getCredentialState`, Watch hand-over | Xcode and a real iPhone and Watch |
| One real note checked by hand: its `alg`, `aud`, lifetime and nonce | Real iPhone, at step 11. Never paste the note anywhere. |
| The Watch mark with the phone off (section 7) | A private build from Xcode, on a real Watch |
| External testers: builds that are not internal-only | `testFlightInternalTestingOnly` in `scripts/prepare_testflight.py`; belongs to `pl-friend-build` |
| Privacy manifest and labels: User ID, and Device ID for the push identifiers | [Privacy audit](../../product/2026-12-22-privacy-audit.md). Device ID is declared; User ID is still to add, in the first build that has the sign-in button, even while the server's switch is off; belongs to `pl-privacy-policy` |

## 12. Build order

Each piece is meant to be a day or less. On the live server sign-in stays off
until step 15. A step with no setting changes nothing while `owner` is the only
player. Steps 18 to 20 depend on step 3 at most, so they can be done early. Steps
22 to 25 belong to `pl-data-deletion`, and the rest to `pl-auth`.

Two pieces of work under way must be merged first: the erase command from
`pl-data-deletion` before step 3, for its list of tables, and
`nt-push-registration-recovery` before step 12, for the reason a registration was
switched off and the Retry button.

Migrations only add tables, so until step 15 each server step can be undone by
deploying the image before it, which ignores them. After step 15 do not go back
past step 4: an older server does not know personal keys, and will not start once
the three shared ones are deleted. Section 7 of the
[production runbook](../../operations/production-runbook.md) still applies.

| | Piece | What is in it | Migration or setting | Mac? |
|---|---|---|---|---|
| 1 | One place that knows who is asking | `CallerIdentifying` over today's shared keys, on every player route, with the answers in section 3. Remove `.apiRequest` from `CurrentUserOrigin`, so the compiler finds any left. The route test from section 11, for today's keys. Nothing a player can see changes. | – | No |
| 2 | Operator key | New scope for the health report, reconciliation and the new summary. Move the runbook's live checks to it (section 14). There is no outside monitor to move: the heartbeat calls out and needs no key. The shared read key opens the first two as well, until the shared keys are turned off. | `OPERATOR_API_KEY` | No |
| 3 | Accounts | `account` and `join_request`, the `owner` row at start-up, `account-list`, the grant tool's list of players, manifest lines | v86 | No |
| 4 | Personal keys | Make, look up and end keys; limits per player; the last use of a shared key; the daily pass; two settings. Nothing hands a key out yet. Built as `ServerCallers`, `PlayerRequestLimiter` and `AccountUpkeepService` in `Sources/IronroadServer`, over `SQLiteSignInStore`. Switching off notification registrations waits for step 12, and `SQLiteSignInStore.end` marks the one place for it. | v90, `IRONROAD_SIGN_IN` (off), `IRONROAD_SHARED_KEYS` (on); `IRONROAD_PUBLIC_URL` is checked from here on, because sign-in may not be on without it | No |
| 5 | Checking Apple's note | Tickets, the checks and the key set, with a local key pair. Not connected to a route. Built as `SignInTickets`, `ApplePublicKeys` and `AppleNoteCheck` in `Sources/IronroadServer`. | – | No |
| 6 | Sign-in routes | The ticket route, sign-in, sign-out, waiting list. The sign-in route checks the request body (413 or 400), writes the log line for a good note, and takes the ticket's mark back if it then answers 503. The call to Apple has an HTTP client of its own with redirects turned off, shut down with the server: the shared client follows redirects, and that is a setting of the client, not of one call. The call reads at most 64 KB and stops when cancelled. `ApplePublicKeys` enforces the five seconds. Built as `SignInRoutes` in `Sources/IronroadServer`, with the call to Apple as `AppleKeyClient` in `Sources/AppleSignInKit`, which names no other address and so can go in the test server too (step 8). | `IRONROAD_PUBLIC_URL`; behind `IRONROAD_SIGN_IN` | No |
| 7 | Letting people in | The other commands, the guided script, `docs/operations/player-accounts.md` and the restore steps in the runbook. Built as `SQLiteAccountCommands` in `Sources/IronroadPersistence` | – | No |
| 8 | Test server ready | The four things in section 11, and the two-player run. Built as `StandInApple` in `Sources/IronroadQA`, `AccountCommandRunner` in `Sources/IronroadPersistence`, which both programs call, and `TwoPlayersTests`. The test server still has to be deployed | – | No |
| 9 | Stable file names | `accountTag` everywhere in section 7, unused until there are personal keys. Built as `AccountTag` beside `RecoveryEnergyScopeIdentity`, and `ConnectionSettings.accountScope`, which every store now asks; `PlayerFileNameScanTests` keeps it that way | – | Yes |
| 10 | Apple set-up | Capability, entitlement, profile, build check; the Watch mark tested with the phone off. Ollie switched the capability on, on 27 December 2026. `scripts/prepare_testflight.py` refuses an iPhone build without the entitlement, and the privacy manifest declares the User ID. The Watch mark waits for a real Watch | – | Yes |
| 11 | Sign-in screen | Button and waiting state; hiding the keys and forgetting the shared ones. In Developer settings, and tried against the test server first. One real note read by hand. Built as `SignInExchange` in `Apps/Shared/Orchestration` and `Apps/iOS/SignIn`, on the connection page of both the iPhone and the iPad. It signs in to the world chosen in the Developer settings picker. A test run (`PhoneSignInReview`) reaches neither Apple nor a server. Ollie signed in on a real iPhone and Watch against the test server on 27 December 2026, so a real note has been accepted, and came back to their own record afterwards. Developer settings › Dev › Play as a new player then runs the whole welcome against the test server (`FirstRunJoining`), which is step 16 rehearsed | – | Yes |
| 12 | Notifications follow the sign-in | Server: registrations go off when a sign-in starts or ends, with the new reason `signed_out`; newest token wins. A phone's registration also passes to the next player with its level-up deliveries removed, so the clean start in step 21 is no longer the only thing that makes it work. Built as `SQLiteDevicePushRegistrationStore.switchOffAll`, called by `SQLiteSignInStore.end` | – | No |
| 13 | Signing out, app | The order in section 7, the sign-out that is owed, and registering again after a sign-in. Built as `ConnectionSettings.signOut` and `OwedSignOut`, settled whenever the app comes to the front, and `followSignIn` in both notification coordinators | – | Yes |
| 14 | Being signed out | What the iPhone, Watch, widget and complication do with a refused key (section 7), and the check with Apple at launch (section 8). Built as `ConnectionSettings.signInHasEnded` and `URLSession.serverData`, which every request goes through. The phone does not remember across launches that a key was refused: it asks once more at the next one, so a server put back to an earlier copy mends itself. The check with Apple is `PhoneSignInUpkeep` | – | Yes |
| 15 | Ollie moves over | See below | `IRONROAD_SIGN_IN=owner` | No |
| 16 | The button moves | From Developer settings into Connection and the first run | – | Yes |
| 17 | The shared keys retire | See below | `IRONROAD_SHARED_KEYS=false` | Yes |
| 18 | Safe data for a second player | Weight, custom exercise names, forecast refresh, repeated Health samples. Built as `bodyMassKilograms(for:)` and `SQLiteBodyMassProvider`, `SQLiteLiftRecordsStore.readTemplates`, `XPForecastService.refreshLibrary` and `anotherPlayerSent`. Every lift is scored against the player's weight, so the planner estimates none for a player without one and says why. `GET /body-mass` answers them 404 `body_mass_not_given`; the phone tells that apart from a server it cannot reach, and the first run then asks for a weight | – | No |
| 19 | Background work for everyone | The four loops and the Energy sweep. Built as `EveryPlayer`, which puts the owner first and serves them even if the accounts cannot be read, and in `SQLiteRecoveryEnergyXPStore.finalizeExpired` | – | No |
| 20 | Reports and commands for everyone | The health report, and `--user` on the four commands. Built as `MonitoringEvaluator.worst`, `SQLiteAccountStore.player` and `ServerCommandLine.oneUser`. The report skips another player's Hevy, which nobody reads yet, and what their iPhone has not sent is a warning at most | – | No |
| 21 | A different person on the same iPhone | The clean start in section 7, on the iPhone and the Watch. Built as `PlayerTraces`, which finds a player's files and settings by the name they carry, and `ConnectionSettings.startClean`. Only a sign-in that names somebody else on the same server clears anything: a setup code, the shared keys and the other server never do. The connection is changed first and the clearing follows, with a note that the next launch clears once more. Something unsent is said first, also on a signed-out phone. The Watch works it out from its new connection and, having nowhere to ask, keeps a workout it has not sent, and a lamp rub with no answer yet, under its own player's name. A deleted player's go as well. The new person gets the welcome | – | Yes |
| 22 | Delete my account: close it | Section 8, items 1 and 3. Built as `POST /account/delete` in `AccountDeletion`. A note from another Apple Account is 403, because the app takes 401 to mean that its key is no good. `GET /account` says whether this player may ask, so the owner is never shown the button | Behind `IRONROAD_SIGN_IN` | No |
| 23 | Delete my account: erase the rows | Section 8, item 4. Built as `SQLiteAccountErasure`, straight after the answer and again in `AccountUpkeepService`. A custom exercise that only this player's workouts used goes too, and the server asks Hevy for the list again | – | No |
| 24 | Delete my account: tell Apple | Section 8, item 2. Built as `AppleRemoval`. Without the secrets everything else still works, and the phone says how to take Ironroad off by hand | Two secrets for the Apple private key: `APPLE_SIGN_IN_KEY_ID` and `APPLE_SIGN_IN_PRIVATE_KEY_BASE64` | No |
| 25 | Delete my account: the screen | In Settings, under Connection. Built as `PhoneSignIn.deleteAccount` and `ConnectionSettings.forgetDeletedPlayer`, on the iPhone and the iPad. After a lost answer the phone notes that it asked: the next refusal of its key clears it, and a key that still works takes the note back. The Watch is told whose account went and clears that player too, its own sign-in and unsent workouts included | – | Yes |

Then come the other nodes that `go-friends` waits for: `pl-hevy-per-user`,
`pl-privacy-policy`, `sh-onboarding`, `pl-friend-build` (with the Watch mark),
`sh-friends`, `sh-leaderboard` and `qa-two-user-isolation`. Last, set
`IRONROAD_SIGN_IN=friends`. Apple's notices can follow at any time.

**Step 15, Ollie moves over.** It needs no new build once his iPhone and Watch
run the app from step 14.

1. Take a snapshot. Set `IRONROAD_SIGN_IN=owner`.
2. On the iPhone tap Sign in with Apple, run `account-link` for `owner`, and tap
   again. Open the Watch app once: until it takes its new keys it gets no
   notifications.
3. Check the level, Energy, unsent items, a walk, the widget and complication,
   and a notification on both devices.
4. To go back, set it to `off` and paste the setup code again.

**Step 17, the shared keys retire**, on the day Ollie picks. The suggestion is a
week after step 15. `account-list` shows when one was last used. Do not wait for
that to go quiet: a use he cannot explain is a reason to go sooner.

**[28 December 2026: prepared and not done.]** `fly.toml` names the setting, still
`"true"`. The day's steps, with what to check first, are in
[section 10 of the runbook](../../operations/production-runbook.md#retiring-the-three-shared-keys),
and `scripts/snapshot_rehearsal.py` turns the shared keys on for its own copy
whatever the live server does. Item 4 below, the app that takes typed keys for the
test server only, is not written.

1. Set `IRONROAD_SHARED_KEYS=false`. It can be turned back on.
2. Run `account-sign-out --user owner` and sign in again. That switches off any
   older device that had registered again with a shared key, and proves he can
   get back in without one.
3. Delete the three Fly secrets, keeping the read key in the password manager
   (section 2). Take Prod out of `Secrets/worlds.json`.
4. Release the app that takes typed keys and setup codes for the test server only.

From then on these no longer work against the live server, so point them at the
test server or retire them: setup codes (`tools/connection/setup_code.py`),
`scripts/verify-notifications.sh`, `tools/qa/skill_ledger_probe.py` and
`tools/art/logged_exercises.py`. For the last one,
`scripts/list_exercises_without_art.py` already asks the live server a similar
question without a key. `scripts/snapshot_rehearsal.py` copies the settings in
`fly.toml`, so for its own copy of the server it must turn the shared keys on and
sign-in off.

Each step that players can see adds its line to `Apps/Shared/releases.json`: 16,
17, 21 and 25.

## 13. Apple facts

**Confirmed** in Apple's documentation on 22 December 2026:

| Fact | Where |
|---|---|
| The five checks: signature, nonce, `iss`, `aud`, `exp`. The app then runs its own sessions. Asking for a new note at every launch, or more than daily, can fail. | [Verifying a user](https://developer.apple.com/documentation/signinwithapple/verifying-a-user) |
| The app chooses the nonce: it is a string to pass to Apple | [nonce](https://developer.apple.com/documentation/authenticationservices/asauthorizationopenidrequest/nonce) |
| `aud` is the app's client id, which for a native app is its bundle id | [id_token](https://developer.apple.com/documentation/signinwithapplejs/authorizationi/id_token), [TN3159](https://developer.apple.com/documentation/technotes/tn3159-migrating-sign-in-with-apple-users-for-an-app-transfer) |
| `sub` is stable, the same across one developer team's apps, and does not change if someone stops and starts again. Email must not be used to identify anyone. | id_token |
| If `nonce_supported` is true, a missing nonce must fail | id_token |
| Several public keys at once, and their number changes; pick by `kid`. The keys are RSA. | [Public keys](https://developer.apple.com/documentation/signinwithapplerestapi/fetch-apple's-public-key-for-verifying-token-signature) |
| Native apps only allow the Apple Account signed in on the device | [Authenticating users](https://developer.apple.com/documentation/signinwithapple/authenticating-users-with-sign-in-with-apple) |
| `getCredentialState` is local and free. If the Apple Account changes, sign the current player out. | Verifying a user |
| New accounts are advised to swap the code and keep Apple's tokens (approach 2) | [TN3194](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple) |
| Deletion must be in the app, may ask for a fresh sign-in, may be done by hand in reasonable time, and should revoke Apple's tokens. Having no token is no reason to refuse. | [Account deletion](https://developer.apple.com/support/offering-account-deletion-in-your-app), TN3194 |
| Revoking needs a token, which can be had by swapping a one-use code within five minutes, using a signed secret made with a private key | [Tokens](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens), [Revoke](https://developer.apple.com/documentation/signinwithapplerestapi/revoke-tokens) |
| After an Apple Account is deleted, native apps get no revoked notification, only `getCredentialState` | [Account changes](https://developer.apple.com/documentation/signinwithapple/processing-changes-for-sign-in-with-apple-accounts) |
| Signing out is a reason to unregister for notifications, on the iPhone and on the Watch | [iPhone](https://developer.apple.com/documentation/uikit/uiapplication/unregisterforremotenotifications()), [Watch](https://developer.apple.com/documentation/watchkit/wkapplication/unregisterforremotenotifications()) |
| Unless told otherwise, the iPhone may keep web answers on disk | [Accessing cached data](https://developer.apple.com/documentation/foundation/accessing-cached-data) |
| A Watch app that runs without the iPhone app must let people create an account and sign in on the Watch | [Watch sign-in](https://developer.apple.com/documentation/watchos-apps/authenticating-users-on-apple-watch) |
| The Watch mark says whether people can "install and run" the Watch app independently of the iPhone app. An app marked as dependent cannot be opened until the iPhone app is installed, and "even dependent apps are likely to be away from the paired iPhone for extended periods". Notifications can be sent straight to the Watch for either kind. | [The mark](https://developer.apple.com/documentation/bundleresources/information-property-list/wkrunsindependentlyofcompanionapp), [Independent Watch apps](https://developer.apple.com/documentation/watchos-apps/creating-independent-watchos-apps), [Keeping content up to date](https://developer.apple.com/documentation/watchos-apps/keeping-your-watchos-app-s-content-up-to-date), [Notifications](https://developer.apple.com/documentation/watchos-apps/enabling-and-receiving-notifications) |
| Changing an App ID's capabilities ends its existing profiles | [App capabilities](https://developer.apple.com/help/account/identifiers/enable-app-capabilities) |
| The first external build is reviewed; builds last 90 days; internal-only builds cannot go to external testers. Internal testers must belong to your own organisation. | [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/), [External testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers), [licence 7.4](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) |
| The two rules quoted under "Two of Apple's rules to settle early" | [Review guidelines](https://developer.apple.com/app-store/review/guidelines/) 5.1.1(v) and 2.2 |

**To confirm:**

| Question | Settle it |
|---|---|
| The signing algorithm. One page says "E256", but the keys are RSA, so `RS256` is expected. | Step 11: read `alg` in the live key set and one real note |
| How long a note lasts, and that the nonce comes back exactly as sent | Step 11 |
| How often Apple changes its keys, and how long to keep a copy | Not stated; the daily refresh and the unknown-`kid` fetch cover it |
| Whether unregistering for notifications takes effect with no signal | Step 13, on a real iPhone and Watch |
| Whether a Watch app marked as needing the iPhone app still reads our server with the phone off, and what the change does to one already installed | Step 10, on a real Watch |
| Whether reviewers accept leaving the code swap until deletion | First external review. If not, add approach 2. |
| Whether removing Ironroad at Apple obliges us to delete the data | First external review |
| How a reviewer gets into an app that only lets in invited people. Idea: a setup code for a made-up player on the test server, with that player's own keys, and that server set to `closed` so they go on working. Never its shared keys, which open `owner`. | Before the first external build |
| Whether Hevy counts as a social network under 5.1.1(v), and whether 2.2 blocks an app with no App Store plan | Before `pl-hevy-per-user` and `pl-friend-build` |
| Whether offering only Apple's sign-in satisfies guideline 4.8 | First external review |
| Whether Apple sends a missed notice again, the exact name `account-deleted`, and whether `events` arrives as an object or as text | Only if notices are built; accept both forms |

## 14. To correct elsewhere

| Where | What is wrong, or will be | Step |
|---|---|---|
| `Sources/IronroadServer/CurrentUser.swift:7`, and `HANDOVER.md:1110` | They say one resolver decides who is asking and accounts need "nothing else". Section 6 is the rest. | 1 |
| `HANDOVER.md:1118` | It expects exactly four mentions of `.owner`. The owner-only rules here add more, so it needs a new list. | 3, then 7 and 18 |
| `docs/operations/production-runbook.md`, sections 1, 4, 5, 6 and 9, "Workout-only source recovery" and the rollback levers in section 7 | They read the live server with the shared keys, `GET /sync` included. | 2 |
| The same, restoring a backup in section 7 | It does not mention accounts (section 5 here). | 7 |
| The same, sections 10 and 11 | They rotate the shared keys and explain a 401 by them. Section 10 also says the Watch gets only the read key; it gets the notification key too. | 17 |
| `docs/operations/push-notifications.md` | It checks the live server with all three shared keys. | 17 |
| `docs/operations/dev-server.md` | Ten `/dev` routes become eleven, and there are commands to describe. | 8 |
| `SQLiteDevicePushRegistrationStore.swift` | It says two players can never register the same installation id. They can: the id outlives an account change. | 12 |
| `scripts/verify-push-build-metadata.py:54`, and `HANDOVER.md:1259` | They describe a Watch app that can be installed on its own. | `pl-friend-build` |
| `qa-two-user-isolation` on the roadmap | It says signing out "clears private phone/Watch state". Choice 7 keeps unsent progress for the same person. Whichever Ollie picks, make the two agree. | 13 |
| `ironroad-app-spec.md:886` | It says Health data never leaves the phone. Weight and the Energy timeline now do. Friends must be told, so the privacy policy cannot copy that line. | `pl-privacy-policy` |
