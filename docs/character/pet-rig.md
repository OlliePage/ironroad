# The pet on the road

What a pet's model has to be, how it moves, and which pets have one. Where it stands and when it
rises is fixed by §8.8 of `character-contract.md`; this is the separate contract that section names.

## The model

One file, `assets/pets/<name>.glb`, read by the traveller's own reader (`TravellerModel`): one mesh,
one skin, one picture. Metres, the front is +Z, its left is +X, and the ground between its paws is
the origin. Every joint rests square to the world.

| Joints | What they are |
|---|---|
| `pet_root`, `pet_hips`, `pet_spine`, `pet_chest`, `pet_neck`, `pet_head` | the trunk, one hanging from the other |
| `pet_tail_1`, `pet_tail_2`, `pet_tail_3` | from the hips; only the first is needed |
| `pet_upper_`, `pet_lower_`, `pet_paw_`, `pet_toe_` + `FL`, `FR`, `HL`, `HR` | shoulder, elbow, wrist and toes, or hip, knee, hock and toes |
| `pet_ear_L`, `pet_ear_R` | carried by the head |

And six named points: `pet_tip_FL`, `_FR`, `_HL`, `_HR` under the toes, `pet_belly` and
`pet_brisket` at the lowest of the trunk between the hind legs and between the front legs.

What one animal does and another does not (hooves, a shell, the stretch) is in `PetModels.manners`, by file.

There are no clips. `PetRig` reads the lengths and `PetMotion` moves them, so a pet with other
proportions needs a new file and no new code. A pet that has not four legs (a golem, an owl) needs
its own way of going first.

## How it moves

- It goes the traveller's way, 0.90 m behind along the road and 0.35 m to their left, so it stops
  when they stop. That is always on the road, which is clear for 1.2 m to each side of its middle,
  and for 0.6 m at a stop. Its steps come from the ground it covers itself: a paw is put down at a
  place in the world and stays there until it is lifted.
- It sits when the traveller sits (4 idle days), and lies down from the day the pack comes off (7).
  An animal with hooves or a shell never sits: it lies down on the fourth day. One with hooves goes
  on its knees first, and folds its forelegs under it. One with a shell sets it down, and draws in
  its head and its feet.
- The deer stretches when it is up again, one hind leg after the other, for 3.4 s. A walk cuts that short.
- When the player comes back, it begins to rise 0.4 s before the traveller. A walk asked for in camp
  waits until both are up.
- With no pet chosen, or none with a model, nothing is drawn. No block or badge stands in.

## Which pets there are

Fifteen, one for each skill, called only "<Skill> pet". None has a creature, a name or an approved
picture: the Pets page shows the skill's own icon. `design/research/Pets concept.png` has drawings
for another list of skills, and nobody has approved it.

| Skill | Drawn in the concept under the same name | Model |
|---|---|---|
| Core | golem | |
| Conditioning | crystal turtle | `tortoise.glb`, a land tortoise, a first version (AD-065), for Ollie to confirm |
| Flexibility | violet deer | `deer.glb`, a young roe deer, a first version (AD-064), for Ollie to confirm |
| Endurance | none; its fox lives "near forest trails and running paths" | `fox.glb`, a first version (AD-063), for Ollie to confirm |
| Chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, prayer | none | |

## To put one in the app

1. Make it (`tools/world/README.md`, "Make the pets") and look at its sheet.
2. Somebody other than its maker agrees. Give it a row in `docs/art/decision-log.md`.
3. Name it in `PetModels.approved`, add `assets/pets` with its file to the app's sources in
   `project.yml` as `assets/character` is, and run `scripts/regenerate-project.sh`.

In a test build, `--ironroad-journey-view --ironroad-journey-pet=<path to a .glb>` shows a pet on the
road that is not in the app yet.
