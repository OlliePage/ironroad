# Loot casket: closed state and separate lid still needed

Follow-up brief for the art chat, 28 September 2026. Ollie approved the lit
open and lidless casket as the canonical loot casket (AD-038;
`design/items/approved/loot-casket-v1/`). The app now shows that art, but two
pieces of matching art were not delivered, and the app is standing in for
them with older plates. This brief says exactly what is missing and why.

## How the app uses the casket today

The Roadwarden reveal (`RoadwardenCasketRig` in
`app/sources/iOS/PhoneRoadwardenArtwork.swift`, shown in a 300 pt square, and reused
by the diary reward chest) hands over from the older closed plate
`RoadwardenCasketClosed` to `RoadwardenCasketOpenLit` between 30% and 60% of
the opening. It cuts the lid out of the open master along a straight seam from
(0, 420) to (1254, 671) in master pixels and swings it only the last 24° down
to its painted open pose about a pivot at (727, 564), on the axis
(1, 0.16, 0), with light perspective. Reduce Motion shows the open master at
once with no swing.

The workout's sealed casket (`PhoneDropCasketIcon`, 29 pt in the log and bag,
54 pt in the reveal) shows the older closed plate while sealed and
`RoadwardenCasketBaseLit` once opened. It has no animation.

## What was measured (overlays in `design/reviews/2026-09-28-loot-casket/`)

- The lit open master is a lighting-only edit of the old open plate: the
  silhouettes agree to an intersection-over-union of 0.995 for the body and
  0.993 for the lid, with no offset. The reveal's seam, pivot and scale needed
  no change.
- The older closed plate is a separate drawing of the same casket. Its front
  body agrees with the canonical body to 0.966, but it sits about 18 px left
  and 6 px low, so the buckle, corner caps and rivets ghost during the
  crossfade. It is the closest closed art available and is used for now.
- The older lidless base and its separate lid, which the drop icon used to
  stack, are a different drawing: steeper perspective, a central round rivet
  instead of the hanging buckle, and a body that agrees with the canonical one
  only to 0.846 (0.914 across the lower front). They are no longer shown
  anywhere, because opening would have swapped one casket for another.
- About half of the new glow's alpha lies above the seam, so the reveal
  rotates that part of the halo with the lid for the first half second.

## What to deliver

Derive everything from the two approved masters. Keep the 1254 × 1254 canvas,
camera, scale and body registration, and keep the body pixels identical to
the masters' shared body (`provenance/shared-body-mask.png`) wherever they
are visible. Transparent background, real partial alpha, no text or ground.

1. **Closed state** (`RoadwardenCasketClosedCanonical`, suggested name). The
   canonical body with its lid shut, the lid's straps, rivets, end discs and
   hinge barrels matching the open master, and the hasp meeting the same
   hanging brass buckle. No gold light, or at most a thin warm line at the
   lid's seam. This replaces `RoadwardenCasketClosed` in both the reveal and
   the drop casket, and removes the 18 px ghosting.
2. **Lid layer, open pose.** The open master's lid alone on its own canvas, in
   exactly its master position, with the warm bounce light on its inner face,
   and the back rim and opening that the lid hides in the master painted in
   underneath on a separate body layer. The current cut along a straight seam
   takes some rim pixels with the lid and leaves none behind it.
3. **Lid layer, closed pose**, registered on the closed body, and ideally two
   or three intermediate poses (about 20°, 45° and 70° open). A painted open
   lid turned in perspective by the app never produces a true closed
   silhouette, so the app can only run the swing over its last part; the
   intermediate poses would let the whole opening be drawn.
4. **Glow layer.** The halo and sparkles from the open and lidless masters as
   their own alpha layer, so the light can rise out of the opening without
   turning with the lid.
5. **The hinge.** The pixel coordinates of both hinge barrels' centres in the
   master canvas (the app currently uses (727, 564) on the axis (1, 0.16, 0);
   the barrels sit near (485, 500) and (995, 610) by eye).

Export each at the same sizes as the approved pair, directly from its master,
and record prompts, provenance and checksums as in `loot-casket-v1`. A Watch
rendition is not needed yet: the Watch shows its inventory glyph, not the
casket.
