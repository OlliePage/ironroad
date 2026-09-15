# Iron Road icon rollout validation

8 September 2026 · Xcode 26.6 (17F113) · `sh-brand-icon`

- The canonical source hash equals the owner-approved revision 05 source.
- iPhone and Watch catalogue PNGs are identical, opaque and 1024 × 1024.
- The selected companion sources are opaque 1254 × 1254 PNGs on charcoal.
  Visual review checked straight bar construction, complete plates/grip/strap,
  absence of the discarded checkerboard, and legibility in the gallery.
- `scripts/regenerate-project.sh --check` passes, including its five existing
  generator tests. No Xcode project or scheme change is needed for this icon.
- `./scripts/test.sh` passes: **1,816 tests in 205 suites**.
- Both Release simulator compile gates pass, with `CODE_SIGNING_ALLOWED=NO`:
  `Ironroad` for generic iOS Simulator (including its embedded Watch app), and
  `IronroadWatch` for generic watchOS Simulator.
- The built Info.plists select `AppIcon` and `WatchAppIcon` respectively;
  `assetutil --info` confirms the corresponding 1024 × 1024 renditions inside
  both compiled `Assets.car` files. The emitted iPhone `AppIcon60x60@2x.png`
  was visually inspected and contains the approved Iron Road artwork.
- The brand gallery loads all 15 images without script errors. Playwright
  checked both crop controls, a 1320 px desktop viewport and a 390 px mobile
  viewport with no horizontal overflow. [brand-sheet.png](brand-sheet.png)
  is the desktop browser capture. Local links are checked against disk.
- No current tracked PNG remains byte-identical to the old shipped icon.
  At this September 8 checkpoint, historical research and the explicitly
  archived original source remained. The lettered original was subsequently
  removed from the current tree on September 13; Git history retains it.

These builds verify the compiled assets, not an installation on physical
devices. Existing device installs receive the new artwork when the updated
app is installed. No backend release is needed for app icon assets.

The roadmap is published to its master/Pages mirror. The separate Claude
artifact is unavailable because this session has no Artifact tool.
