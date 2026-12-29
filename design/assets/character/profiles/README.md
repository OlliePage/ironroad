# Bake profiles

A profile is Appendix E of `docs/character/character-contract.md`, plus one
optional extension. Loaded and validated by
`tools/character/ironroad_bake/profile.py`.

## The `clips` extension

Appendix E does not define a `clips` field. `equipment.json` sets
`"clips": ["idle_stand"]` to restrict the bake to that one named clip instead
of every registered clip: the equipment screen shows a still turntable, not
the whole animation set, and journey-profile bakes are already the expensive
ones (see the design's "Demo set"). §11.4 makes a bake profile's exact
contents a product decision, so this is an allowed extension: it is read only
by `ironroad_bake`, ignored by nothing the contract itself defines, and
documented here rather than silently assumed.

## `frames.stride` and markers

A stride of `s` samples a clip's frames `0, s, 2s, ...`, and always adds
every marker frame (`contract.CLIPS[...].markers`) and, for a `once` clip,
its last frame (the clip holds that pose once reached). This is what
`ironroad_bake.profile.sampled_frames` implements: camp props change socket
at a marker frame (§8.6), so that exact frame must exist in the atlas even
when the stride alone would skip past it.

## The two shipped profiles

`journey.json`: 8 yaws from 180 by 45 degrees, elevation 20, 64 px/m,
stride 2, every clip. This is the world-map and walking view (D2 in the
design).

`equipment.json`: 8 yaws from 0 by 45 degrees, elevation 10, 160 px/m,
stride 2, restricted to `idle_stand` via the `clips` extension above. This is
the equipment-screen turntable, the largest view (D2).
