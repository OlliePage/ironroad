# Reward objects in the app

Ollie's follow-up: focus on objects and show how the Reward Relics would look inside Ironroad. These two images are **generated placement mockups based on current app sources**, not native screenshots or completed integration. None of the illustrated choices is newly approved.

[Open the objects-only comparison](objects.html).

## In the bag

![Five reward objects beside the existing coins and Barbell in the 28-slot bag](04-rewards-in-inventory.png)

The preview keeps the current five-tab navigation, stone/bronze shell, four-column/seven-row bag, stats strip and lower navigation. The two bottles occupy the last two slots in row one; the three fragments sit beneath them. Seven occupied slots comprise the existing coins and Barbell plus the five rewards. Quantities are illustrative.

The source screenshot's Barbell menu was removed by imagegen to reveal the grid. It is a reconstruction, not a pixel-exact edit or proof of the current installed build. The unobscured older screenshot was a grid reference only; the newer five-tab shell remains the reference for chrome.

The concept-board backgrounds and labels disappear: each item is an isolated shape against the existing bag cell. At this scale the broad green bottle and angular amber phial separate well. Frame/tablet/palette silhouettes also differ, but small cracks and engraved lines need simplification in the actual icon exports. The existing bag-art path has 7-point padding; final optical scale depends on export bounds and the live layout.

## When opened

![Preservation Potion shown in the current simple Bag detail layout](05-preservation-item-detail.png)

`Apps/iOS/PhoneBagItemDetail.swift` supplies a Bag navigation title, Done button, item name, a 240-point-high art area, quantity and “Stored in your bag.” The generated preview follows that information hierarchy and warm dark palette. Its typography and exact spacing are illustrative: native title/body styles must come from SwiftUI rather than being copied from generated text. The 240-point figure is the current source layout, not a measured dimension in this image.

The close view lets the glass, bent wire and wear carry the character. No new effect, rarity, level, drink/mix action or invented stat has been added. The five reward IDs already exist; this is an art-placement proposal.

## What I would prepare next

1. Keep consistent object scale and genuine transparency, with no board background baked into each icon.
2. Export a readable small variant for the bag and a larger variant for detail; retain the same identity and silhouette.
3. Simplify fragment micro-detail and compare each item against the actual dark cell at native scale, including grayscale.
4. Integrate only after selecting the desired silhouettes, then verify real phone/Watch rendering and edge quality. Generated mockups do not establish that acceptance.

Built-in imagegen outputs: inventory **851 × 1849**, detail **851 × 1848**. Exact prompts and ordered references are in the same-name `.prompt.txt` files; actual file/prompt hashes are in [manifest.json](manifest.json). The generator's requested dimensions were approximate; these are the real outputs. Both files live on the SSD, with compatible source-tool symlinks and unchanged approved anchors.
