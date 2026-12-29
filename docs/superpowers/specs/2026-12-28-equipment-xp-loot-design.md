# Gear and finds for Prayer and Endurance, and the new pet rule

Roadmap node `in-equipment-xp-loot`, branch `claude/in-equipment-xp-loot`. The
lifting half is the [gear engine](2026-12-22-gear-engine-design.md). This page
says what Ollie has settled, what is built from it, which calls were Claude's,
and what waits for an answer.

## What is settled

| What | Where |
|---|---|
| Reaching level 99 does not force a pet; owned pets stay; new odds get a versioned rule | [EP2](../../product/2026-09-10-equipment-led-progression-and-loot.md) |
| Every completed workout rolls for loot, runs included | EP3, EP12 |
| Gear asks for a best-ever level, checked when it is put on and when it counts | EP5, EP13 |
| Prayer may gate armour. Prayer and Endurance gear drops only from that skill's own kind of workout. Capes are awarded at 99, not found | [24 September 2026](../../product/2026-09-24-owner-answers.md) |
| The Armoury's names, requirements, defence and XP numbers are the starting values | [14 October 2026](../../../design/items/approved/armoury-v1/balance-draft/README.md) (3.5b) |
| The pictures | AD-032, AD-035 |
| New work ships switched on | EP16 |

## The pet rule

`SkillPetRules.v2`: a session that moves a skill from `a` to `b` XP finds its
pet with chance `1 − e^(−(b − a) / 13,034,431)`. The same XP has the same chance
at every level, 99 and beyond included, and nothing makes it certain.

| Level reached | Old rule | New rule |
|---|---|---|
| 70 | 5.7% | 5.5% |
| 80 | 15% | 14% |
| 90 | 41% | 34% |
| 99 | 100% | 63% |
| twice level 99's XP | 100% | 86% |

A pet is rolled once, as its session is recorded, and no replay rolls it again.
So nothing found is lost, no past session is judged again, and no migration is
needed. The one thing an existing player can see change is the "15% by now" on a
pet they have not found: it says what the new rule gives for the XP they have.

## The gear

22 approved pieces. A piece multiplies the base XP of its skill, before the level
bonus, in every later sitting or outing that skill earns from.

| Outfit | Skill it raises | Asks for | Pieces | All five |
|---|---|---|---|---|
| Abbey | Prayer | Prayer 1 to 10 | +3, +5, +3, +2, +1% | +18% |
| Still-Hour | Prayer | Prayer 45 to 55 | +8, +12, +10, +6, +6% | +57% |
| Fellrunner | Endurance | Endurance 15 to 25, Flexibility 10 to 15 | +3, +4, +3, +2, +4% | +21% |
| Tidewalker | Endurance | Endurance 50 to 60, Flexibility 50 to 55 | +8, +12, +10, +6, +8% | +60% |

"All five" includes the outfit's own bonus (+3% early, +5% late), which needs all
five worn and allowed. Beside them: the Book of the Dead (offhand, Prayer 70,
+15% Prayer XP) and the Night-Diver's Goggles (head, Endurance 40, +10% Endurance
XP from swims).

1. **No base pay falls.** Lifting's was cut so that outfits could carry the climb
   (EP15, "measured for lifting only"). Nobody has ruled that for these skills,
   so a player without a piece earns exactly what they earn today.
2. **What you have on when it arrives counts**, as it does for lifts. The server
   reads it from `worn_gear_record`, which has every change of clothes and is
   never rewritten, at the moment the sitting or the outing was first recorded.
   Changing clothes later, or a second app's recording of the same run, moves
   nothing. No migration.
3. **The level is judged as the session is counted:** a piece adds nothing to a
   session from before its level was reached. The levels asked for are part of the
   versioned rules, so editing the item table cannot change what a past session paid.
4. **Finds.** Each piece rolls by itself, like the four weapons. Prayer pieces
   roll only in a mindful sitting, Endurance pieces only in an activity that
   earned Endurance XP, the goggles only in a swim. A common piece is 1 in 150, an
   uncommon 1 in 400, a rare 1 in 1,000 and an epic 1 in 4,000 for a full-size
   session (1,250 base XP, about nine minutes of prayer), and smaller sessions
   scale down. All of a London day's sittings share one set of finds: a later one
   draws only for what the day has not drawn for yet (`PrayerCredit.undrawnShare`).
5. **Loot, Move Points and the first-app-to-arrive rule read the bare XP**, so gear
   does not change them. Kinetics and pets follow the XP a session paid, as they
   do for lifts.
6. **History stays.** The rules are part of scoring version 9, which outings have
   been stamped with since 22 December. Nobody could own a piece before this, so
   nothing already recorded changes. New sittings are stamped 9 instead of 7; the
   two pay Prayer the same.
7. **The brake** is the gear engine's: `IRONROAD_GEAR_ENGINE=false` stamps new
   sessions with version 7, which has no gear in it. Pieces can still be found, as
   the weapons can.

## Calls made while building

| Question | Call | Why |
|---|---|---|
| The pet's number | The old rule's own: level 99's XP finds one pet on average | It is the only number on record, and it keeps a skill's first sessions at the odds they have |
| Pieces with no odds on record (Abbey Handwraps, Fellrunner's Gloves, all of Still-Hour and Tidewalker) | Their approved rarity's band | The pieces beside them in the odds table are exactly their bands |
| Muscle memory | Gear raises it with the rest | It does for lifts |
| A lost fight | **Overruled on 29 December 2026:** this gear falls like everything else. The three dearest things are kept, four with Protect Item, worn or carried. Claude's call had been that a lost fight never takes a piece | The outfits' own rule, which changed that day ([the gear engine](2026-12-22-gear-engine-design.md)) |
| Sell prices with no figure on record | Still-Hour and Tidewalker 100 a piece, Abbey Handwraps 15, Fellrunner's Gloves 20 | The shop is closed, so none is used yet |

## Left out, with the question each waits on

1 and 2 are the card `it-conditioning-flexibility-gear`.

1. **Conditioning gear.** Nothing is approved: no piece, no picture, no number.
   *Should Conditioning get an outfit of its own, or should Fellrunner and
   Tidewalker raise Conditioning as well as Endurance?*
2. **Flexibility gear.** The concept table names the Willow-Weave Wrap and
   Trousers and the Barefoot Bindings, without approved pictures or numbers.
   *Shall these three be drawn, and should they pay what the Abbey pieces do?*
3. **Chi, Stamina and escape bonuses.** The approved table gives them; fights have
   no rule for a worn bonus yet. The pieces do not promise any.
4. **The three level-99 capes.** Their approved effect, halving fade, clashes with
   the 3 October ruling that nothing softens it.
   *What should a level-99 cape do instead?*
5. **Finding XP gear in fights.** Not settled on 14 October; it belongs to
   `fi-progression-loot-sources`.
6. **A session that earns no XP** still finds nothing.

## Numbers worth Ollie's eye

- *Is about one pet for every level 99's worth of XP right, so that 63% have found
  a skill's pet by the time they reach 99?*
- *An uncommon piece is 1 in 400, so a whole Still-Hour or Tidewalker outfit takes
  about 900 full-size sessions of its kind. Should these outfits come faster?*
- *Should the bare XP for Prayer and Endurance fall now that gear can raise it, as
  lifting's did?* Built as no.
