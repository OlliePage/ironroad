# A brief for a 3D character artist: the traveller

**2 January 2027. Decision AD-086. Please send a quote first. No work starts until the owner, Ollie, accepts one.**

## The game and the job

Ironroad is a fitness role-playing game for iPhone and Apple Watch. Real workouts raise the levels of one hero, the
traveller, whose body grows to match. The app will show them walking a road and fighting, in live 3D.

We need that hero: the body and base clothes, as a 3D model. Your model becomes the source that our tools build from.

## The look to match

These three approved pictures are targets, not captures from the app.

**The traveller.** One person, in two lighting styles. Your model must suit both. Our shaders add the ink outline and
stepped shading. Source: `design/style/character.png`

![The traveller on the road and in a fight](../../design/style/character.png)

**The fight.** The traveller stands bottom-left, seen from behind. The opponent is further away, towards the
upper-right. Source: `design/style/fight.png`

![The approved fight](../../design/style/fight.png)

**The road.** Use this for the camera distance only. Source: `design/style/map-framing.png`

![The approved distance on the road](../../design/style/map-framing.png)

Look for realistic proportions. Skin, linen, leather and iron should each take light differently. Avoid a smooth plastic
mannequin. The iron and the strong build show one stage of progress, not the starting figure.

Other scenes in the repository are rejected, retired or studies. Do not use them as targets.

## What the model must do

**Grow.** Levels run from 1 to 99. Height, bones and joints never change. The model carries five shapes:

| Shape | Driven by |
|---|---|
| Upper body size | chest, back, shoulders, biceps, triceps, forearms |
| Lower body size | quads, hamstrings, glutes, calves |
| Definition | endurance, conditioning |
| Upper body at full size and definition | sculpted as a whole body |
| Lower body at full size and definition | sculpted as a whole body |

The game blends these, so strong arms can sit above untrained legs.

**Wear kit.** Only equipped items show. Clothes are separate meshes, fitted to the starting body at rest. Our build makes
them follow growth and movement.

**Move.** The body must bend cleanly in our 17 clips: standing, walking, sitting and making camp. It must also hold
the fight poses: guard, draw back, strike, brace, take a hit, kneel, fall, raise the weapon and flee. The
riding, rowing, running and resting poses in our [wardrobe guide](wardrobe.md) are separate paintings, not this model.

**Read when small.** On an iPhone screen 874 points tall, the traveller is about 96 to 100 points tall on the road and
200 in a fight. Head, feet and the held weapon must stay clear. The Watch does not draw the live model. We will check a
still picture there. Pictures of items in the bag are painted separately.

## Technical limits

The [character contract](../character/character-contract.md) has every rule. The main points:

| | |
|---|---|
| File | glTF binary (`.glb`), in metres, Y up, facing +Z |
| Body | One closed mesh, 30,000 triangles at most, 1.8 m tall, no hair mesh |
| Rest pose | Arms 45° from vertical |
| Skeleton | Our 26 joints, in our positions, with at most four weights a vertex |
| Clothes | Static meshes. Upper body 6,000 triangles, legs 4,000, feet 1,500 |
| Clothes materials | At most four each, metallic-roughness, PNG textures up to 1024 × 1024 |

The [garment guide](../character/garment-authoring-guide.md) explains clothes in Blender.

## Six weeks, with a stop at week four

| Week | You deliver |
|---|---|
| 1 | A rough body on our skeleton, seen from the road and fight cameras |
| 2 to 3 | The sculpted body and its five shapes |
| **4** | **The body with materials and a first pass of the base clothes** |
| 5 | Finished clothes, and corrections |
| 6 | Final files, with every check passed |

**The stop rule.** By the end of week four the owner must see the traveller on an iPhone 17 Pro, on the road and in a
fight, at the starting, middle and strongest builds. They must also see a still on a Watch. Each is judged beside the
approved picture. If the owner does not accept it, work stops.

## Acceptance

Only the owner accepts the work. They compare pictures from the app with the approved pictures, side by side. Renders
from a modelling tool do not count.

Once accepted, the body is frozen, and other clothes and movements can be made to fit it. Acceptance does not by
itself open the locked world.

## Rights

- You assign all rights in the work to the owner.
- You deliver the working source files as well as the `.glb` files.
- You use no third-party assets, and nothing that resembles another game's characters.
- You tell us how the work was made, including every tool.
- Our repository is public, so anyone can see the files we add to it.

## Not in this job

Creatures, the world, fights and their animation, items beyond the base clothes, any redesign of the approved look, and
any accessibility work.

## To be agreed

1. **Base clothes.** Which pieces? We suggest the linen shirt, rolled trousers and boots in the traveller picture,
   without the iron, belt or wrist guards.
2. **The starting build.** The contract says "scrawny". A later decision for the painted portraits (AD-083) starts with an
   ordinary adult.
3. **Single muscles.** The painted portraits give eleven skills twenty stages each. The 3D contract has the five shapes
   above. Should each muscle also grow alone? An accepted
   [lower-body study](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md) shows calves, quads, hamstrings
   and glutes growing separately.
4. **The face.** No face is approved for this model. Both main cameras look from behind.
5. **Body textures.** We have no written limit on their number or size.
6. **The Watch.** We have no written size for the still.
7. **Working files.** Which format, and where we keep them. Blender files do not go in the repository.

## Please answer in your quote

1. How long will it take, and when could you start?
2. What is your price, and how is it split across the weeks?
3. Which tools do you use?
4. How would you build the growth shapes, and single muscles if we want them?
5. Which of your past works are most like this? Please include a realistic body that changes shape.
