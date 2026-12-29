# Your former self — a boss built from your own record

**Date:** 2026-10-03. **Status:** idea, approved in principle by Ollie on 3 October 2026
("I like your idea about a boss that is your own traveller from 90 days ago. I think that's
really strong. Let's save that."). No design decisions are taken here. Built on 28 December 2026: the
answers to the questions below are in `docs/superpowers/specs/2026-12-28-former-self-design.md`.
**Roadmap:** `fi-former-self`, which depends on `fi-e2e` (a full fight on the phone) and
`fi-bosses` (boss encounters), and feeds the living-world gate.
**Source:** the 3 October design review,
`/Users/olliepage/vault-agents/ironroad/2026-10-03-design-review-and-options.md`.

## The idea

Somewhere on the road waits a boss that is your own traveller as you were 90 days ago. It has
the levels, equipped gear, hit points and prayers you had on that date. It fights with your
weapon's attacks as they were then. Beating it is proof of progress drawn entirely from your own
record: the stronger you have become since, the easier it falls.

It fits Ironroad's settled rules without strain:

- **Training is the only source of XP.** The fight pays spoils like any other fight and never
  writes XP.
- **No screen names a training action.** The boss states facts about itself ("Your traveller,
  90 days ago — Chest 54, Quads 51"). The player draws the inference.
- **Fights read the smoothed record of months, never a session.** The boss is built from the
  same stored history the projection already replays, frozen at a date, so it reads no single
  workout, day or Energy balance.
- **Delight is unannounced.** It can appear without warning, and the compendium may explain it
  afterwards (decision 34).

## Questions to settle before designing it

1. **When you are weaker than 90 days ago.** After a layoff, the former self may beat you. One
   reading makes that the point: the welcome back is proving you can catch up with yourself, and
   muscle memory pays double on the way back. The other reading keeps it out of a player's path
   while they are below their old self, so the game never rubs in a layoff. The rest-is-designed-in
   commitment leans towards the second.

   **Answered by Ollie, 28 December 2026: the first.** "If you're weaker than you were 90 days ago, then you
   should be shown that, and you should be shown that your weaker version of yourself dominates you. And that's
   life, kid." Claude had built the second, and Ollie turned it down: "this whole soft parenting thing where you
   win participation trophies and you can never lose is just so pathetic." Of the ending, just after midnight:
   "your ghost can beat you and thrash you. And it can celebrate at the end and cheer and make you feel motivated
   to do better next time. By losing, there is tremendous lessons to learn by not always winning all the time and
   by actually falling over and getting up again."
2. **The window.** Ninety days is long enough for visible change in most skills and short enough
   that the player remembers that self. A fixed window, or one that steps out (90 days, a year,
   your first week) as the player ages in the game, are both open.
3. **How often.** Once per region, once per season, or as a rare encounter on any leg.
4. **Its look.** It wears the gear you wore then, which shows equipment progression on the map
   without a menu. It needs the traveller drawn once in the fight treatment; it does not need its
   own creature art.
5. **The reward.** A cosmetic or a collection-log entry that records the margin ("beaten by 41
   total levels") suits it better than a power reward.
6. **New players.** A player with fewer than 90 days of history has no former self yet; the boss
   should simply not exist for them rather than face them with a level-1 copy.

## Dependencies

It needs the rest-day game reachable on a release build: walking, fights and at least one boss
(`fi-e2e`, `fi-bosses`). It needs a dated snapshot of levels, gear and body mass. The replayable
XP ledger and the 7-day body-mass average (decision 35) already make the levels and the body mass
possible. Worn gear is overwritten in place, so the server keeps a row for every change to it from
migration v83 on (`fi-worn-gear-record`). Nothing earlier can be recovered, so the first former
self that can wear the right gear comes 90 days after that release: v83 ran on 23 December 2026
(Server v38), so not before 23 March 2027.
