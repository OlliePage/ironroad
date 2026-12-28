# The forge: a blow for every muscle

Ollie, 28 December 2026, on the forge at the end of a workout: "I haven't been that impressed". Shown three
moving concepts, he said "A blow for each muscle looks pretty cool", asked for the iPhone's haptics to be used
properly, and then said "Build it". The approved concept is
[in design/concepts](../../../design/concepts/2026-12-28-forge-muscle-blows/README.md).

## What the player gets

1. The workout's XP counts up, with each skill's share, as now.
2. After "Forge your effort", each trained skill throws its effort on the anvil and lands its own hammer blow,
   smallest first. More XP is a harder blow.
3. Each blow drives that effort along a channel on the front of the anvil. **A coin is made only when the
   channel fills at 4,000 XP.** What is left starts the next one, and the next skill adds to it. XP carried from
   the last workout is in the channel from the start.
4. The biggest skill comes last: the hammer strains upwards, shaking; a finger held down keeps it there (2.5
   seconds at most) and letting go strikes. Untouched, it falls by itself. Nothing the player does changes the pay.
5. The last coin made rises off the anvil and is counted as it arrives. The anvil is then empty.
6. A workout that makes no coin has its blows too, and ends with "Effort carried forward" and the XP still to go.

## Rules

- The receipt is the only authority. Coins shown always equal `receipt.forged`, and the channel ends at
  `receipt.remainderAfter`. Skills' XP is shared out in whole units so that rounding never adds or loses a coin.
- Nothing here writes the wallet.
- Everything drawn is a function of the seconds since the start, so any moment can be photographed.
- Haptics are Core Haptics: a knock, or a rumble that swells or fades, several at once. Each happens as the
  picture reaches it. Stillness before a hit is part of the design. An iPad has none.
- Sound follows Settings → Sounds, which is off to begin with, and mixes with the player's music.
- Only art already in the app is used. The hammer is `KineticsHammer` turned 42° and cut into body and face.

## Calls made while building

- The forge can be watched again from a past result, so the feel can be tried without another workout.
- More than nine skills, or a great many coins, go faster so that the whole thing stays about 13 seconds.
- Train's own finish, where XP pours into skills, has no forge yet. `sh-train-medals` puts one there, and can use
  this view as it is.

## Approaches considered

Three heavy blows on one lump (closest to the old forge) and a forge the player swings throughout. A blow for
every skill was chosen because it shows the workout itself and how XP becomes Kinetics.
