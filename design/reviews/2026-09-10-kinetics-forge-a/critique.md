# Critique: Kinetics forge, anvil and hammer stage, 2026-09-10
Class: world
Renders: ../2026-09-10-kinetics/phone-count.png, ../2026-09-10-kinetics/A-phone-pour.png, ../2026-09-10-kinetics/A-phone-strike.png, ../2026-09-10-kinetics/phone-bank.png, ../2026-09-10-kinetics/phone-reward.png

The world/prop rubric is applied to the complete forge stage, including its
visible pour and strike effects, rather than pretending this interior prop
scene is a traversable route or map-node set.

| # | Attribute | A | Evidence |
|---|---|---|---|
| 1 | Readable as terrain and route at device scale | 8 | The foreground anvil, tiled floor and receding forge walls establish a readable interior stage at phone size, with no traversable route depicted. |
| 2 | Style fit with `design/world/act-map-tall-source.png` | 8 | The stone, iron, chains and wood share a textured fantasy treatment within the supplied scenes, providing good local style coherence but no direct comparison to the unsupplied named map anchor. |
| 3 | Camera consistent with the world contract §1.4 | 8 | The visible anvil top, recessed elliptical mould and hammer's exposed top and side planes form a coherent elevated view, though the screenshot alone does not establish the contract's camera parameters. |
| 4 | Palette and value within the anchor's range | 8 | Charcoal stone, brown wood and amber metal highlights keep the stage unified and leave the yellow rewards readable, with exact anchor-range comparison outside the supplied evidence. |
| 5 | Landmark legibility (each node kind told apart at a glance) | 9 | The broad horned anvil and heavy rectangular hammer are unmistakable forging props, and the round central recess makes the action target obvious. |
| 6 | Detail density right for the size (not noisy, not empty) | 7 | The dark central wall gives the moving props breathing room, but the anvil face and floor carry dense high-frequency speckling that competes with the small sparks. |
| 7 | Lighting consistent with the light rig | 7 | Warm torches and edge highlights agree across the stationary forge, but the brilliant strike pool has little corresponding change on the neighbouring anvil surface or hammer underside. |
| 8 | Edges and tiling (no visible seams or repeats) | 9 | The wall, floor, anvil and hammer edges show no conspicuous rectangular cutout seams, and the repeated side torches read as deliberate room symmetry. |
| 9 | Props sit on the ground with shadow | 8 | The anvil's dark foot, chains and floor contact give it weight in phone-reward, while the raised hammer pose is plausible but its contact shadow is not clearly established in phone-strike. |
| 10 | Nothing reads as a different game | 6 | The perfectly smooth double-line XP ribbons and soft radial-gradient pour pool contrast visibly with the rough textured anvil, pixel sparks and painted hammer. |

Mean: A 7.80
Lowest: A #10 (6)
Verdict: A does not pass the world/prop gate because its mean is below 8.0; no attribute is below 6.
Brief:

- #10: Give the XP flow the same coarse edge and broken brightness treatment as the sparks and forge highlights, and retain the molten pool's hot centre while adding a darker irregular edge and visible surface variation at the actual phone size.
- #7: Couple the pour and strike brightness to a restrained warm highlight on the mould rim, nearby anvil face and hammer underside so the effect lights the material it touches.
- #6: Group the anvil and floor texture into broader value patches, preserving silhouette and bevel accents while reducing isolated bright flecks near the strike target.

Re-render pour and strike in the same native phone frame after these changes
and obtain another independent score before claiming the numerical gate passes.

## Evidence limits

All six supplied images were opened individually with view_image, with
additional original-detail requests for phone-strike, phone-reward and the
final supplied phone-pour capture; the tool display still resized the
1206 × 2622 phone captures to 942 × 2048 and phone-pour's 1170 × 2532 capture
to 946 × 2048, so
this review does not claim literal one-source-pixel inspection or proof of
other device sizes. The smallest supplied phone card coin and Watch coin are
covered; any smaller app usage is outside this evidence.

These are isolated states, not a continuous recording: they show readable XP
flow paths, a hammer poised at the mould, airborne coins and a final reward,
but cannot establish timing, easing, hammer weight, impact synchronisation,
coin trajectories, frame continuity, clipping between frames, performance,
bank-counter synchronisation or reduced-motion behaviour. No animation pass
is asserted. A real-time native recording is needed to assess those qualities.

The named world anchor, full icon family, token definitions and camera/light
rig specifications were not part of the blind visual evidence. Scores for
those attributes describe observable local consistency and are provisional
with respect to exact external conformance; this sheet does not certify
their underlying implementation. No app code, generation history or version
mapping was used to favour this set.
