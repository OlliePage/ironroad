# Fading you can see, and do something about

> **28 December 2026:** the Home panel and the words here are replaced by `2026-12-28-atrophy-plan-design.md`.
> It is called atrophy, and the panel is joined to the plan.

**Date:** 2026-12-27. **Status:** approved by Ollie, in build.
**Boards:** https://claude.ai/artifact/KJyJvkYcoHbkfATKKBxsas (private; 15 screens).

## What Ollie asked for and decided

He wrote: "I think that we should start to see atrophy after two weeks of not recording any exercise for that
skill. Or maybe there should be a setting [...] Because actually I'm inclined to say 7 days [...] the sort of hard
mode equivalent is that we have faster atrophy of levels. And we should also improve the UI [...] Because right now
it's quite subtle [...] that could be motivation to do a workout to sort of knock things out or keep things on
maintenance mode."

He was shown the boards and asked: "Shall I build this with Normal, one week, as the starting speed, or would you
rather start on two weeks?" On 27 December 2026 he answered: **"Yes"**. That is read as building it with Normal, one
week, as the starting speed.

This replaces the 21-day lifting wait in `ironroad-app-spec.md`'s *Atrophy* table for every day from the release on.

## The rules

| Speed | Wait, every skill | Half-life | Furthest it can fall |
|---|---|---|---|
| Easy | 14 days | the skill's own | the skill's own |
| Normal (starting speed) | 7 days | the skill's own | the skill's own |
| Hard | 7 days | half the skill's own | 3 levels further than the skill's own |

"The skill's own" is what it was: 28 days and 12 levels for lifting, 28 and 25 for Endurance and Conditioning, 21 and
30 for Flexibility and Prayer.

1. **Nothing is back-dated.** A speed counts from the moment it starts. Fading before that moment keeps the rules it
   had, so no level already held, and no XP already earned, is worked out again.
2. **From then on a skill fades from the level it has**, towards its floor below best. The old sum was drawn from the
   best level, so a skill already below best stood still long after its wait ended. That would make "fades after one
   week" untrue.
3. A change to a gentler speed never gives XP back. A skill already below the new floor stays where it is.
4. Pause works as before, over every speed. Training a skill starts its wait again, as before.
5. The speed is the account's, not the device's.

## How it is stored

`decay_speed(user_id, starts_at, speed)`: one row for each change. The migration gives every player already there one
Normal row, dated when it runs; a new account gets one when it is made. A history with no row keeps its old rules,
which is what every test and replay from before this relies on.

## What it looks like

- **Rust.** A fading skill's stone turns to rust: plain while it is at best, one crack from one level lost, heavy
  cracks from four. The level is pale red beside the best, and the bar is red. Within two days of a drop a strip shows
  the arrow and the day. "Fading" always means the wait is over and the skill can still lose a level or is
  below its best, so one that has reached its floor stays rusty.
- **Home.** A FADING panel shows every fading skill. Picking a workout lights the skills it holds. When nothing fades
  it says ALL HOLDING, and which skills fade first.
- **After a workout** the rust breaks off what it saved. The page says what still fades and what to do next.
- **Notices.** Still one warning a week. It names the day and the workout that holds the skill. The workout notice
  says what was saved. No extra notices, and quiet hours are unchanged.
- **Widgets, Watch and iPad** show the same rust.

What a workout holds is read from the player's own routines, never from its name: every skill its exercises pay.

## Slices, each released by itself

1. `pr-fading-speed`: the rules, the dated setting, the facts screens need (`decayStartsAt`, `dropsAt`), and the
   Fading speed page in Settings on iPhone and iPad.
2. `sh-fading-look`: rust on Skills, the skill page, the widgets and the Watch.
3. `sh-fading-home`: the Home panel and "all holding".
4. `nt-fading-notices`: the warning that names a workout, "saved" on the workout notice, and the rust breaking off.

The START button on Home opens a workout inside Ironroad only once the TRAIN tab (`sh-train-host`) is on master.

Out of scope: new notifications, streaks, any accessibility work.
