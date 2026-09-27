# Roadwarden native art reference — 24 September

The user asked for the visual-finish batch to replace the earlier wireframe-like encounter and then continue native completion. The approved continuity correction is binding: **the staff stays in the anatomical right hand in every pose; the farewell waves with the left hand**. Frontal staff appears on the viewer's left; rear staff appears on the viewer's right. No transfer animation is implied or required. Older 15 September references suggesting a transfer are superseded on this point.

## Sources and production exports

Durable originals and full previous generation receipt: `/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-24-roadwarden-finish`. `exports.json` pins each exact source and exported SHA-256. The export helper `tools/art/roadwarden/export.py` converts existing profiles to sRGB and interprets untagged image-generator PNGs as sRGB; it preserves RGBA. This is a deterministic export, not new illustration. Lamps and boots also have real 48/96/144 pixel icons, using alpha bounds and 8% edge clearance. Hero renditions retain source resolution.

Built-in ImageGen produced the original batch and two additional extraction layers: farewell character and foreground road. The generated amber/black display matte is hidden RGB under transparent alpha; native compositing must be checked over the actual road and app shell. The extracts change framing slightly from the complete reference plate; the full-size character canvas is the rig authority, not a claim of pixel-identical extraction.

## Lamp grade distinctness — 27 September 2026

Ollie reviewed 12 phone screens on 27 Sep 2026 and found the four lamp grades
too similar to each other. The four `lamp-*.prompt.txt` files above and their
generated PNGs describe the *original* AI-generated batch; they are superseded
for the lamp assets specifically (all other 24 September assets are unaffected).
The four lamp grades are now derived deterministically by
`tools/art/roadwarden/make_lamps.py` from the single approved standard-grade
lamp master (recolour, non-uniform scale/aspect and a grade-specific
halo/ray light treatment — not a tint of one silhouette): lesser is small,
dull iron-grey with a weak dim flame and no glow; standard is mid-size warm
bronze with a steady orange flame and no glow; greater is larger, cool
silver-blue with a bright blue-white flame and a soft halo; radiant is
largest, gilded gold with a brilliant flame, a strong halo and radiating light
rays. Durable sources and the full derivation manifest (script, per-grade
master hash, per-grade source/export hashes) are at
`/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-27-roadwarden-lamp-distinct/`.
`design/concepts/random-events/roadwarden-2026-09-24/exports.json`'s four
lamp entries were updated in place to the new source/export hashes.

**Revision — 27 Sep 2026, 17:45 UTC:** Ollie reviewed the first distinctness
pass and asked to "keep fancier shapes for the top two": lesser and standard
are unchanged from the pass above, but greater and radiant are no longer
recoloured copies of the standard master's plain silhouette. They are now
derived from their own original ornate masters instead — greater from the
domed teardrop-finial lamp, radiant from the fluted tall-finial lamp, both
recovered (sha256-verified) from
`/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-24-roadwarden-finish/art/`
and from git commit `6a6f2702` (the last commit before the first
distinctness pass) — with the same greater/radiant recolour, scale and
halo/ray treatment applied on top. `tools/art/roadwarden/make_lamps.py` now
takes a per-grade master (`GRADE_MASTERS`) and a `--only` flag so a single
grade can be regenerated without touching the others; the manifest
(`lamp-distinct-manifest.json`, version 2) records each grade's own master
path and hash. Awaiting Ollie's visual approval; the roadmap node stays at
`branch` until then.

## Native composition and motion

The road uses four render planes: distant landscape, near road/wall, traveller, restrained motes. Sky and distant mountains are intentionally one painted plane. Near/distant planes move by at most 3 points during entrance; settled boards do not drift. Native geometry controls framing. `RoadwardenCloth.metal` moves the lower cloak by at most 3 points and the farewell's left hand by at most 4; the right hand, staff and boots stay stationary. The rig is a bounded 2D deformation of a single source, not a walk-cycle or skeletal-character claim.

Casket art has complementary lid/body masks on its open plate, with the illustrated lid rotating about the normalized rear hinge during the closed-to-open transition. The closed plate covers the join during the brief transition. It is a 2D illustrated rig, not a physical 3D chest. Native motion review is required to accept its seam and perspective. No reward entitlement depends on this motion.

Reduce Motion presents settled illustrations and removes cloth, particles and parallax. Backgrounding pauses decorative clocks and cannot advance presentation or reward state. Whole images and particles are hidden from accessibility; headings, proof status, item names and actions remain native text.

## Style and generation invariants

- Charcoal shell; quiet warm parchment centre; worn bronze, oak, iron, olive wool, russet scarf and natural leather.
- Hand-painted facets and tactile surfaces; believable human proportions, warm edge light, broad readable silhouettes. No glossy rendering, chibi anatomy or generated UI lettering.
- Keep salt-and-pepper hair/beard, olive cloak, ochre tunic, rust scarf, brown backpack and rolled bedroll across poses.
- Keep grade identity: lesser copper flat lid; standard bronze low dome; greater antique brass teardrop finial; radiant bright gold fluted body and tall finial. Never represent all grades by tinting one silhouette.
- Every future prompt names anatomical hands, camera/viewer orientation, canvas, scale, feet/staff anchors, material and light invariants, and intended transparency.
- Export and inspect icons at their actual native point size; a large attractive source does not prove inventory readability.

See the native review record for measured integration evidence and remaining device gates. These pictures alone do not prove the encounter works.
