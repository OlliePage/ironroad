# Your own body on the training screens

Ollie, 29 December 2026: "I'd love for the actual avatar you see on the running screen, the cardio screens, and lifting
screens, etc., to be the real avatar that is equipped with the equipment that you give it and is proportionally as big as
its skills are."

The mock-ups are on a [canvas](https://claude.ai/artifact/BFN9g699rDqy7gtWr3ehCy), built on the app's own road, river and
rest scenes. **No app screen changes until Ollie has approved them.** Pictures and the drawing code are in
`design/concepts/train/own-body/` and `tools/art/train_body.py`.

## What changes for the player

Today one stock figure runs, rides, rows and rests, and never changes. It becomes the player's own:

- Each of the eleven lifting skills sizes its own muscle, at today's level, in 20 stages (AD-042). Quads at 86 and chest
  at 16 look exactly like that.
- It wears what is equipped, piece by piece, over the muscle. With nothing equipped it is barefoot in a loincloth.
- It is the same on iPhone, iPad and Watch.

## How it is drawn

The figure is about 56 pixels tall, so there is no picture for each body: 20 stages of eleven muscles are far too many. The
app draws it. Bones give the pose, each muscle is a rounded mass on its bone, and the light, outline and colours are those
of today's strips. Gear is drawn the same way over the muscle, so it grows too.

- The drawing is a pure function in `IronroadCore`: levels, gear and pose in, pixels out. `tools/art/train_body.py` is its
  pattern, and the two must agree pixel for pixel on a set of sample bodies.
- A strip is drawn once, off the main thread, when levels or gear change, and kept. Nothing is drawn afresh while you run.
- `JourneyArt.load` takes the drawn strip in place of `TrainRunStride`, `TrainWalkStride`, `TrainRideTurn` and
  `TrainRowStroke`. The bicycle and the boat become pictures of their own. The rest scenes take the seated and standing
  figures, coloured for each of the nine lights, and the boulder becomes its own picture.
- Drawings on foot are 62 pixels tall where today's are 56, to make room for a helmet. The feet stay where they are.

The rejected bodies (the MPFB proof of PR #288 and the model of PR #303) are not used.

## Decided here, for Ollie to change

- **The ghost has the body you have now.** "Last time" showing the body you had then is version 2.
- **The head is today's.** The approved face is still to come (AD-046).
- **Nothing is in its hands.** The equipped weapon stays in the character screen, because the hands are on handlebars and oars.
- **The exercise pictures stay as they are.** They show how a lift is done. Your own body doing each lift is version 2.

## Order of work, each part released when it is ready

1. Run, walk, ride and row on iPhone, iPad and Watch, with every body and the four lifting outfits.
2. The rest and stretch screens.
3. The finish, medal and cheering scenes.

Before part 1 is released: the walking pose, and the five Prayer, Endurance and Flexibility outfits (chain,
fellrunner, tidewalker, abbey and still hour) have to be drawn, or somebody wearing one would run in a loincloth.

## How we know it works

The drawing code's tests hold that every skill changes the figure, that all 20 stages differ and that no drawing is cut off.
In the app: change a level and a piece of gear on the practice server, then see both on the run, ride, row and rest screens.
