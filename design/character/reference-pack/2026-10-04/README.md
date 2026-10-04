# Traveller reference pack — 4 October 2026

Stored design artefact for the traveller rebuild. Start with the
[gallery](index.html), then use the written requirements below when comparing
the model. The original PNGs are preserved at the resolution returned by the
image tool, without resizing, sharpening or stripping metadata.

Ollie requested: “Give this reference pack to the repo itself so we have it as
a stored design artefact we can work to”. This authorises its preservation and
use as a working reference. It does not individually approve every generated
detail or replace the existing global visual standard.

## What to work towards

- **Identity and starting physique:** [A](inputs/A.png) is the working identity
  and healthy, slender level-1 anchor. Keep his adult face, bald scalp, short
  dark beard, skin tone, stature, skeletal proportions, hands and feet fixed.
  [B](inputs/B.png) is the fuller comparison only, with no numerical level.
- **Body views:** compare [R01 front](R01.png), [R02 profile](R02.png) and
  [R03 rear](R03.png) against A. Do not turn incidental shading or extra
  definition into an athletic upgrade. Resolve differences explicitly.
- **Materials and details:** use [R04 head](R04.png), [R05 hands and feet](R05.png)
  and [R06 linen](R06.png) for close inspection. The wrap is plain undyed linen,
  securely covering the pelvis, with a consistent knot, overlap and asymmetric
  hem. Unseen rear construction is still a proposal.
- **Shape before texture:** [R07](R07.png) is a grey anatomy diagnostic.
  It is generated art, not evidence that the views share one reconstructed mesh.
- **Equipment:** follow the correction below when using [R08](R08.png).
  The historical source [C](inputs/C.png) preserves the one-ended Ironbound
  Barbell identity; its blue shaft is not the corrected material target.
- **Growth:** [R09](R09.png) proposes balanced level 50. R10–R12 have prompts
  but no images yet. Agree R09 before generating R10, then select R10's size
  before the mixed upper/lower-body and biceps-only studies.

Ten lifting skills and twenty stages per skill remain the progression rule.
The existing 1.8 m stature is a modelling calibration, not a measurement
established by these pixels. Growth changes muscle volumes, not bone lengths,
head size, hands or feet. Derive any pixel treatment from the same improved
asset; these references do not replace the approved away-motion poses.

## Weapon correction takes precedence

Ollie's explicit feedback:

> That weapon looks like it has absolutely no weight in it and it looks
> completely unrealistic in the way it's being held. Also it's supposed to be
> the spine of a barbell and for some reason your barbell is blue, which is
> unrealistic. No one would ever hold a heavy object like that and it doesn't
> even look right

The working material correction is plain silver-grey steel with dark iron
plates. Show a plausible grip, wrist alignment, leverage and visible support
for the load. The earlier effortless one-handed holds are rejected.

The latest R08 proposes two-handed control with the weighted end on the ground.
This pose and its longer shaft are the assistant's response to the correction,
not an independently accepted equipment redesign. Prop scale, plate arrangement,
shaft length and rigged grip still need review. The original R08 prompt's blue
steel and suspended one-handed pose are retained as historical text only.

## Review status

All nine current images remain candidates for detailed visual selection. The
[manifest](manifest.json) records observations for each. Known limits include
R01's tighter-than-requested framing, possible extra back/calf definition in
R03, R06's lower crop and coarse weave, residual sculpt detail in R07, R08's
changed prop proportions, and R09's restrained lower-body growth.

Six rejected generations are kept under [rejected/](rejected/) for lineage:
wrong hand pairing, textured grey study, three implausible weapon holds, and
too-subtle growth. Never use rejected images as visual targets.

The full [original brief](traveller-reference-brief.txt) includes the Blender
acceptance checklist. Match neutral shape views first, then identity, surfaces,
game-camera presentation, isolated muscle growth, clothing/grip deformation,
export and device performance. Static image selection passes none of those
implementation gates by itself. Written requirements and explicit user
corrections take precedence over generated pixels.

## Provenance and verification

- [manifest.json](manifest.json): current paths, native dimensions, byte sizes,
  image hashes, status, observations and archive authorisation.
- [generation-provenance.json](generation-provenance.json): exact submitted
  prompts, reference order and failed generation attempts.
- [prompts/](prompts/): original R01–R12 prompts and actual generation prompts,
  including corrective iterations.
- [inputs/provenance.json](inputs/provenance.json): original source locations
  and hashes for A, B and C. Absolute paths are historical provenance; gallery
  and reference links use files in this directory.
- [provenance/original-output-log.jsonl](provenance/original-output-log.jsonl):
  unchanged historical generation log. Its original duplicate R08 names and
  pre-review statuses are superseded by the current manifest.
- [SHA256SUMS](SHA256SUMS): checksums for every packaged file except itself.

Tool: built-in ImageGen. Model/version and seed were not exposed and are
recorded as null, not guessed. Original generation timestamps are retained.
The external source archive remains intact. No Blender source, runtime asset,
rig schema, reward rule or equipment statistic is changed by this archive.
