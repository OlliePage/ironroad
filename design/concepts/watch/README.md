# Watch design master

Open **[watch-master.html](watch-master.html)**. This self-contained file embeds
the artwork, browser-safe game font, eleven original concepts and twelve existing
native comparison captures. It makes no network requests or app-state writes.

The master contains fourteen linked destinations: Launcher, Home, Skills, Skill
detail, Level up, History, XP receipt, Energy, Move Points, Recovery, Equipment,
Inventory, Clue scroll and Settings. Select **See the whole app** for the overview
and real navigation chains. Each screen's inspector names its references,
existing implementation, new work, source art and data limits.

## What this file commits us to

- The selected visual compositions are concrete proposals against the accepted
  quality bar. Revisions should happen here and in the relevant acceptance rows.
- The real app uses the existing icons, proper production artwork, native text,
  live projections and actual controls. A screen bitmap is not implementation.
- The Home/equipment portrait is a CSS-framed view of the accepted painterly
  style anchor. It is not a current-player portrait export or a finished asset.
- NavMap is explicitly a Move Point token candidate; the fuller moon scene,
  character still and scroll/casket artwork remain named production deliverables.
- New data requirements stay visible: Watch journey reads, complete-day/week
  activity, current clue rules/copy and actual appearance identity.
- Recent native comparisons are unmodified files from the inspected integration
  checkpoint. Their individual SHA-256/source paths are preserved beside them.

The sample skill levels sum to 151. Chest moves from 13,250 to 14,500 XP; the
shared curve puts level 30 at 13,363 and level 31 at 14,833, so the displayed
remaining XP is 333. These are illustrative layout values, not a captured Hevy
workout or live account. Energy uses the existing `moonRestoration` fixture:
100 − 39 + 27 = 88. The 12 Move Points and the clue condition are illustrative.
They do not define a new scoring or quest rule.

## Edit and rebuild

`watch-master.source.html` is the readable source. The stable review artifact is
`watch-master.html`; regenerate it rather than hand-editing embedded image data:

```sh
python3 tools/design/build_watch_master.py
python3 tools/design/build_watch_master.py --check
```

The builder reads the repository's source assets and the pinned reference copies.
It deliberately reuses the browser-safe font from the September 8 navigation
preview; the app's original TTF is unchanged. No package installation is required
to build or open the master.

Browser verification requires Node, Playwright and installed Google Chrome:

```sh
WATCH_MASTER_PLAYWRIGHT_MODULE=/absolute/path/to/playwright \
  node tools/design/check_watch_master.cjs
```

This session used `/tmp/ironroad-queue-browser/node_modules/playwright`. The
script also supports ordinary `require('playwright')` if it is installed in the
environment. It runs local HTML only, checks the actual routes and image/font
decoding, and saves browser screenshots plus a machine-readable report in
`previews/`. These are not native watchOS screenshots.

## Evidence and specifications

- [Whole-app overview](previews/watch-master-overview.png)
- [Home](previews/watch-master-home.png)
- [40 mm with larger text](previews/watch-master-small-large-text.png)
- [Mobile browser](previews/watch-master-mobile.png)
- [Browser check](previews/browser-check.json)
- [Preserved source references](2026-09-09-reference-contract/README.md)
- [Product contract](../../../docs/product/2026-09-09-watch-visual-contract.md)
- [Production asset contract](../../../docs/art/2026-09-09-watch-assets.md)
- [Feature delivery plan](../../../docs/superpowers/plans/2026-09-09-watch-visual-delivery.md)

The programme's native gates, independent art critique and concrete visual
acceptance are still required before any new Watch feature is called complete.
