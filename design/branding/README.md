# Iron Road — approved icon and brand kit

Ollie approved the rich revision 05 icon on 8 September 2026 and asked for it
to become the app icon everywhere, with companion renders for other uses.

Open [the interactive brand preview](index.html) or [the brand sheet](brand-sheet.png).
The preview compares all three treatments at 60, 40 and 32 CSS pixels, offers
square/rounded/circular crops, and includes an example header and the material
palette.

| Asset | Use | Download |
| --- | --- | --- |
| Approved rich icon | iPhone, Watch and app notification identity | [1254 px source](../app-icon-source.png), [1024 px export](exports/iron-road-icon-1024.png) |
| Painted maul | Larger companion brand artwork on charcoal | [1254 px](iron-road-maul-painted.png), [512 px](exports/iron-road-maul-painted-512.png), [256 px](exports/iron-road-maul-painted-256.png), [128 px](exports/iron-road-maul-painted-128.png) |
| Gold maul | Compact companion emblem and dark brand headers | [1254 px](iron-road-maul-gold.png), [512 px](exports/iron-road-maul-gold-512.png), [256 px](exports/iron-road-maul-gold-256.png), [128 px](exports/iron-road-maul-gold-128.png) |

All sources and exports are opaque square PNGs. The companion artwork has a
charcoal background; the gallery supplies the preview masks. The gold emblem
is raster artwork, not a vector master. The header example uses live Georgia
serif text beside the emblem; the app icon retains its approved illustrated
gold lettering. Companion renders do not replace either installed app icon.

## Propagation

`design/app-icon-source.png` is a byte-for-byte copy of the approved
`revision-05/iron-road-rpg-icon-v5.png` from commit `1f1c574` on
`codex/iron-road-brand-concepts`. Its SHA-256 is
`105c9dd5942bb8b0e463d79741f3ba082867b8e3d3d7c2ea87cb6986a05caa58`.

Both Xcode catalogues use an identical opaque 1024 × 1024 export:

- [iPhone AppIcon](../../app/sources/Shared/SkillAssets.xcassets/AppIcon.appiconset/AppIcon.png)
- [WatchAppIcon](../../app/sources/Shared/SkillAssets.xcassets/WatchAppIcon.appiconset/WatchAppIcon.png)

The existing `project.yml` and generated Xcode project already name these
catalogues. Xcode derives the platform renditions. Notification mockups link
directly to the iPhone catalogue, so they follow this change automatically.
The repository README and app documentation point to this kit. Historical
research and gameplay equipment sprites retain their own artwork. The retired
lettered icon source was removed from the current tree on 2026-09-13; Git
history retains the original. The unlettered [skill study](../research/skill-logo-study.png)
remains available under its descriptive filename.

Reproduce the app and companion size exports on macOS with:

```sh
bash scripts/export-brand-assets.sh
```

This resamples the saved sources with `sips` and copies the approved app export
into both catalogues. It does not generate new artwork. The versioned rich
source remains the visual authority.

## Generation and validation

The app icon is the previously approved output, with no further generative
edit. The companion renders were made using built-in `image_gen`, with no
CLI/API fallback. [Initial prompts](prompts.json) and the
[final background correction prompts](companion-background-prompts.json)
record the exact requests. Initial outputs had a drawn checkerboard and were
discarded; the final companion assets use clean charcoal backgrounds and make
no transparency claim. Selected outputs were copied from the generator's
default directory into this kit.

Validation is recorded in [validation.md](validation.md). The roadmap node is
`sh-brand-icon`; exploration history remains under `ch-brand-exploration`.
