# The lining under the iron, and the skin at the waist

29 December 2026, `ch-cuirass-gaps`. `before-and-after.png`: on guard, upper body at level 80 and legs at 60,
three pixels to a point, a traveller of 1.8 m being 200 points tall. Worked out on the processor from the app's
own models with the same steps as `TravellerLayers`, without rust or the grain of paper; no phone or simulator drew it.

**Why.** Iron is stretched as a whole and hangs from `spine_02`; the lining grows corner by corner and bends with
every joint. A cuirass ends at 1.12 m, and trousers began at 1.08 m.

**Counted** at levels 1, 20, 40, 60, 80 and 99 of the upper body and of the legs apart, in twelve poses, so 432 cases
for each piece. Points are the corners and the middles of triangles that rest beneath something, and stand outside it.

| | Points a case, before | After | Worst level standing, before | After |
|---|---|---|---|---|
| `cuirass_iron` | 651 | 22 | 376 through the back at 99, up to 27 mm | 3 |
| `brigandine_leather` | 455 | 33 | 442 through the back at 99, up to 29 mm | 14 |
| `tunic_linen` | 8 | 8 | 7 of skin at 99, up to 5 mm | 7 |

The upper body decides nearly all of it; the legs change it by seven points at most. Bare skin between cuirass and
trousers was 296 square centimetres at every level, and is none.

**Growth is kept.** Across the chest the cuirass measures 356, 371, 396, 431, 459 and 485 mm at the six levels; with its
lining it was 356, 369, 389, 418, 445 and 474. Pressing the lining down instead would have taken 40 mm of a finished
body away, so the iron is lifted.

**Left.** One to two soft corners in a hundred still stand outside, and the worst of them by as much as before: up to 29 mm at
level 99. In the cuirass, looked at one by one, all are on the rim along the top, at the neck and shoulders, where the iron
slides sideways as it is stretched. The brigandine's were counted and not looked at one by one. The models need a rim of
their own there. The straps of the cuirass were
fitted 1 mm under the lining and were never seen; they now lie on it.

**The stills** that `tools/character` bakes are laid on the body by its own code and have the old faults.
