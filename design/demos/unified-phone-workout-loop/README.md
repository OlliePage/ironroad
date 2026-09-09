# Ironroad phone workout loop

Open [the review gallery](index.html) or [the full Skills capture](skills-empty.png).

These are actual native iPhone Simulator captures from the signed Debug working
tree on 9 September 2026, before the final source commit. They show the single
`PhoneRootScreen` with Ironroad's existing stone frame, side pillars and eight
tabs across the top and bottom rails: Skills, Quests, Inventory, Worn Equipment,
Map, Home, Adventure Log and Settings.

The isolated empty QA profile has total level 15, with all fifteen skills at
their starting level. “Waiting for your workout progress.” correctly indicates
that this screen has no successful workout-progress read. Inventory shows the
same shell with no items loaded. These captures do not show an imported workout
or establish a successful equipment read, server sync, live Fly or physical-device
proof.

Both unmodified, credential-free 1206 × 2622 PNGs come from
`/tmp/ironroad-unified-phone-grid.xcresult`, whose filtered summary confirms
1 passed test, 0 failures and 0 skips:
`IronroadUISmokeTests/testGridsUseThePanelHeightAndAllSkillsRemainReachable()`.
They were exported with `xcresulttool`, inspected and copied byte-for-byte.
The on-screen clock reads 20:13. Skills uses the updated 84 pt minimum row and
132 pt status reserve; all fifteen skill cells are visible in the first viewport.
The earlier 19:55 image with the smaller grid has been replaced.

- `skills-empty.png`: attachment **Full skills**,
  `AB3A3D69-C5A1-4C2D-B080-158632199614.png`;
  SHA-256 `f7150f78be61c581f0fdca13329a3e1a92a98c286b0cd785b6c098e4579960da`.
- [inventory-empty.png](inventory-empty.png): attachment **Full inventory**,
  `3AC0915B-B118-4906-AEE7-CA0BFA381DAE.png`;
  SHA-256 `b2d62037813a3e94acb929528081e06e51e5732e5e346f142a56f2e42aba6139`.

Exports are retained in `/tmp/ironroad-unified-phone-grid-attachments/`.

Configured Stats 151, canonical results and saved workout-history captures will
be added after inspection of the configured acceptance result bundle. The final
source commit and gate evidence are pending. No mockups or generated artwork are
included here.
