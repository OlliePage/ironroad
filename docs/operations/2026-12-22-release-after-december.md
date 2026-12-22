# The release after December: what it holds, and what is still switched off

It is on [#426](https://github.com/OlliePage/ironroad/pull/426), in everything after `a2e58c49`.
Nothing here has been deployed. It goes out after the
[December release](2026-12-22-joint-release.md) is live on the server and on TestFlight, and Ollie
gives the go-ahead for it separately. Each piece adds its line below in the change that joins it.

## What is new for the server

| Change | Migration | Setting |
|---|---|---|
| The release checks have a key of their own, and one call answers them (`GET /operator/summary`) | none | `OPERATOR_API_KEY`, a secret, not set. Make it once, before the deploy, with section 4 of the [runbook](production-runbook.md) |
| Every player's route asks in one place who is calling. There is one player, so nothing changes for them | none | none |

## Order

1. The December release is live, and its checks have passed.
2. Merge, then follow sections 1 to 5 of the runbook on the merged commit. Stage
   `OPERATOR_API_KEY` in section 4: the live checks in section 5 use it.
3. Deploy the server before uploading the app, as in December.
4. Once the comeback bonus or mixing has been on, a server older than December's is no way back:
   when it works XP out afresh, it takes the extra off again. Turn the switch off instead, which
   changes nothing already paid.

## Built and switched off

The server half of each is built. The last column is what still keeps it from players.

| What players get | Switch | Before it goes on |
|---|---|---|
| Double XP for the first session after a week or more away | `IRONROAD_COMEBACK_BONUS`, in `fly.toml` | Screens that name the bonus, on the iPhone and the Watch (`pr-comeback-neglect`) |
| Whey and creatine drops, mixing them, and drinking a creatine shake | `IRONROAD_ITEM_MIXING` | A Drink button on the phone (`it-potions`), and the ingredients' places in the item log (`it-self-serve-catalogue`) |
| Surprise weekends that pay extra XP | `IRONROAD_BONUS_WEEKENDS`, in `fly.toml` | The December app on both devices, and Ollie's word |
| An email when the server stops | `HEALTH_HEARTBEAT_URL`, a secret | A free account at a heartbeat service (runbook, section 9) |
| Extra XP for skills that have fallen behind, and XP for custom exercises | scoring version 8, which has no switch yet | The cap on one set far past your best, which also adds the switch (`pr-hold-jump`) |
| Two more visitors, the Quarryman and the Ironbelly | `LIFTING_VISITORS_ENABLED` | Their final names and paintings, which Ollie approves (`it-random-events-ui`) |
| The world, its fights and its shop | hidden by the app outside test builds | The journey screen, drawn creatures and a second region (`go-game-loop`) |
