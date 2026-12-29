# Your former self: how it was built

**Date:** 2026-12-28, changed on the 29th on Ollie's word. **Status:** built on `claude/fi-former-self-boss`, behind the
closed world. The idea is Ollie's (`docs/product/2026-10-03-former-self-boss.md`, 3 October 2026), and so is the answer to
its first question. The other answers below are Claude's, and Ollie may overrule any of them.
**Roadmap:** `fi-former-self`. The drawing is `fi-former-self-art`.

## What a player gets

Near the end of a region's road, with no announcement, the traveller you were 90 days ago is standing there. It has
the hit points, accuracy, defence and armour of that day and swings the weapon you carried. The card says "As you were
90 days ago" and "Total level 553 then, 512 now. You are 41 down."

- **It wins:** it turns to you and cheers, over "Beaten by who you were" and, large, "41 total levels down." You lose
  what you would lose to any boss and wake at the campfire. Then the page says where it stands: "It stands on the road
  again, on the way to The Causeway."
- **You win:** "Outgrown. Beaten by 41 total levels." That margin is the reward. Won while still the weaker, it says
  "Won. 41 total levels down."
- **You walk on:** the bestiary writes "Walked past", with the margin and the date, and it is there again.

The bestiary leads with the score, "You 2, who you were 3.", and keeps every meeting under it.

## The open questions, answered

| Question | Answer | Whose | To change it |
|---|---|---|---|
| Weaker than 90 days ago? | It is there all the same, at full strength, and it says so. | **Ollie**, 28 December: "If you're weaker than you were 90 days ago, then you should be shown that" | |
| How far back? | Always 90 days. | Ollie, 3 October | `FormerSelf.daysBack` |
| How often? | Once a region, until it is beaten there. It waits on the last leg before the boss that does not end at a den. One that won, or was walked past or got away from, stands on the very next leg that can hold it, in the next region too. | Claude | `Journey.Constants.formerSelfLeg` |
| What does it give? | The margin. No loot and no XP. | Claude, from the idea's own words | `FormerSelf.species` holds an empty drop table |
| New players? | Nobody is there until something recorded is 90 days old. | The idea | |
| Its look? | The player's own traveller, in the body, armour and weapon of that day, turned to face them. Same light, same colours: nothing marks it as a ghost or a friend. | Claude, 29 December 2026 (`fi-former-self-art`) | A fight that was opened before the looks were kept shows the plain silhouette |
| Beaten, or the winner? | Beaten, it goes to its knees and to the ground, and lies there. When it wins it comes and stands over the player, and raises its weapon with every cheer. | Claude, 29 December 2026, after Ollie's "no soft landings" | As above |
| Its face? | In shadow, with the kit showing, until the traveller's body has one. The stand-in body has a blank head, which nobody sees from behind and everybody would see from the front. | Claude, 29 December 2026 | A body with a painted skin (`TravellerWardrobe.hasFace`) is drawn in full light by itself |

**The first one can be met on 24 March 2027.** The server has kept what each player wears since 23 December 2026. A
former self from before then would have to wear a guess, so there is none.

## How it fights: everything it had

- A player attacks as often as Stamina allows, and an enemy once a turn. So each of its blows is all the attacks its
  Stamina pays for in that turn, made as one, with whichever attack does most for the Stamina.
- It opens with its whole pool, as a player can, and that blow is told: "It draws breath the way you do." After that it
  strikes with what comes back each turn.
- No damage type is worth more or less against it.
- It does not block, eat or pray. No enemy can, and teaching them would be a new version of the fight rules. The idea
  lists its prayers, so this is a difference from it.

**Why it changed.** The first version spent far less than it had: it left out the pool it began with, and two blows in
three used the weaker attack. On paper a player 3 levels lower in every skill still beat it 99 times in 100. Now two
exact equals are an even fight, and levels decide it. The same trials, in the same weapon and armour, at level 40:

| Against it, in every skill | Wins in 100, spending everything on attacks |
|---|---:|
| 3 levels lower (45 total levels) | 30 |
| The same | 53 |
| 3 levels higher | 68 |
| 6 levels higher | 80 |

These came from a model of the rules, not from the game. `FormerSelfTests.fullStrength` asks the game itself, with 41
total levels either way. The better gear and the food in the bag are the player's own to bring.

## Where it lives

- `SQLiteJourneyStore.formerSelf` works it out from the history, the worn gear record and the latest walk. Everything
  is judged as of that walk, so the walk's answer, a read after a lost answer, the card and the fight all tell of the
  same one.
- The fight keeps its own copy in `FightInput.formerSelf`, so a replay never goes back to the history. The field holds
  no date (invariant 22) and is absent from every other fight, whose fingerprints do not move.
- The same copy keeps what it looks like: `armour`, by slot, and `levels`, by skill. The fight reads neither. Both are
  optional and need no migration. `FormerSelfFigure` draws them, in a fight, on the card before it and over a loss.
- One walked past is written as the next walk sets off: a `fight` row already closed, with `walked_past` as its reason.
  It is no fight fought, no death and no kill.
- It reaches the phone as a wild encounter does, in `wildSpeciesID`, and takes the place of that leg's own roll.
- There is no migration, no new route and no new switch.
- Whoever wins has the party a race against a ghost ends with (`GhostParty`): its fanfare, its crowd and its confetti,
  for as long as the page is open. The further apart you stood, the bigger it is, and all of it from three levels a
  skill (`FormerSelf.joy`). The sound follows the Sounds switch in Settings.
