# Opening a loot box on the Watch: design

Status: being built on `claude/watch-opens-boxes`. The choices are Claude's, not approved by Ollie, and
can be overruled (T12 in [the list](../../product/2026-12-22-decisions-made-for-ollie.md)).
Date: 24 December 2026. Roadmap node: `sh-watch-opens-boxes`.

## Why

The accepted direction for loot says "open/equip on either device"
([10 September](../../product/2026-09-10-equipment-led-progression-and-loot.md)). Today the Watch tells
you that a loot box is waiting and then sends you to the iPhone. The lamp ritual (3 October) built the
way round that and left this out: "Opening reward caskets from the Watch, though the relay is built so
it can carry that later."

## What the player sees

1. A workout's result on the Watch shows the shut box, and its main button says "Open loot" or "Open
   casket" until it has been opened. This holds for every result with a box, also one led by a new
   level, as on the iPhone.
2. The button leads to a page with the shut chest and nothing else. A tester could not find the
   iPhone's chest at the bottom of a long result (4 October), so there it got a page of its own. The
   Watch's result is just as long.
3. One tap opens it. The page then lists what was in it, marks a first find NEW, and offers "View
   inventory". Everyday items are listed without the chest, as on the iPhone.
4. Going back shows the result with its box open.

If it does not open, the chest stays shut, the page says why, and another tap tries again:

| What happened | What the page says |
|---|---|
| The iPhone is out of reach. Nothing was sent. | Bring your iPhone closer, then tap again. |
| Iron Road on the iPhone was not ready. | Open Iron Road on your iPhone, then tap again. |
| The iPhone has moved to another account. | Your iPhone's account changed. Tap again. |
| The iPhone may only read. | To open loot, reconnect your iPhone with a full setup code in Settings → Connection. |
| The workout's Energy result is not final. | This loot isn't ready yet. Try again in a moment. |
| The workout is gone. | This loot is no longer on the server, so it can't be opened. |
| The server refused the iPhone's key. | The server rejected the access key. Check it in Settings on your iPhone. |
| The answer was lost. | No answer yet. Tap to check. |

## How it works

- **The Watch asks the iPhone and the iPhone asks the server.** The app write key never leaves the
  iPhone (2 September, and decision 3 of the lamp ritual). The message names the box and the account,
  and nothing else. The iPhone refuses it for any account but its own.
- **Only while the iPhone is in reach.** Nothing is queued (the lamp's decision 11).
- **No request is remembered.** `POST /drops/{id}/open` credits a box once and answers a repeat with the
  same items, so trying again after a lost answer is safe. A lamp needs an operation id because two rubs
  are two spends; a box is opened once whoever asks.
- **After every try the Watch reads the list of boxes again** with its own read key. If the box did open
  and only the answer was lost, the page shows it open without another tap.
- **One opening sequence.** The page drives `SealedRewardOpening`, which the iPhone's result, inventory
  and Log already share: one request at a time, nothing shown once the account has changed, and a
  celebration only for an opening the server has just made while the player is still looking.
- **The iPhone stays still.** It plays no haptic for the Watch's tap. Its Log, inventory, clue scroll
  and item log show the box open.
- **Haptics on the Watch** follow the three sizes of the celebration design: a click for everyday items,
  the success tap for a chest.
- **Pictures.** The iPhone's own shut and lit caskets, in Watch-sized copies, as the lamp page did.

## Other ways considered

- **A key of the Watch's own**, which the September plan asked for. It would open boxes with the iPhone
  at home. It needs a new kind of key on the server, a way to hand it over and to take it back, and the
  lamp ritual has since ruled out "a Watch key of any kind".
- **Opening the box on the result page itself.** Less to build. It puts the moment at the end of a long
  page, which is where the iPhone's tester missed it.

## Left out

- Putting gear on from the Watch, and a key of the Watch's own: `sh-watch-progression-items`.
- Opening a casket from the Watch's inventory. Its square cannot tell a waiting casket from a clue
  scroll that is still open.
- Opening with the iPhone out of reach.

## How it is proven

- Package: the messages and the replies, with a damaged or foreign one refused, and every sentence.
- iPhone: one request for one tap, none for another account or without the write key, the same items for
  a repeat, and an answer for another box never passed on as opened.
- Watch: the page through each outcome in the table, and a tap test that opens a box and finds its
  items on the result afterwards.
- Not provable here: two real devices. Before the card is called live, someone opens a box on a real
  Watch.
