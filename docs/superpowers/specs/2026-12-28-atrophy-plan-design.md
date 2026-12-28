# Atrophy, joined to your plan

**Date:** 2026-12-28. **Status:** approved by Ollie, in build. **Roadmap:** `sh-atrophy-plan`.
**Pictures:** `design/concepts/2026-12-28-atrophy-plan/`. It changes the Home panel, and the words, of
`2026-12-27-fading-redesign-design.md`; the rules of atrophy stay as they are there.

## What Ollie asked for

From the TestFlight feedback on build 3626, 28 December 2026:

- "I don't know why it says "fading" and then it shows me the majority of green squares… the fading red box should only
  show skills that are actually fading… "Atrophy" is the correct word."
- Pressing a suggested workout "doesn't add them to my workout journal and doesn't ask me, "Should I add this?" I think
  that it should. I think you should be able to press the workout, and it tells you what skills it would hold, or indeed
  even level up… That's an important distinction."
- "It's not clear how they actually add that to their workout for the day, or maybe they want to do it tomorrow. There
  should be some integration here, so it's actually a cohesive, holistic approach rather than sort of a bolt-on."

He was shown the canvas and asked "Shall I build this design into the app?" He answered **"Build it"**.

## Home's box

1. It is called ATROPHY, and every tile in it is a skill in atrophy, drawn in rust. Nothing in it turns green.
2. The soonest drop comes first. A skill that drops within the week names the day; the others show a bar.
3. SAVE THEM WITH lists up to four of the player's own workouts: "3 level ups, saves 7". Pressing one opens it.
4. A workout already in the plan stands as a card with its day and the skills it covers, which stay rusty until it is
   done. The other skills stand above it, and SAVE THE REST WITH lists workouts that cover those.
5. A skill that drops before its planned day still counts in the line at the top.

## The workout's page

1. It opens inside Home on iPhone, with Back, and beside the list on iPad.
2. Seven days, from today. Choosing one works everything out again for that day.
3. **Level ups** are the levels the workout is worked out to reach. **Saved from atrophy** are the other skills in
   atrophy that it pays. **Still in atrophy** are those it does not pay. No skill is in two of them.
4. A later day first shows what drops before it.
5. "Add to today" or "Add to Tuesday" puts it in the XP Forecast's plan, which is what the week on Home shows. One that
   is already planned says "Planned for Tuesday", or "Move to Friday" with another day chosen.
6. "Start now" stands beside it for today, when the workout is a routine that Train can start.

## Words

"Fading" becomes "atrophy" wherever a player reads it: Home, a skill's page, a workout's result, Settings, the widgets,
the Watch and the notices. Names in the code keep `Fading`.

## Made without asking

- Level ups are only known once the server has worked the workout out for that day. Until then a row says only what it
  saves, which needs no answer from the server.
- A past workout that is no routine can be planned but not started: Train starts routines only.
