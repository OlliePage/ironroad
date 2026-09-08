# Revision 03 — aligned maul and road

**Rejected treatment.** Ollie preferred the original app icon's rich material
detail and found this flat mark and sparse backdrop worse. Continue with
[revision 04](../revision-04/README.md), which restores the original RPG style.

8 September 2026 · `ch-brand-exploration` · Concept revision requested by Ollie.

[Open the revised comparison](index.html).

## Requested correction

Ollie found the previous maul wonky: the handle appeared to emerge from the
weight head at an angle. He requested believable real-barbell proportions,
retaining the leather grip and strap, and a road running beneath the weapon in
the app icon. The request supersedes the earlier recommendation to omit a
literal road.

## Revised assets

- [App icon: maul and road](iron-road-icon-v3.png). The gold maul crosses a
  quieter bronze cobbled road, broad in the foreground and narrowing into the
  distance. The road remains behind the weapon.
- [Standalone aligned maul](aligned-maul-v3.png). A longer, slimmer straight
  bar, thin parallel weight plates, a modest centre collar, leather wrapping
  and a closed wrist strap.
- [Construction drawing](maul-construction.svg) and its
  [rendered reference](maul-construction.png). A geometric reference used to
  correct the generated perspective; not a separately approved production logo.

Both selected generated images are opaque 1254 × 1254 PNGs. They are versioned
concept sources; the installed iPhone and Watch asset catalogues are unchanged.

## How the geometry was corrected

The construction drawing places every plate centre and the shaft on the same
local `y = 500` axis. All plate ellipses use a 0.40 width-to-height ratio, with
their minor axes along the shaft and major axes across it. The entire rigid
object is then rotated by −40 degrees, so the plate faces' long axes remain
perpendicular to the projected shaft. The thinner plate sections and longer
lever restore more plausible barbell proportions.

The first generated revision combined that guide with the old emblem as a style
reference. It reproduced too much of the old plate orientation, so it was
rejected. The selected pass uses only the construction drawing, protecting the
weapon's shape while adding the road behind it. The generated contours follow
the corrected construction visibly; the raster is not claimed to be an exact
engineering projection or a pixel-identical copy of the SVG.

The SVG and its reference PNG were authored/rendered as a construction diagram.
The two finished raster concepts were edited with the built-in `image_gen`
tool. No CLI/API fallback or programmatic retouch of the user's bitmap was
used. [prompts.json](prompts.json) preserves both the rejected first attempt
and the final geometry-preserving prompts. Original generator outputs remain
in the generator's default directory; selected files are copied here.

## Review checks

The local review compares both assets at 60, 40 and 32 CSS pixels, with rounded
square, circular and square crops. The circular crop retains the weapon's head,
grip and strap. The road reaches the bottom edge deliberately, giving the icon
a foreground; the quiet road loses paving detail at the smallest sizes while
the brighter weapon remains the primary symbol.

Browser checks cover decoded images, mask toggles, keyboard activation, exact
small-preview sizes and no horizontal overflow at desktop and mobile widths.
The evidence image is [review-circle.png](review-circle.png). Installed device
appearance and final icon export remain later checks after a visual choice.

The roadmap is released to `branch` for this reviewable revision. The session
can publish the roadmap's master/Pages mirror but has no Claude Artifact tool
to refresh that separate preview.
