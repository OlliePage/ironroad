# Watch lamp ritual plates

The Watch lamp ritual (`WatchLampRitualScreen.swift`) draws two plates from the
approved concept package, `design/concepts/items/2026-10-03-lamp-ritual/`. The
iPhone copies live in the iOS-only `app/sources/iOS/RoadwardenAssets.xcassets`, which
the Watch target does not include, so Watch-sized copies live in
`app/sources/watchOS/LampRitualWatch.xcassets`. Only the Watch target includes that
catalogue (`app/project.yml` adds `app/sources/watchOS` to the Watch app alone; the iOS app
and widget take only `WatchArt.xcassets` from this folder), so the shared asset
names never collide.

| Asset name | Shipped file | Pixels | Alpha | Bytes | SHA-256 of shipped file |
|---|---|---|---|---|---|
| `LampRitualStone` | `LampRitualStone.imageset/LampRitualStone.jpg` | 422 × 514 | none (opaque) | 35,714 | `c6f0dec237aff581b9d268be39a6afef3be9bac556fd96512cf00b46890e147c` |
| `LampRitualRewardLight` | `LampRitualRewardLight.imageset/LampRitualRewardLight.png` | 490 × 776 | 256-colour palette with alpha | 71,870 | `157a2f019105b19bf7a78fcb552ca1f49253d62b3ee962c775a5a48d0dd61359` |

## Sources and provenance

| Asset name | Repository source | Source SHA-256 | Prompt sidecar |
|---|---|---|---|
| `LampRitualStone` | `design/concepts/items/2026-10-03-lamp-ritual/source/stone-background.png` (851 × 1849 RGB) | `ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5` | `design/concepts/items/2026-10-03-lamp-ritual/source/stone-background.prompt.txt` |
| `LampRitualRewardLight` | `design/concepts/items/2026-10-03-lamp-ritual/source/reward-light.png` (851 × 1849 RGBA) | `3f67cd201a9336b8e26814c103f8a44fae8082ce8b9b2133aabfdb726dc6faf1` | `design/concepts/items/2026-10-03-lamp-ritual/source/reward-light.prompt.txt` |

The wider generation record is `design/concepts/items/2026-10-03-lamp-ritual/PROVENANCE.md`.

## Export choices

The approved Watch frames (`source/render.cjs`, the `watch` branch) stretch the
stone to the full 205 × 251 pt canvas and the light to 245 × 388 pt; both
squash the tall masters. The shipped files are those stretched frames at 2×
(the Ultra 3 canvas is 211 × 257 pt, so the stone is cut at 422 × 514), resized
with Pillow's Lanczos filter. The stone is opaque and re-encoded as JPEG
quality 88. The light is quantised to a 256-colour palette PNG with alpha (Pillow fast-octree, Floyd–Steinberg dither), which keeps its glow and motes at 72 KB instead of 415 KB. The screen darkens
the stone with `#090b08` at 0xBB alpha in code, as the render does, rather than
baking that into the file. The bronze perimeter rail is part of the stone plate;
do not draw a second border over it.
