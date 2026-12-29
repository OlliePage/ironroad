# Your own body on the training screens

Ollie, 29 December 2026: "I'd love for the actual avatar you see on the running screen, the cardio screens, and lifting
screens, etc., to be the real avatar that is equipped with the equipment that you give it and is proportionally as big as
its skills are."

Later that day, after two sets of figures drawn by code were rejected: "I'll use a different model to build the sprites.
Let's just do surrounding work. [...] Then we can just replace in the avatars when they're drawn by a better model."

So this is everything but the pictures. **Until they arrive, every screen shows the figure it showed before.** The drawings
that were rejected are not kept. What to draw is in [the brief](../../art/own-body-brief.md).

## What the player will see

The one stock figure that runs, rides, rows and rests becomes the player's own, on iPhone, iPad and Watch:

- Each of the eleven lifting skills sizes its own muscle, at today's level, in 20 stages (AD-042).
- It wears what is equipped, piece by piece, over the muscle. With nothing equipped it is barefoot in a loincloth.
- When a level or a piece of gear changes, so does the figure, on the next screen or the one that is up.

## How it works

1. **Who the player is.** `OwnBody` holds the stage of each lifting skill and what is worn. The server now sends what is worn
   with the levels (`worn` in `GET /skills`), so the Watch, which has no bag to hand, can dress the figure too. If the bag
   cannot be read, the levels are still sent. The iPhone and iPad use their own bag where they have it, which is right the
   moment something is put on.
2. **Which pictures.** `design/assets/own-body/book.json` lists the pictures that have been drawn, each as layers.
   `BodyArtBook` picks the layers for a body.
3. **Putting it together.** `OwnBodyArt` lays them over each other once for each body and keeps the result. It makes the
   nine lights of a rest from the daylight one. A picture that is missing, or has a file missing or of the wrong size, is
   today's figure: never half a body.
4. **Showing it.** Every screen that draws the figure asks `OwnBodyArt` for it: the road, the corner of the map, the road
   between sets, rest and stretch, pause, finish, the medal steps, the ghost's party and the ghost buttons.

`tools/art/own_body.py` makes templates, checks a delivery and draws a preview.

## Decided here, for Ollie to change

- **The ghost has the body you have now.** "Last time" with the body you had then is version 2. The server can already work
  out the levels of any day, and what was worn since 23 December 2026 (`SQLiteFormerSelf`).
- **The body follows the level now**, so it shrinks when a level is lost.
- **Nothing is in its hands**, because they are on handlebars and oars.
- **The exercise pictures stay as they are.** They show how a lift is done. Your own body doing each lift is version 2.

## When the pictures come

Put them in the folder, run `check` and `preview`, show Ollie the preview, then add the line to What's new and release. The
ride can go first and alone.
