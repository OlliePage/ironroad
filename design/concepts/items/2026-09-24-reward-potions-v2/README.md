# Reward potions — simplified equipment style

24 September 2026 · AD-036 · **Proposed candidates, awaiting selection**

[Open the gallery](index.html) or the [two-page comparison PDF](potion-comparison.pdf).
These six new objects use the exact approved
[axe](../../../items/approved/equipment-pilot-v2/images/wood_axe.png) and
[cuirass](../../../items/approved/equipment-pilot-v2/images/plate_cuirass.png)
from the merged AD-033 equipment pack as image references. The earlier granular
pixel concepts and placement mockups are rejected and removed from the gallery.

The brief is clean, softly stylised painted objects: broad light/shadow shapes,
clear material separation, substantial silhouettes, few fittings and restrained
wear. Glass uses broad reflections; no pixel clusters or gritty surface noise.
These are individual transparent source images, not crops from a concept board.

| Item | A | B | C |
|---|---|---|---|
| Preservation Potion | [Round flask](preservation-a.png), single leather band and iron clasp | [Square flask](preservation-b.png), iron cap/base | [Field flask](preservation-c.png), leather lower sleeve |
| Bonus XP Potion | [Tapered vial](bonus-xp-a.png), iron neck collar | [Pear bottle](bonus-xp-b.png), long neck | [Octagonal bottle](bonus-xp-c.png), leather neck collar |

All six are **1254 × 1254 RGBA** with real transparent pixels and clear canvas
edges. The prompt requested 1024 square; the manifest records actual output.
No source pixels were edited. Exact prompts are beside each PNG; the manifest
pins image/prompt hashes, alpha bounds, reference hashes and tool provenance.

Independent review favours **Preservation A + Bonus XP C** for the closest
equipment-style match. **Preservation A + Bonus XP A** offers stronger shape
separation. Both are recommendations; all candidates remain unselected.

The gallery displays raw sources at large and 32/48/64 CSS-pixel sizes against
dark and pale surfaces, alongside the approved axe/cuirass. It is a browser
comparison, not a native phone/Watch capture or a production export. The final
asset pack will use the existing deterministic equipment export pipeline after
selection; it must still pass native size, edge and contrast checks.

## Next selection and scope

Choose one shape per potion or request a focused revision. The three fragment
identities remain in the backlog for the next batch after this style review.
No new statistics, drop rates, effects or gameplay IDs are introduced. The
approved equipment sources and the approved diagonal fight scene are unchanged.

[Review notes](review-notes.md) distinguish observed concept quality from native
qualification. [Manifest](manifest.json) records all source files and metadata.
The built-in imagegen tool was used; no API-key/CLI generation was involved.

## Storage

New PNGs total 6,202,996 bytes in this external worktree. Built-in tool originals are also on the SSD,
under `MacOffload/Libraries/Ironroad/imagegen/01a0cef9-f571-7510-a01d-dcf679efc417`.
The thread's default output directory is a compatibility symlink to that exact
location; routing was verified before generation. No new image data was written
internally. The original and repo copies are hash-identical. Retain originals
while selection is open; after acceptance, the owning task can reconcile the
verified duplicates without deleting unique prompts or selected originals.
