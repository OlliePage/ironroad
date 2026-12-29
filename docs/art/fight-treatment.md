# The two treatments of one traveller

For whoever draws an opponent, makes a garment or changes a shader. The art brief
(`research/art/ironroad-art-brief.md`, §1a and render C) asks for it; the approved
look is `design/style/character.png` and `design/style/fight.png`, and they win
where this page and they differ. The numbers live in the code named here.

| | On the road | In a fight |
|---|---|---|
| Drawn by | `traveller_world` in `app/sources/iOS/Traveller/TravellerShaders.metal` | `traveller_fight`, with `traveller_line` and `traveller_ink` around it |
| Seen | In perspective, about 40 mm | With no perspective, from behind: from (-2.2, 2.0, -4) m towards (0, 0.95, 0), the traveller at the middle facing +Z. The camera looks 13° down (`FightTravellerStage`) |
| Light | The hour's own, and the sky | One flat light over the shoulder, on screen from the upper left. It never changes |
| Shade | Unbroken | Three bands with hard edges, moved a little by the grain of the stuff |
| Shine | As each stuff has it | None, but one hard glint on iron |
| Second light | The sky and the ground | The opponent's colour (`Species.rim`) along the edge that faces it |
| Line | None | 11 mm on a traveller of 1.8 m, from 6 to 15: heavier away from the light. sRGB 0.11, 0.05, 0.02 |
| Paper | None | ±5 %, still on the screen while the traveller moves |
| Shadow | Cast | One hard ellipse, 1.1 by 0.9 m |

At the 200 points a traveller has in a fight the line is about 1.2 points wide. An
opponent drawn for the same stage wants the same line in points, whatever its size.

**Whoever stands opposite with the traveller's own body** (a former self) is drawn by the
same shader, camera and light, and turned 162° about the upright axis
(`TravellerTreatment.opposite`). They look down to the left, at the traveller. On their
mark they are 0.86 of the size, and grow to full size as they come to strike. The light
does not turn with them: only the edge that catches the other's colour changes sides.
The stand-in body has no face, so until one comes the skin is one dark tone and the kit
shows through it at just over half its own light.

**Measured on `design/style/character.png`** (29 December 2026), as shares of the light
that white paper gives back:

- Iron is as dark in a fight as on the road: half of it gives back less than 0.026
  in the fight and 0.022 on the road. A sixth of it is about 0.08, and one glint reaches 0.6.
- The line is 4 pixels wide in the middle of 688 rows, on a traveller 727 pixels
  tall: 10 to 12 mm.

**What a mark on the kit does.** Rust is worked out from the grain of the iron, in one
function for both. It is on the thing and not in the light, so it stays where it is.
The grain is worked out from where each corner rests, in patches a hand's breadth across.
Most garments are also marked for a picture that nobody has painted yet. Those marks are
left out until there is one (`TravellerModel`), because the shader keeps the grain in the
very place where a mark would go.

**The comparison sheet.** `--ironroad-traveller-sheet` shows both treatments of one
traveller at one size, in a debug build. `TravellerSheetTests` draws the same and
measures it: nothing of the body is lost, nothing is added but the line, another
opponent changes one edge only, and legs left out of training still show. It keeps
the two pictures with its result.

**Not built.** The brief wants the hollows (under the chin, below the hem of a cuirass)
worked into the bands. The stand-in body has none worth drawing, so that waits for the
sculpted one.
