# Watch design and completion record

This is the permanent entry point for the accepted native Watch design. The
visual master, source artwork, specifications, implementation and native gallery
are committed to `master` through [PR #62](https://github.com/OlliePage/ironroad/pull/62).
They do not depend on retaining a developer worktree.

**September 13 launcher correction:** the app caps launcher text at `.xLarge`
so the accepted honeycomb and compact resource island remain visible at larger
system text settings. Detail screens keep normal text scaling. See the
[restoration and worktree audit](../../../docs/operations/2026-09-13-watch-design-restoration.md)
for the current evidence; the old gallery's stacked larger-text launcher is historical.

| Record | Purpose |
|---|---|
| [Interactive visual master](watch-master.html) | The screen-by-screen appearance target, including Ollie's accepted corrections. Download/open the HTML in a browser; its artwork and fonts are embedded. |
| [Completion tracker](../../../docs/product/2026-09-09-watch-native-implementation.md) | What each W0–W11 feature implements, its data source, and what is still missing. |
| [Native screen gallery](../../reviews/2026-09-09-watch-native-master/index.html) | 58 actual Simulator captures of the implemented views at 40 mm and 46 mm, including larger text and reduced motion. |
| [Physical device acceptance](../../../docs/operations/2026-09-09-watch-visual-device-acceptance.md) | Exact installed build, checks performed on hardware, their evidence and remaining hands-on checks. |
| [Screen contract](../../../docs/product/2026-09-09-watch-visual-contract.md) | Binding feature requirements, selected concepts and state/accessibility acceptance. |
| [Asset contract](../../../docs/art/2026-09-09-watch-assets.md) | Art fidelity, asset identity, provenance and export requirements. |
| [Delivery plan](../../../docs/superpowers/plans/2026-09-09-watch-visual-delivery.md) | Original feature breakdown and dependency order. Its historical unchecked tasks are not the current completion ledger. |

The [roadmap](https://olliepage.github.io/p-b34bad6f3a43/) records whether each
deliverable is designed, partially built, merged or proven live. Visual acceptance
is recorded as [AD-018](../../reviews/2026-09-09-watch-native-master/acceptance.md);
it does not imply unperformed device checks have passed.

For each subsequent feature, update the completion tracker and roadmap, and add
native/device evidence alongside the existing gallery. Update the visual master
when the accepted design changes. Keep all of those changes with the implementation
PR so the target, delivered result and remaining work stay together on `master`.

## Using the master

Open **[watch-master.html](watch-master.html)**. This self-contained file embeds
the artwork, browser-safe game font, eleven original concepts and nine revision-02 review images and twelve existing
native comparison captures. It makes no network requests or app-state writes.

The master contains sixteen linked destinations: Launcher, Home, Skills, Skill
detail, Level up, History, XP receipt, Energy, Move Points, Character stats, Recovery, Equipment,
Inventory, Item detail, Clue scroll and Settings. Select **See the whole app** for the overview
and real navigation chains. Each screen's inspector names its references,
existing implementation, new work, source art and data limits.

## What this file commits us to

- The selected visual compositions are concrete proposals against the accepted
  quality bar. Revisions should happen here and in the relevant acceptance rows.
- The real app uses the existing icons, proper production artwork, native text,
  live projections and actual controls. A screen bitmap is not implementation.
- Revision 02 uses a paper-doll illustration holding the exact
  weight-plate mace shown in its weapon slot and item detail. This is one static
  preview loadout; native exports now also include an unarmed state. Training-driven body appearance remains separate work.
- NavMap is explicitly a Move Point token candidate; the fuller moon scene,
  character still and scroll/casket artwork remain named production deliverables.
- Remaining data requirements stay visible: complete-day/week activity and
  training-driven appearance identity. Native journey and clue reads are implemented.
- Recent native comparisons are unmodified files from the inspected integration
  checkpoint. Their individual SHA-256/source paths are preserved beside them.

The five review corrections are applied: dark gold celebrations, paper-doll
equipment, a slim four-stat island, 28 inventory spaces and connection-focused
Settings. Dev/Prod and independent phone/server failure controls are above the
Watch. Force iPhone sync simulates pending/success/retry without network calls.

The sample skill levels sum to 151. Combat displays the existing Fitness result,
4; maximum HP is 20 + 4 × 4 = 36. The fixture is at full health with no fight.
 Chest moves from 13,250 to 14,500 XP; the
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

## New artwork

Both illustrations were made with built-in imagegen. The exact prompts and
reference lineage are checked in beside the assets:

- [Paper doll holding the mace](art/2026-09-09-paper-doll-mace.png) · [prompt](art/2026-09-09-paper-doll-mace.prompt.txt)
- [Hit-points heart](art/2026-09-09-hit-points-heart.png) · [prompt](art/2026-09-09-hit-points-heart.prompt.txt)

Native exports and their source hashes are recorded in the
[accepted asset manifest](../../reviews/2026-09-09-watch-native-master/asset-manifest.json).
AD-018 accepts the current native presentation. The first character draft remains
as provenance; its checkerboard is not used by the master.

## Evidence and specifications

- [Whole-app overview](previews/watch-master-overview.png)
- [Home](previews/watch-master-home.png)
- [Level up](previews/watch-master-levelup.png)
- [Equipment](previews/watch-master-equipment.png)
- [Inventory](previews/watch-master-inventory.png)
- [Settings](previews/watch-master-settings.png)
- [Second review references](2026-09-09-review-02/README.md)
- [40 mm with larger text](previews/watch-master-small-large-text.png)
- [Mobile browser](previews/watch-master-mobile.png)
- [Browser check](previews/browser-check.json)
- [Preserved source references](2026-09-09-reference-contract/README.md)
- [Product contract](../../../docs/product/2026-09-09-watch-visual-contract.md)
- [Production asset contract](../../../docs/art/2026-09-09-watch-assets.md)
- [Feature delivery plan](../../../docs/superpowers/plans/2026-09-09-watch-visual-delivery.md)

Current visual acceptance is recorded as AD-018. The completion tracker and
physical acceptance record retain the uncompleted data and device requirements;
new features still need their own native evidence.
