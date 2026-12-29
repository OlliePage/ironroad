# The world's music

28 December 2026, card `wd-audio`. It is silent for players until the world opens.

**What plays.** Four layers, always together, all in D minor at 72 beats a minute, worked out in code from tones and
noise as the forge's sounds are. Nothing is recorded, downloaded or borrowed.

| Layer | From | What it is | Bars |
|---|---|---|---|
| weight | the ten lifting skills | a big drum, a struck stone, a low string | 4 |
| drone | Prayer | D and A held, with one slow voice above | 8 |
| tempo | Endurance and Conditioning | a plucked line that never stops, and a shaker | 4 |
| air | Flexibility | a flute with more rests than notes, and wind | 12 |

The gains are the world contract's (§4.7): 0 to 1000, never below 150. A gain is a share of the power, so the faintest
layer is 0.39 as loud as the fullest. A new mix leans in over twelve seconds at most. No text anywhere mentions it.

**When it plays.** Only inside the world, in front, with the app's Sound switch on. That switch is off until the player
turns it on. It gives way to the player's own music, and follows the silent switch.

**Where.**

- `game/sources/IronroadCore/World/WorldMusicMix.swift`: the mix, from a region's `music` or from levels.
- `app/sources/Shared/Orchestration/WorldMusic/`: the notes and sounds, the slow changes, and the rules for playing.
- `app/sources/iOS/WorldMusic/WorldMusicSpeaker.swift`: `WorldMusic`, the one view the world puts in itself.

**In the 3D view.** `VistaView` holds its own `WorldMusic`, with the region's mix. The first region was laid by hand and
has none, so there it reads the player's levels. The old map keeps the one in `PhoneRootScreen`.

**Chosen for Ollie, who has not heard it** (question 41 in `docs/product/2026-12-22-questions-for-ollie.md`): the
music is made in code, and it plays only with Sound on. To use recordings instead, replace what
`WorldMusicScore.samples(of:)` returns with four loops of whole bars; nothing else changes.
