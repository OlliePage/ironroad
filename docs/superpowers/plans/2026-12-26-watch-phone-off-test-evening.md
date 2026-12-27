# The phone-off test evening

For Ollie, with your own Watch. About an hour, most of it walking. Both parts need build 3611 or later on the
iPhone and the Watch; it has been on TestFlight since 27 December 2026.

Goes with [the first release](../specs/2026-12-26-watch-first-release-design.md). Roadmap node:
`sh-watch-first`.

Nothing here has ever been recorded as done. In September and again on 24 September we wrote down that the
Watch had not been tried with the iPhone off, and it still has not.

## Before you start

- Charge both. Update both apps from TestFlight and open Ironroad once on each.
- **Leave at least one loot box unopened. Keep two lamps, and one piece of gear you are not wearing.** Step 10
  needs them; a short walk may not bring a box.
- On the Watch, Ironroad Settings, Alerts must say Allowed and Registered. With the iPhone still on, ask me for
  one test notice and check it arrives.
- Note four things: which Watch it is and its size; its watchOS version (Settings, General, About); whether
  it has its own mobile plan; the Ironroad build number on the Watch (Settings, What's new).
- **"iPhone off" means switched off**, not Aeroplane Mode and not left in another room. A sleeping iPhone
  nearby still helps the Watch.
- For "Wi-Fi", stay at home. For "mobile signal", turn Wi-Fi off on the Watch in Settings, not in Control
  Centre. No mobile plan? Skip those rows. It is still worth doing the rest.

Write down the time for each step. A photo of the Watch is enough for a result.

## Part 1: the connection (20 minutes, plus one lifting session)

| # | Do this | Write down | Why it matters |
|---|---|---|---|
| 1 | iPhone off, on Wi-Fi. On the Watch open Ironroad Settings and tap Refresh server status | It passes only if it says the last read succeeded **and the time is now**. Then look at the foot of Skills and of Inventory: is that time now too? | The Watch shows its last saved copy even with no connection, so "it loaded" proves nothing. If this fails, nothing else in this design works away from home, and I look at that first |
| 2 | The same on mobile signal | The same | Tells us whether "out on a run" really works |
| 3 | iPhone off, on Wi-Fi, Watch on your wrist. Ask me to send one test notice | Did it arrive within 5 minutes? | Apple's own pages disagree about this. If it does not, the Watch must never rely on a notice |
| 4 | The same on mobile signal | The same | The same |
| 5 | Turn Wi-Fi back on first. iPhone off. Log a one-set session in Hevy on the Watch and finish it. Wait 10 minutes. Look at hevy.com on a computer | Is it there? | Hevy says it waits for the iPhone. If it does not, lifts are much closer than we think |
| 6 | Turn the iPhone on. Do not unlock it for 2 minutes. Then unlock it. Then open Hevy | At which moment did the session appear? | Decides what the Watch should say while a lift is on its way |

## Part 2: playing (40 minutes)

Open Ironroad on the iPhone once first, so it can pass the Watch its key. On the iPhone, turn on "Recorded
workouts" in Settings if it is off. **Then switch the iPhone off.** Watch on Wi-Fi. No mobile plan? End each
walk at your own front door, once the Watch is back on Wi-Fi.

| # | Do this | What should happen | If it does not |
|---|---|---|---|
| 7 | On the Watch, tap the Apple Health button at the top of History | Either Apple's page appears, or the button simply turns on. Both are good: Apple says the Watch may inherit the iPhone's answer. Write down which | If step 9 then finds nothing, turn the iPhone on, tap again and repeat step 9 |
| 8 | Outdoor walk in Apple's Workout app, 5 minutes. Pause it by hand once for 30 seconds | Nothing yet | |
| 9 | End it. Open Ironroad straight away | The walk appears with its XP | Note how many seconds. If it needs a second opening, tell me |
| 10 | Open its box, or the one you saved. Wear something. Take it off. Rub a lamp | Each finishes on the Watch | Note the exact words on screen |
| 11 | Turn off Wi-Fi and mobile on the Watch. Walk another 5 minutes. Open Ironroad | "Kept on this Watch until there is signal", at the top of History | The most important failure of the evening. Photograph it |
| 12 | Turn signal back on. Open Ironroad | The kept walk goes, and its XP appears | The same |
| 13 | A 5-minute outdoor ride, if you can | As step 9 | Tells us rides match too |
| 14 | Switch the iPhone on and unlock it. Open Apple's Fitness app and **wait until every walk from tonight is listed there**. Then open Ironroad and tell me. I check that the server has had the iPhone's copy of each. Only then look | Each walk is in the Log once, with the same XP. An achievement may tick now; that is right | Tell me at once. Do not delete anything |
| 15 | iPhone Settings: turn off "Watch can make changes". Try to rub a lamp on the Watch | "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone." Progress still shows | |
| 16 | Turn it on again. Open Ironroad on the Watch | Rubbing works again | |

The server writes a line each time it recognises an outing it already has, and says how: the same ID and
figures, the same ID with other figures, or only the same times. That is how step 14 is proved, and how we
learn whether Apple keeps the ID.

## What each answer changes

| If | Then |
|---|---|
| 1 fails | Stop, and tell me. The Watch cannot play away from home until I have found out why |
| 1 passes and 2 fails | I say "on Wi-Fi" wherever the Watch promises anything, until it is fixed |
| 3 or 4 fails | Nothing to change in this release: it already re-reads whenever it opens. One notice per workout becomes more important |
| 5 shows the session without the iPhone | Say so in the app, and look again at whether we need our own lifting screen |
| 9 takes over a minute | Say on the Watch how long it can take |
| 10 fails | I fix the action that failed and you repeat only that one |
| 11 or 12 fails | Leave the iPhone's Ironroad to send your runs until it is fixed. A lost run is the one thing this must never do |
| 14 adds anything | Turn off "Watch can make changes". I correct the double payment with you |

## What only this evening can tell us

A simulator has no real Health store, no mobile signal and no Hevy. The tests in the code cover everything
else. The release went out before this evening, on Ollie's word. Until steps 1, 9, 10, 11, 12 and 14 pass, the
roadmap card says that nobody has tried it on a real Watch.

## The Watch's key, read from copies of the live data

| Read | Key made | Last used | Meaning |
|---|---|---|---|
| 27 December 2026, copy taken 18:09 UTC | 15:00:56 UTC the same day | Never | The iPhone has asked for the key. Nothing from the Watch has used it in the three hours since. Read again at the next release |
