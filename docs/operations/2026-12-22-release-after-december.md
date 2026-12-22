# The release after December: what it holds, and what is still switched off

It is on two branches: [#426](https://github.com/OlliePage/ironroad/pull/426), in everything after
`a2e58c49`, and [#428](https://github.com/OlliePage/ironroad/pull/428), which has the lifting outfits
and switches bonus weekends on. The two are joined before release, and #428 says how. This page lists
#426's half; #428 lists its own.
Nothing here has been deployed. It goes out after the
[December release](2026-12-22-joint-release.md) is live on the server and on TestFlight, and Ollie
gives the go-ahead for it separately. Each piece adds its line below in the change that joins it.

## What is new for the server

| Change | Migration | Setting |
|---|---|---|
| The release checks have a key of their own, and one call answers them (`GET /operator/summary`) | none | `OPERATOR_API_KEY`, a secret, not set. Make it once, before the deploy, with section 4 of the [runbook](production-runbook.md) |
| Every player's route asks in one place who is calling. There is one player, so nothing changes for them | none | none |
| Two diaries, Cycling and Prayer. Rides count, and mindful time is read from Prayer awards already held | none | none; players see neither diary until the list is published |
| In every diary, minutes and hours round down, and one judging pass sends one notice at most | none | none; from the deploy |
| The seven Elite diary rewards have simpler names. Rewards already claimed still count | none | none |
| A new item takes rows and a picture, no Swift. The four Armoury weapons gain descriptions | none; the content file goes to version 4 | none |
| Fight rules v6: five prayers played as cards. A phone that has not updated keeps today's five, and fights are hidden from players | none | none. A server put back closes a v6 fight left open, without a death |
| Every player has an account, starting with the owner's, and keys of a player's own that nothing hands out yet. `list-users` shows only players with an account, and `grant-item` refuses any other id | `v86-accounts`, `v90-sign-in-keys` | `IRONROAD_SIGN_IN`, off; `IRONROAD_SHARED_KEYS`, on. `READ_API_KEY` must be set on the first start: the owner's account is made from it |
| A doubled session says why, on the phone, the Watch, the receipt and the plan | none | `IRONROAD_COMEBACK_BONUS`, still off |
| A creatine shake can be drunk from the phone's bag, and the Log names it | none | `IRONROAD_ITEM_MIXING`, still off |
| Scoring version 8 gains the cap on one set far past your best, and the skill page says when a muscle is catching up | none | `IRONROAD_SCORING_VERSION`, 7 in `fly.toml` |

## Order

1. The December release is live, and its checks have passed.
2. Merge, then follow sections 1 to 5 of the runbook on the merged commit. Stage
   `OPERATOR_API_KEY` in section 4: the live checks in section 5 use it.
3. Deploy the server before uploading the app, as in December. This time it also decides whether
   bike rides count: an older server refuses each ride the new app sends, and the phone never sends
   a refused ride again. So once this app build is out, December's server is no way back, whatever
   the rehearsal says.
4. Once the comeback bonus or mixing has been on, a server older than December's is no way back:
   when it works XP out afresh, it takes the extra off again. Turn the switch off instead, which
   changes nothing already paid.
5. Publish the new diaries last. Open Achievements once on the new app, so that past rides are sent
   first. Then run `python3 tools/content/content.py publish`, test server first
   ([the order, and how to take the diaries away again](content.md#the-cycling-and-prayer-diaries-rollout-order)).
   Add this line to What's new that day: "Two new diaries, Cycling and Prayer, each with a lamp for
   every tier you finish."
6. Lines for this release sit in `Apps/Shared/releases.json` under 22 December, the day they were
   written. Move them to an entry for the day it goes out, so that players who already have December's
   notes see them as new: the simpler reward names, and the mobility goal that read as met.

## Built and switched off

The server half of each is built. The last column is what still keeps it from players.

| What players get | Switch | Before it goes on |
|---|---|---|
| Double XP for the first session after a week or more away | `IRONROAD_COMEBACK_BONUS`, in `fly.toml` | This release on the server, the iPhone and the Watch, which gives the reason for the double; and the economy measured with every bonus on (`qa-economy-balance`). [The steps](comeback-bonus.md) |
| Whey and creatine drops, mixing them, and drinking a creatine shake | `IRONROAD_ITEM_MIXING` | This release on the server and the iPhone, which gains the Drink button; and the economy measured with every bonus on (`qa-economy-balance`) |
| An email when the server stops | `HEALTH_HEARTBEAT_URL`, a secret | A free account at a heartbeat service (runbook, section 9) |
| Extra XP for skills that have fallen behind, XP for custom exercises, and a cap on one set far past your best | `IRONROAD_SCORING_VERSION`, in `fly.toml`: 7 now, 8 to switch it on | This release live on the server, December's app build or a later one on the iPhone, and the economy measured with every bonus on (`qa-economy-balance`). The way back is 7 on the same server, never December's, whose version 8 has no cap |
| Two more visitors, the Quarryman and the Ironbelly | `LIFTING_VISITORS_ENABLED` | Their final names and paintings, which Ollie approves (`it-random-events-ui`) |
| The world, its fights and its shop | hidden by the app outside test builds | The journey screen, drawn creatures and a second region (`go-game-loop`) |
