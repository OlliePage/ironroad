# A free visit from your rival

31 December 2026

[Encounter studies](https://chatgpt.com/space/page_738c30f2922c8191a489144e69c71e60) · [Existing visitors](2026-09-14-random-events.md) · [Integration](../operations/2026-12-31-rook-unified.md)

## Who can receive a visit

Fly sets `ROOK_VISITS_ENABLED=true`. The server passes this to the scoring rules and the event store. Health and lifting retain their separate gates. A capable iPhone or iPad registers through the signed visitor capability route before the first draw. Registration uses the existing per-account visitor capability table.

The phone, iPad and Watch ask for the new format with `X-Ironroad-Rook-Visits: 1`. For older devices both board reads and capability answers exclude all rival IDs from active, completed, departed and historical entries. Older servers omit the prompt to register. A pause stops visits and scoring. A lamp already won remains available on compatible devices.

To stop visits after the first arrival, turn off `ROOK_VISITS_ENABLED` on this server and keep the compatible reader. A binary from before this change cannot decode saved rival visits. For a wider rollback, carry the reader forward into the recovery image and rehearse on a copy that includes a rival visit. Preserve awards and all other visits.

## What to try on a practice account

Name the private rival in Friends. Paused, deferred or absent rivals get no tickets. Each arrival counts towards the same London week as practice. The normal chance, five-day gap, single slot and fourteen-day deadline stay. Each eligible ordinary visitor gets one ticket and the rival gets two. After two consecutive rival visits an ordinary visitor takes the next turn if possible. The smith keeps his own check. A weekly player can try the challenge in one sitting the following week.

- **First to the arch.** Repeat a measured Health walk, run or ride. Cover the distance in less time in the same activity. The target uses whole metres and seconds. The player's ghost is unchanged. Derived minutes alone cannot prove a race.
- **Elbows down.** A familiar weighted lift supplies three working sets. Both sides use the same scoring reference and neutral bonuses. The first three normal sets on that lift in one sitting count. Ties score nothing. Two marks win. A new sitting starts afresh. The phone and iPad can reveal the rival's roll during a rest. The saved effort decides the score.
- **The last word.** A real three-set result supplies the story and the original marks. Reply on iPhone or iPad before starting. A rematch asks for one more XP than the rival. A stretch also requires 105% of the original baseline, rounded up. The lamp rises one grade, up to Radiant. Repeating the reply reads the saved choice. A conflicting reply cannot change it.

The Watch shows terms, result and farewell. The casket opens on the phone or iPad. The visitor grants one lamp from the ordinary 60/27/10/3 draw. No stake, pet roll, season XP or Kinetics transfer belongs to a visit. A late submission after expiry cannot win a rival prize. Other visitors keep their existing late proof rules.

## Permanent keepsakes

A visitor victory can give a keepsake alongside the lamp. These belong to one player. They never take a bag or equipment slot and cannot be sold or staked. Their effects work automatically. Open Collections → Visitors to see the pictures and benefits. See the [paintings and source files](../art/2026-12-31-rook-keepsakes.md).

| Keepsake | When it arrives | What it does |
| --- | --- | --- |
| The Plum Knot | First visitor win | Adds 5% of the settled workout XP on subsequent verified wins against the rival. A draw or loss pays nothing. |
| The Missing Page | Second visitor win | Opens the private scorebook under Friends → rival → Season. See the win rate, match history, best match XP, nearest defeats and targets. |
| The Last Laugh | A 15% chance on wins three and four, guaranteed by the fifth | Each new rival visit has a separate 5% chance to offer a lamp one grade higher. Radiant is the limit. |

The lamp is fixed on arrival. An inn stretch can raise it once more within the same limit. Accepting a stretch again, opening another device and resending a workout never roll again.

Only visitor wins progress the collection. A saved visit, accepted practice workout, gear or Kinetics match or verified rival row can count towards the book and the Knot. The server checks the player, workout and match evidence. Local previews and unverified races give no credit. Practice requires both the original server turns and the accepted slots in the finished workout. A declined invitation gives nothing.

The Knot pays a separate grant once the match and workout have settled. It cannot decide its own match, change the stake or increase the workout’s season points. A repeated submission cannot pay twice. The book compares time and XP separately. A completed row with only a verdict shows that verdict. A new attempt must qualify for its own result, even if an earlier attempt is still on the board.

## Release and older saves

Apply the server first. Rehearse migration v129-rook-keepsakes on a protected copy after v128-rook-positive-ev. Verify an existing visitor lamp, a duplicate submission and a second account before release. Rehearse restoring the previous image with its matching snapshot before allowing new writes. Preserve the visit reader during recovery.

The migration counts past victories with a completed visit and matching lamp receipt. It also imports saved Kinetics results and verified rowing outcomes. Past lamps and XP stay as awarded. Earlier local attempts and matches without surviving evidence stay absent. Older clients can omit practice slots. Older servers omit the optional collection in the rival profile.
