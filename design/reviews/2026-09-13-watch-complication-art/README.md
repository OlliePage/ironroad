# Watch complication token art · September 13, 2026

Ollie rejected build 1341’s tiny icon/value/name stacks and the opaque coin silhouette. This revision makes the circular Kinetics complication a complete coin whose denomination is the live balance. Fitness and Energy retain the established weapon and boot, with larger values and no repeated metric names. Names remain in the picker and accessibility descriptions.

Open [the native-size gallery](index.html) to compare 34-, 40- and 44-point slots, colour, accented and Always On environments, plus zero, unavailable and large balances. All PNGs are native SwiftUI ImageRenderer exports from the shipping view on watchOS Simulator 26.5. They use fixture readings, not account data. Black backgrounds are explicit: transparent white artwork can appear as a filled disc when viewed against white.

The colour coin uses concentric metal shading, a lit edge, spaced mint marks and a raised denomination. Its tinted counterpart encodes the rim, mint marks and number in alpha and leaves most of the field transparent. Core Graphics rasterizes the complete coin to 88 pixels; existing sprites remain bounded to 56 pixels. Full-colour Always On switches to the dimmed outline as well. The face controls its final tint. Native exports exercise the rendering environment but do not replicate every watch face’s compositing, placement or caching.

The accessory families retain their routes and reading semantics. Rectangular slots retain Energy/next-coin progress where room permits; circular and corner slots use the token; inline slots use a symbol and value. The small stale clock and full spoken timestamp remain. No data source, award, balance calculation or refresh policy changes.

## Verification

- Native Watch suite: **91 tests / 8 suites passed**. Shared Swift suite: **2,099 tests / 241 suites passed**. Both Release app compile gates passed, including checks after the merge. Full logs are listed in `verification.json`.
- The rendering checks compare visible pixels for different readings in full colour, accented and luminance-reduced modes. The tinted coin also has a dedicated alpha regression: denomination changes must change its mask, shading must retain multiple levels, and more than half the token must remain faint or transparent.
- Exports include zero, missing and compact large balances at three sizes. The included contact sheets also cover rectangular and inline families and stale readings.
- PR #86 merged as `c358f3e1bdd9ca834ca599dddcff7343cca2f6ae`. `make update-watch` installed and independently verified **0.1.0 (1363)** on the physical Watch; both embedded profiles include that Watch and Apple accepted the native update notice. Installation completed at 20:49:36 UTC. These exports do not establish physical face acceptance; Ollie’s actual tinted face is the final appearance check.
