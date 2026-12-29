# The Watch's own key: design

Date: 26 December 2026 · Roadmap node: `sh-watch-first`
Status: **live since 27 December 2026** ([the release](../../operations/2026-12-27-watch-by-itself-release.md)). Ollie had
asked on the 26th to go straight to building ("When design is done move straight
onto implementing"). The choices marked *mine* are Claude's and can be overruled.
Read with: [the first release](2026-12-26-watch-first-release-design.md) and
[the phone-off test evening](../plans/2026-12-26-watch-phone-off-test-evening.md).

## In plain words

Today the Watch can look but not touch. Every change to your game goes through the iPhone, because only
the iPhone holds the key that allows changes. That is why a shut box on the Watch says "Open it on your
iPhone".

The Watch gets a key of its own. It opens everything the Watch-first design needs, for every stage, and
nothing else. You never see it, type it or paste it: the iPhone asks our server for it and passes it on.

**What it can do**

| You can, on the Watch alone | Stage of the design |
|---|---|
| Open a box or casket | 1, first release |
| Rub a lamp | 1 |
| Put gear on, take it off, keep or wear a find | 1 |
| Drink a shake | 1 |
| Answer "Same activity?" | 1 |
| Send a finished run, walk, hike, swim or outdoor ride | 1 |
| Settle the visitor's errand | 1 |
| Refresh today's plan from Hevy | 2 |
| Claim an achievement reward, and mark it seen | 2 |
| Send the climb of an outing, for the achievements that count it | 3 |
| Save your body weight | 5 |
| Turn alerts on or off | 5 |
| ~~Send a finished lifting session, which our server writes into your Hevy~~ Replaced on 27 December 2026: Ironroad keeps the lift itself and writes nothing to Hevy ([the plan](../plans/2026-12-27-train-08-lift-from-the-watch.md)) | 4, new route |

**What it can never do:** sell, buy, mix, drop or recover items; discard gear; delete a workout; fight;
spend Move Points; change a plan; pause skill fading; change your Energy; add XP directly; make or read
keys; publish anything; see the server's own reports.

**If you lose the Watch:** iPhone Settings gets a switch, "Watch can make changes". Off ends the key on the
server and leaves the iPhone alone. It says "Off" only once the server has answered; with no signal it
says "Turning off…" and keeps trying. The switch stays there after you unpair the Watch, and unpairing
ends the key by itself. A lost Watch can still show your progress and get notices, and the switch says so.
(Taking that away means changing the iPhone's keys. That comes with sign-in.)

## What was asked for

Ollie, 26 December: "Spec then when finished go to Plan and at the end we can rework the key so it
enables it all." The first idea was a key for the first release's six actions. This is the reworked one:
one key, one list, every stage.

**Goals**
- One key for the whole Watch-first design. A later stage adds screens, not keys.
- No set-up, no code, no field. Someone already connected gets it by opening the iPhone app once, and
  usually without doing even that.
- It works the same with today's shared keys and with Sign in with Apple.
- It can be ended at once.

**Not goals**
- Ending a lost Watch's reading. Named above as a limit.
- A key for the iPad or a second iPhone.

**It would be a failure if**
- the iPhone's full key reached the Watch;
- a route nobody listed could be opened by it;
- a Watch with a good key were told it is signed out;
- a player had to do something by hand to get it back.

## Positions this replaces

| What was written | Whose | What changes |
|---|---|---|
| "Giving the Watch a lamp-only key, or the full key, was rejected" ([lamp ritual](2026-10-03-lamp-ritual-design.md), decision 3) and "A Watch key of any kind" in its out-of-scope list | Agreed with Ollie, 3 October | The Watch has a narrow key. The full key still never reaches it |
| The Watch rubs only while the iPhone is reachable (same page, decision 11) | Agreed with Ollie | It rubs whenever it has signal. Still never queued, and "Check result" stays |
| "Opening reward caskets from the Watch" out of scope (same page); only the iPhone opens a box (T11); boxes opened through the iPhone (T12) | Ollie's page; T11 and T12 chosen for him | The Watch opens boxes itself |
| "A separate Watch key was left out on purpose: one sign-in ends both devices" ([sign-in](2026-12-22-sign-in-design.md), section 7) | Chosen for Ollie | It has one, and it still ends with the sign-in it came from |
| "Giving the Watch the app-write key would break binding decision 7" (reward reveal plan), the relay in the equipment pilot, "equipment mutation remains with the phone" (parity plan), "no gameplay or workout-import mutation on Watch" (independence plan) | Earlier sessions | Replaced for the actions listed here |

These are Ollie's earlier words the other way, and they stand: "Configure on iPhone once; supported Watch
reward actions subsequently work directly with the server" (EP8, 10 September), and "the write key never
leaves the iPhone" (2 September), which this keeps. Each old line gets a dated note beside it. None is
rewritten.

## Approaches

**A. Send the iPhone's full key to the Watch.** No server work at all. A lost or copied Watch could then
sell gear, delete workouts and add XP, and it breaks a binding rule. Ruled out.

**B. One new secret on the server, copied into the setup code.** Small, and it follows how today's keys
work. But every connected player would have to paste a new code; ending one Watch would mean a server
restart; and sign-in would need a second scheme.

**C. A key the iPhone asks the server for.** *Picked.* The server makes it, keeps only a fingerprint, and
forgets it on request. It costs one small table and two routes. It behaves the same under shared keys and
sign-in.

**One key or one per stage?** Three groups of powers, switched on per stage, were considered and dropped.
They add a second list to keep in step for no safety the single list does not give: each route is named
one by one either way.

**The worst a copied key could do.** Spend lamps on the wrong skill, open boxes, change what is worn, send
an invented outing, claim a finished achievement, or save a false weight. An outing can be deleted from
the iPhone; a weight, an achievement outing and a claim cannot. So the server is stricter with a Watch
than with an iPhone about those: recent things only, of a believable length.

## How it works

1. **Made on request.** `POST /watch/key`, allowed only to the iPhone's full key, answers
   `{"schemaVersion":1,"watchKey":"irw1_…"}` and ends any earlier one. One per player. `DELETE /watch/key`
   ends it and answers 204 whether or not there was one.
2. **Passed on.** The iPhone keeps it in its Keychain and sends it to the Watch as a separate small
   record beside the connection settings: which account it is for, a rising number, the key or none,
   whether changes are on, off or not possible, and whether "Recorded workouts" is on, if it knows. The
   Watch keeps it in its own private Keychain item. It is never given to the watch face, never logged,
   never shown.
3. **Asked for by itself.** The iPhone asks when it has a full key, a paired Watch with Ironroad on it,
   the switch on, and no Watch key *made with the full key it holds now*. Signing in, or going back to a
   setup code, therefore brings a new one without the Watch having to fail first. If the Watch has none,
   or the server refused it, the Watch asks the iPhone, which can answer from the background.
4. **Never stronger than what made it.** One made by a sign-in works only while that sign-in is open. One
   made with a shared key works only while that same shared key is in use; changing it ends the Watch's.
5. **A named list.** A route is shut to the Watch unless its own line says otherwise. A test holds the
   exact list and tries the Watch key on every other route.
6. **Honest refusals.** A good key on a shut route is told "not allowed" (403), which costs that one
   action and never asks for a new key. An ended key is told "unknown" (401): the Watch keeps what it has
   saved, goes on reading, and asks the iPhone for a new one. Neither means signed out.
7. **Its own limits.** 60 requests a minute; 10 history replays a minute and 60 a day; 2 plan refreshes a
   minute and 30 a day, because each one reads every page from Hevy. On top of the player's own allowance.
   *Mine: first guesses, like the iPhone's.*
8. **One way back for everyone.** A server setting, `WATCH_KEYS_ENABLED`, true unless set to false. Off means no new
   keys and "try later" (503) for existing ones, so Watches keep what they hold and nobody is told they
   are signed out.

### Set-up with no phone (stage 5)

Not built now. The key is shaped for it:

- Sign in with Apple on the Watch gives it a reading key, a notices key and a Watch key, all from one
  sign-in. It is never given the full key, so a player with only a Watch still cannot sell or delete.
- If an iPhone is already signed in for that player, the Watch is refused and told to open Ironroad there.
  Otherwise signing in on the Watch would sign the iPhone out.
- When the player later signs in on an iPhone, that sign-in replaces the Watch's and passes keys on as
  today.
- Two more routes open at that stage, and only for a sign-in the Watch made: signing out, and saying
  whether the visitor may ask for a run. While there is an iPhone, it owns both.
- Apple requires that an account can be closed where it was made. That needs its own confirmed step then.

### Lifts (stage 4)

**Replaced on 27 December 2026.** A lift goes to `POST /train/workouts`, and Ironroad keeps and scores it itself. Nothing
is written to Hevy. [Its own plan](../plans/2026-12-27-train-08-lift-from-the-watch.md) opened that one route to a Watch's
key on 28 December 2026 (`in-train-watch-save`): it may save a finished lift that ended in the last 30 days and lasted 24
hours at most, 10 a minute and 60 a day together with outings, and only while lifting is switched on for that player. It
may not change or delete one. A copied key could therefore add an invented lift, which the iPhone can delete. What this
said before:

The Watch sends the finished session to our server, which writes it into the player's Hevy and lets it
come back the ordinary way. The Hevy key stays on the server. The Watch never holds it.

## What this cannot do

- It cannot make Hevy's own Watch app send a session without the iPhone. By Hevy's own wording, sessions
  "save automatically when your watch reconnects to your phone".
- It cannot keep a rub, a box or a gear change for later. Those need signal. Only finished outings wait
  on the Watch.
- Energy still comes from the iPhone. After three days without a new reading, the player is paid the
  normal rate. The same is true of anyone who has not opened Ironroad on the iPhone for that long.

---

# For the builder

## Server

**Key.** `irw1_` + 32 random bytes, base64url. Store SHA-256 only. The type prints as redacted, like
`PersonalKey`. `ServerConfiguration` refuses any configured secret beginning `irw1_`, as it does `irk1_`.

**Migration `v92-watch-key`.** `CREATE TABLE`, never `ALTER … CHECK` (it passes on the Mac and crash-loops
the deployed server). The iPad work has v93 and v94.

```
watch_key(
  user_id TEXT PRIMARY KEY NOT NULL REFERENCES account(user_id),
  key_hash BLOB NOT NULL UNIQUE CHECK (typeof(key_hash)='blob' AND length(key_hash)=32),
  made_by BLOB NOT NULL CHECK (typeof(made_by)='blob' AND length(made_by)=32),
  sign_in_id TEXT REFERENCES sign_in(sign_in_id),   -- NULL: made with a shared key
  created_at DOUBLE NOT NULL,
  last_used_at DOUBLE)
```

`made_by` is the SHA-256 of the app-write key that asked. Add the table to `AccountTableManifest` and
redact both hashes wherever `access_key.key_hash` is redacted. `last_used_at` is written at most daily,
off the request, like `KeyUses`.

**Which key is this?** Decide by prefix, once: `irk1_` personal, `irw1_` Watch, anything else shared. A
Watch key is looked up only in `watch_key`. It never satisfies `.read`, `.notificationWrite`,
`.contentPublish`, `.operator`, nor `/health/report` or `/reconciliation` (which treat a missing sign-in
as the owner). An unset shared app-write key must still answer 503 to a shared header on these routes.

**Validity.** `sign_in_id` NULL: valid only while shared keys are on, `made_by` equals the fingerprint of
the shared app-write key configured now, and the account is open; otherwise 401. Set: the same join, end
and run-out rules as `signIn(fingerprint:scope:at:)`, and the same `SignInMode` treatment, except that mode
`off` answers 401, so that going back to a setup code repairs itself. `WATCH_KEYS_ENABLED=false`: 503 for any Watch
key, 404 from both `/watch/key` routes.

**Making.** In the same transaction as the write, check that the caller's sign-in is still open and the
account not closed; if not, change nothing and answer 401. A late request from an ended sign-in must not
replace the new one's key.

**Ending.** Delete the row on: `DELETE /watch/key`; a new key; the end, for any reason, of the sign-in it
names; every new sign-in by that player, for a row with NULL sign-in; `account-sign-out` for one player and
for `--all`, which reports how many it ended; account close. In `SQLiteSignInStore.end` the delete goes
after the late-sign-out guard and before the no-open-sign-in guard. `signOutEveryone` visits only open
sign-ins today, so it deletes every `watch_key` row itself. Do not rely on a player having one open
sign-in: the iPad work will allow one per kind of device.

**Routes.** `PlayerRoutes` methods gain `watch: WatchCost? = nil` (`.ordinary`, `.replay`, `.hevy`). Nil is
shut. With a value, a Watch key is accepted beside the route's one scope and counted as that. `Caller` says
whether it was a Watch key. The pinned route count goes 83 → 85.

Open to the Watch, exactly:

```
POST /drops/:workoutID/open            POST /bag/lamps/spend
PUT  /bag/worn/:slot                   PUT  /equipment/slots/:slot
POST /equipment-discoveries/:id/action POST /bag/drink
POST /activities/questions/:recordID/answer
POST /activities/health                POST /events/:eventID/complete
POST /diaries/outings                  POST /diaries/seen
POST /diaries/:diary/:tier/claim       POST /body-mass
PUT  /notification-preferences         POST /forecast/routines/refresh
POST /train/workouts                   (28 December 2026)
```

`.replay`: health, the question's answer, body mass, achievement outings, a finished lift. `.hevy`: routines refresh. The iPhone's own cost for
each route stays as it is.

`PUT /equipment/slots/:slot` is needed because the Barbell is worn and taken off only there. No body,
reply or status of any of these changes for the iPhone.

**Stricter for a Watch caller only**, all 400: an outing or achievement outing that ended more than 30 days
ago or lasted over 48 hours; a Health outing whose method is not `performanceDistance`, both as sent and as
the server itself scores it (`method_not_allowed`); a weight measured more than 24 hours ago; more than 5
achievement outings in one request (`too_many_outings`). *Added 27 December 2026 after review: the method as
sent is only a label, and every stored achievement outing is judged again on each one that follows.*

**Answers.** Live Watch key, shut route: 403 `key_not_allowed` (status alone on `.bare` routes). Unknown,
ended or wrong-mode-for-good: 401. Database fault: 503. Too many: 429 with `Retry-After`. The three
existing kinds of key keep 401 for the wrong scope; installed apps rely on it.

**Limits.** In `PlayerRequestLimiter`, separate counts for the Watch key (the numbers in point 7). A Watch
request must pass those and the player's own. The pinned test of which routes count as the iPhone's replays
does not change; a second one pins the Watch's.

**404 from `POST /watch/key`** means a server without this. The iPhone treats it as "no key yet" and tries
again at a later launch, silently.

## iPhone to Watch

A record of its own, not a field of the connection. The connection's rules are strict: the same number
with different content is refused, and any change returns the player to the launcher. So:

```
WatchGrant: Codable { schemaVersion = 1, scope: String, revision: Int64, watchKey: String?,
                      changes: "on" | "off" | "unavailable",   // anything else reads as unavailable
                      readsOutings: Bool? }                     // nil: not known, change nothing
```

**Carrying it**
- `Data` under `watchGrant` in the same context and message as the connection. An older Watch ignores it.
  The name `appWriteKey` stays impossible to send, and its boundary tests stay unchanged.
- It has its own parser. The connection's returns nothing for a whole message that lacks an Energy
  snapshot, and refuses an ordinary repeat. So decode the grant from the raw dictionary on every path
  (context, message, `receivedApplicationContext`, the sync reply, the grant reply), after the connection
  attempt and whatever that returned.
- `scope` is `ReadRequestIdentity.current(settings).scope`, which exists on both devices today and keeps
  its name through the sign-in work.
- The Watch takes a grant whose scope is its current account and whose revision is higher than the stored
  one. A missing grant means "nothing said".
- A new grant does not raise `configurationVersion`, reset Energy or restart reads.

**On the iPhone**
- Its own Keychain item, this device only, readable after first unlock: the grant, the fingerprint of the
  server address and app-write key that asked, the time of the last request, and an "ending owed" mark. If
  the fingerprint differs from the saved connection's, it has no Watch key and asks at once. After the
  server answers it compares the same two things before saving.
- `readsOutings` comes from the saved "Recorded workouts" document for that account, read directly.
  `CardioAwardStore.enabled` is false until the screens have started, and the Watch can wake the iPhone
  with no screen at all. If it cannot be read, leave it nil. Send a new grant whenever the switch changes.
- The handler for the Watch's message is installed in `App.init`, as `lampRelayHandler` is.
- Turning the switch off saves Off first, sends a grant with no key and `changes: "off"`, then sends
  DELETE, repeated at each launch until a 204. POST and DELETE go through one queue. If the switch moved
  while a POST was out, its answer is thrown away and DELETE follows. While off, nothing causes a POST.
  *Added 27 December 2026 after review:* the iPhone keeps the whole connection that made the living key, saved
  before the POST leaves. So the key can still be ended when the full key has gone from this iPhone, or when it
  has connected to another server, whose predecessor is then told at once. An ending is asked for again each
  time the app becomes active, also after a 404. One gap is left: a wrong full key at the same address, whose
  first POST gets no answer at all, takes the saved connection's place.
  *Added 27 December 2026, after the review with the sign-in work:* the same address no longer means the same
  player. Another player's key at this address is ended before one is made for the player now connected. If the
  server answers but will not end it, as while signing in or Watch keys are switched off, the new key is asked for
  all the same and the ending stays owed. If that ending comes later, the present key may have been the same
  player's and have ended too, so it is dropped and another asked for at once. The names cannot tell the two cases
  apart. An ending put off for an earlier connection does not keep "Turning off…" on the screen.
- The switch shows when a Watch is paired or a key exists. A Watch that is no longer paired ends the key
  the same way. Turning it on always makes a new key.
- No app-write key, or a server that answers 404: `changes: "unavailable"`.
  *Added 27 December 2026 after review:* the switch then says why instead of what it lets the Watch do: "To let
  your Watch make changes, reconnect with a full setup code in Settings → Connection.", for a player who signed
  out or whose sign-in the server ended "To let your Watch make changes, sign in again.", or for the 404
  "Ironroad's server doesn't offer this yet. This iPhone will ask again." The Watch does not ask for a key while
  it is told `unavailable`; the iPhone tells it as soon as there is one.

**When the Watch asks**
- A new one-entry message, `requestWatchGrant`, holding a small record: `"none"` or `"refused"`, and the
  revision the Watch holds (0 if none). An older iPhone answers `[:]`. The reply is the grant alone.
- If the Watch's revision is lower than the iPhone's, the iPhone resends what it has and does not ask the
  server. If equal or higher and refused, it asks for a new key, unless it did in the last minute.
  `revision` = max(last + 1, now in milliseconds, the Watch's + 1). Two Watches worn in turn then share one
  key, and a clock set wrong mends itself.
- The Watch asks at most once a minute and once per activation, and only for "none" or a 401.

## Watch

- `watchWriteConfiguration: (url, key)?` is nil unless the stored grant's `scope` equals the current one,
  checked each time it is read and again when an answer arrives. It never falls back to another key. The
  same test guards `readsOutings`.
- Its own Keychain item in the private `.watch` group, never the complication's. An item that cannot be
  read because the Watch has not been unlocked since a restart is "try later", not "no key" and not
  another account.
- Requests go through one small type offering only the listed actions. It builds the shared clients with a
  `transport:` closure that records the URL error or the HTTP status, and chooses the outcome from that
  record, because both clients fold every network error into one case and 401 with 403. Add no case to
  `SkillsAPIError`: the iPhone switches over it exhaustively.

## Documents and comments to correct

A dated note beside each line in the table above; `ServerConfiguration.swift` and `WebhookRouter.swift`
comments that say writes are iPhone-only; `ConnectionSettings.watchApplicationContext`'s comment;
`Apps/README.md`; `HANDOVER.md` ("What the Watch may do"); the runbook's two credential lists;
`docs/operations/push-notifications.md`; the privacy audit's "The Watch gets every key but the one that
changes the game"; the runbook's restore step 6, which says signing everyone out can be skipped while
sign-in is off (it now ends Watch keys too). `sh-watch-opens-boxes` and the key half of `sh-watch-progression-items` fold into
`sh-watch-first`.

## Proof

- Every player route tried with a live Watch key: the eighteen (28 December 2026; signing out is the last, for a Watch's own sign-in) pass the check, every other answers 403,
  both report routes and the public ones behave as with no key.
- An ended, replaced, wrong or half key: 401 everywhere. A store fault, or `WATCH_KEYS_ENABLED=false`: 503.
- Made with a shared key: works, stops when that key changes or shared keys go. Made by a sign-in: stops
  when it ends, runs out, is replaced or the account closes. Sign-out ends one with no sign-in open. A late
  sign-out of a replaced sign-in leaves the current key working. `--all` ends both kinds.
- A POST from sign-in A that lands after B's key was made leaves B's working.
- A Watch key cannot make or end a Watch key.
- Each stricter bound, with the same body still accepted from the iPhone.
- The table's row never holds the key's text, nor does any log line, description or dump.
- Hand-over: no grant, a first one, a newer, an older, another account's, one switched off, one beside an
  unchanged connection, a grant-only reply, one asked for with no screen, `readsOutings` nil leaving kept
  outings alone; the connection moving to another player with no new grant sends nothing.
- Switch off with no signal, off during a POST, "refused" while off, unpaired while on.
- Shared key to sign-in, sign-in to sign-in and back to a setup code, with the Watch never failing first.
