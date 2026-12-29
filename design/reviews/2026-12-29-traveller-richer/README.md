# The approved traveller beside the app's own

29 December 2026, `ch-traveller-richer`. **Shading cannot close the gap: it needs a new body and
new clothes. Nothing in the app was changed.**

`side-by-side.png`, all three at three pixels to a point, a traveller of 1.8 m being 200 points tall:

1. `design/style/fight.png`, enlarged from its 851 pixels to that size.
2. The app's own model on guard, upper body at level 80 and legs at 60, in the iron cuirass,
   with cloth on the legs and leather on hands and feet, as `traveller_fight` shades it.
3. The same model in the same light with no bands, colours or line: only the shape there is.

The last two are worked out on the processor from the app's own files, with the shader's
numbers copied by hand. The copy leaves out rust and the grain of paper. No phone or simulator drew them.

## What the approved one has and ours lacks

1. **Muscle:** shoulder, upper arm, forearm, calf and back are separate forms, each with its own light side. Ours are tubes.
2. **Head and hands:** ears, jaw, nape and a shaved hairline, and fingers closed on a grip. Ours are an egg and two mittens.
3. **Clothes with a shape of their own:** shirt hem, belt, straps, bracers, rolled trousers and laced boots. Ours are skin painted cloth or leather up to a straight edge.
4. **Folds and seams** that turn the bands: at the knee, the ankle and the waist. Ours have nothing to turn round, so the bands run straight down the leg.
5. **Leather, iron and cloth told apart** by edges, rivets, wear and one bright edge each. Ours differ in colour and in how dark they are.
6. **Shade in steps within each form:** four or five tones and a soft bounce on the dark side. Ours has three across a whole limb.

## Why materials and light cannot give it

Lines 1 to 4 are shape, and the third picture shows that the shape is not there. The bands follow
the way each surface faces; on a tube they can only run along it. Lines 5 and 6 could be done
in the shader, but on this body they would give smoother tubes: different, not better.
Painting muscles and folds on by hand would be new drawing as well, and it would stay still
while the body grows and bends.

`docs/art/fight-treatment.md` says the same of the hollows: they wait for the sculpted body.

## What there is to start from

- `design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb`: a whole body whose leg
  muscles Ollie accepted on 9 September 2026 ("looks much better"). It has the 26 joints of
  today's body, by the same names and in the same order, and three of its five ways of growing.
  Its arms, back, head and hands have no approval.
- The models for legs, feet, hands and hammer do not exist (`Tests/Allowlists/traveller-model-gaps.txt`).
- Not to be used without a word from Ollie: the 3D traveller they turned down on 19 October 2026
  ("needs serious work. skip"), on `codex/ch-traveller-model-polish`.

## What it would cost to draw

Nothing changed, so nothing was added. For the next piece: today's body is 12,736 triangles and is
drawn twice in a fight, once for the figure and once for its line. The accepted body has 27,596, so
bare it would go from 25,472 to 55,192. One whole scene of the road may have 180,000 (`VistaCost.limit`).
Whether a phone holds that is for `qa-live-render-budget` to say; it was not measured.

## Seen on the way

- At these levels the quilted lining comes through the iron at the right of the back, and a strip
  of bare skin shows between cuirass and trousers. The drawing uses the app's own shapes, so the app
  should show both, but nobody has looked at it there.
- This figure is on no open screen. It is drawn on the road and in fights, which are both closed, and
  in the hidden measured run of a phone.
