# Lamp ritual plates

The lamp ritual uses two generated plates from the approved concept package,
`design/concepts/items/2026-10-03-lamp-ritual/`. Both live in
`app/sources/iOS/RoadwardenAssets.xcassets`, which the iOS app target already
includes through its `app/sources/iOS` source path, so the Watch and the extensions do
not carry them. They load by asset name only; nothing reads a workstation path
at runtime.

| Asset name | Shipped file | Pixels | Alpha | Bytes | SHA-256 of shipped file |
|---|---|---|---|---|---|
| `LampRitualStone` | `LampRitualStone.imageset/LampRitualStone.jpg` | 851 × 1849 | none (opaque) | 221,487 | `57f37608ccce30c70da4ec84511255aa169c4cfdded64a9aa148045293072f3c` |
| `LampRitualRewardLight` | `LampRitualRewardLight.imageset/LampRitualRewardLight.png` | 851 × 1849 | RGBA | 1,549,706 | `3f67cd201a9336b8e26814c103f8a44fae8082ce8b9b2133aabfdb726dc6faf1` |

## Sources and provenance

| Asset name | Repository source | Source SHA-256 (from `source/asset-manifest.json`) | Prompt sidecar |
|---|---|---|---|
| `LampRitualStone` | `design/concepts/items/2026-10-03-lamp-ritual/source/stone-background.png` (851 × 1849 RGB, 1,900,452 bytes) | `ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5` | `design/concepts/items/2026-10-03-lamp-ritual/source/stone-background.prompt.txt` |
| `LampRitualRewardLight` | `design/concepts/items/2026-10-03-lamp-ritual/source/reward-light.png` (851 × 1849 RGBA, 1,549,706 bytes) | `3f67cd201a9336b8e26814c103f8a44fae8082ce8b9b2133aabfdb726dc6faf1` | `design/concepts/items/2026-10-03-lamp-ritual/source/reward-light.prompt.txt` |

The wider generation record is `design/concepts/items/2026-10-03-lamp-ritual/PROVENANCE.md`
and `source/generation-prompts.json`. The manifest records the masters under
their original scratch paths; the files in `source/` carry the same hashes.

## Export choices

Both plates ship at the master size, which is the ceiling. On the 402 × 874 pt
reference the render draws the stone at 402 × 802 pt and the light at about
478 × 820 pt, so even the masters are only about 2× on a 3× phone; scaling down
further would soften the stone's mortar lines and the light's motes.

- **Stone** is opaque, so it is re-encoded as a baseline JPEG at quality 88
  (Pillow, `optimize=True`). That cuts it from 1.9 MB to 0.22 MB with no
  visible change to the noisy stone texture. Its hash therefore differs from
  the master's. The bronze perimeter rail is baked into this plate; do not draw
  a second native border over it.
- **Reward light** needs its alpha channel, so it ships as the untouched master
  PNG (hash identical to the manifest). Its near-transparent rim holds red and
  green colour values at alpha 1–12/255; they composite to nothing but show up
  if the PNG is viewed without its alpha.

Both image sets are single universal images. Display them with
`.resizable()` and an explicit frame, never at their intrinsic point size.
