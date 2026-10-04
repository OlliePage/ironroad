# Lamp ritual — concept render provenance

Created 3 October 2026 for owner design review. These are composited concepts, not runtime screenshots or implementation evidence. No repository changes or commits were made.

## Generator and assembly

Built-in OpenAI image_gen generated two atmospheric layers. The tool does not expose its underlying image-model identifier; no model name is inferred. The generated masters are 851 × 1849 pixels. Node.js with @napi-rs/canvas and sharp composited the requested output canvases; no image CLI or paid API fallback was used.

The real lamp and skill images were never repainted or recoloured. Alpha bounds above 12/255 were used to remove empty source margins; source pixels inside those bounds were retained. Lamps were proportionally resampled and, in hold/reveal states, rotated. Skill icons use nearest-neighbour sampling only. Glow sits behind assets, not over their pixels. Inventory uses the supplied existing capture as its exact shell/item composite, scaled to the requested canvas, with a highlighted lamp stack and the specified menu overlaid. Its depicted values are retained from the supplied reference, not fetched from an account.

## Deliverables and verification

Twelve PNGs: seven iPhone frames (including Reduce Motion) at 1206 × 2622; four Watch frames at 410 × 502; one 3840 × 2220 overview. Pixel dimensions and hashes were verified programmatically. Visual inspection covered the board, choose, hold, edge, reward and Watch unreachable states. Independent visual review prompted correction of a missing star glyph and a brighter, screen-filling reward wash. Repository art validation reported “art pipeline: all rows pass”; that validates existing repository assets, not a native app implementation of these concepts.

## Deliberately authored or approximated elements

- Stone plate and reward-light stream: generated layers, based on the real inventory materials and the documented white-gold casket treatment. They are not shipped assets.
- Panels, bevels, progress bars, halo gradients, buttons, pagination dots, status chrome, and the four-point level star: deterministic Canvas shapes based on inspected app styling.
- iPhone glyph in W4: drawn bronze outline in the app palette; not an emoji or a sourced app asset.
- RuneScape font is used for game text. Unsupported punctuation (×, · and …) uses SF fallback to avoid missing glyphs; the star is drawn. Phone body copy uses SF, Watch body copy uses SF Compact.
- The existing menu implementation currently offers Rub / Examine / Cancel; the requested render intentionally follows the brief's Rub / Examine / Drop.
- Frame 6 follows the approved HTML's explicit 33% green current progress plus a 2% gold contribution, totalling 35%; the prose brief's “bar at 33%” can also be read as the total. This interpretation is recorded for review.
- The result bar uses the brief's illustrative near-empty 3%. No XP maths or game balance claim is implied.
- Generated source plates were resampled to the output canvases. The final PNG dimensions are native target dimensions; the backgrounds are not native-resolution image-model generations.

## Exact image-generation prompts

### Reward-light layer

Use case: ui-mockup supporting VFX asset. Generate a premium illustrated white-gold magical reward-light overlay on a TRANSPARENT BACKGROUND, tall portrait aspect 1206:2622. This is ONLY the light layer for an existing dark stone and bronze RPG phone UI; all lamps, exact original pixel skill icons, panels and typography will be composited afterwards. NO lamp, NO objects, NO characters, NO text, NO UI, NO frame, NO smoke, NO coins, NO stars, NO confetti. Composition: a brilliant but softly feathered white-gold source at 50% horizontal and 29% vertical, short elegant slow-looking radial shafts through warm amber haze, a delicate curved flowing stream of luminous warm-white motes descending to a smaller warm glow at 50% horizontal and 74% vertical. Warm buttery white centre #fff6d6, rich yellow-gold #ffe93f, restrained amber #c88529 falloff. Sophisticated atmospheric volumetric game VFX, painterly edges with ultra-fine light dust, strong luminous depth, no hard boundaries, no giant opaque white blob. Leave top 12% and bottom 12% clear and central 46%-60% area relatively quiet to retain legibility of +412 XP. The alpha must softly fade to genuine transparency at the edges. Beautiful, polished, restrained game reward effect.

### Stone background layer

Use case: ui-mockup supporting background plate. Generate ONLY a text-free background plate for the supplied Iron Road phone app reference. Portrait aspect 1206:2622. Match reference's subdued illustrated dark charcoal-olive medieval stone masonry, hand-painted game texture, warm bronze details, rich depth. NOT photoreal, NOT a new app interface. We will composite exact original app UI, lamp art and fonts on top. Keep the wall dark, readable, restrained; worn large stone blocks around outer edges, a quiet dark centre, subtle weathered bronze perimeter rail inset about 4% and running from 8% to 95% of canvas. No ornamental motifs, no emblems, no gear, no weapon racks, no furniture, no flame, no items, no lamp, no text, no buttons, no symbols, no UI, no logo, no device. Upper third: subtle soft pool of warm amber bounced illumination centred at x50% y29%, with gentle vignetting. Lower two thirds much darker with masonry texture barely visible behind future cards. Base #141109 with cool olive charcoal stone, restrained bronze #8B6A35 and warm dark bevel #171109. Be faithful to the real app reference's tactile dark stone rather than fantasy poster ornamentation. Fill the entire canvas, straight-on orthographic surface, no perspective room.

The stone generation used this visual reference: /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-slot-art-proportions/iphone-inventory.png. The light generation had no image input.

## Fonts

- /Users/olliepage/Developer/ironroad/Apps/Shared/Fonts/runescape_uf.ttf
  SHA-256: 4fd8115952dac02eb3b32a340e7c47c6388b1017669442ed80f9c4aae2dbf25c
- /System/Library/Fonts/SFNS.ttf
  SHA-256: 44890958f3e0b997028121ed7c7a789f3f5cce227c7a93ce8f86ec0db26da571
- /System/Library/Fonts/SFCompact.ttf
  SHA-256: 044376cb245cb5cdd5c027c22e2854acfe648a2c8e885ecc4a12fdd84df88fee

## Frame-to-source manifest

### lamp-ritual-iphone-1-inventory.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/it-slot-art-proportions/iphone-inventory.png
  SHA-256: f7cd7a28b88349692b34b5adca8b0099d9693ad9a5769b8510c13719c5312cee

### lamp-ritual-iphone-2-choose.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesser.imageset/RoadwardenLampLesser.png
  SHA-256: 9c1b0dc75215c25dd9bd520a71fd616567c49561d05b7423625bae7eb9efd161
  Alpha trim: {"left":260,"top":416,"width":741,"height":444}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillChest.imageset/SkillChest.png
  SHA-256: d4eb4d5322e2236684a9e3f22e42047d029c8e95ee9e367720f0ff9057abb04f
  Alpha trim: {"left":23,"top":16,"width":210,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillBack.imageset/SkillBack.png
  SHA-256: 31747ce7188950f2d6aa42e4a4ed5681644a6b061d16e46d6203214374f74dd5
  Alpha trim: {"left":16,"top":36,"width":224,"height":184}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillShoulders.imageset/SkillShoulders.png
  SHA-256: 37aac1304859276f8d05ccf0b4e74311d0d2930192f7fb34f197265f017b63f4
  Alpha trim: {"left":37,"top":16,"width":181,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillCore.imageset/SkillCore.png
  SHA-256: a14de4d881acdf3437e7de222883fe6d33e661b6d1edbad7f664f4e407d246ef
  Alpha trim: {"left":29,"top":16,"width":197,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillFlexibility.imageset/SkillFlexibility.png
  SHA-256: ab2cdeac4e39ab9a402ccf559362b3787327d9f8e0bcb82f7bc8ee01edfec8ac
  Alpha trim: {"left":25,"top":16,"width":206,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillEndurance.imageset/SkillEndurance.png
  SHA-256: fe298e08150e88ec5ad94d19c11deeadcf8ff0725c1f46f1e52d5230542afb61
  Alpha trim: {"left":16,"top":29,"width":224,"height":198}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillGlutes.imageset/SkillGlutes.png
  SHA-256: 5205088853525982159c5d4ecfcb6b750239f07e7d6117d556e26cda330774c5
  Alpha trim: {"left":34,"top":16,"width":187,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillPrayer.imageset/SkillPrayer.png
  SHA-256: 97b99931039bb33061c2d0042ad63e6a084bfdf0c6b300f79c7a31c7eccab6ca
  Alpha trim: {"left":25,"top":16,"width":205,"height":224}

### lamp-ritual-iphone-3-hold.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesser.imageset/RoadwardenLampLesser.png
  SHA-256: 9c1b0dc75215c25dd9bd520a71fd616567c49561d05b7423625bae7eb9efd161
  Alpha trim: {"left":260,"top":416,"width":741,"height":444}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillChest.imageset/SkillChest.png
  SHA-256: d4eb4d5322e2236684a9e3f22e42047d029c8e95ee9e367720f0ff9057abb04f
  Alpha trim: {"left":23,"top":16,"width":210,"height":224}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillBack.imageset/SkillBack.png
  SHA-256: 31747ce7188950f2d6aa42e4a4ed5681644a6b061d16e46d6203214374f74dd5
  Alpha trim: {"left":16,"top":36,"width":224,"height":184}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-iphone-4-light.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/reward-light.png
  SHA-256: 3f67cd201a9336b8e26814c103f8a44fae8082ce8b9b2133aabfdb726dc6faf1
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesser.imageset/RoadwardenLampLesser.png
  SHA-256: 9c1b0dc75215c25dd9bd520a71fd616567c49561d05b7423625bae7eb9efd161
  Alpha trim: {"left":260,"top":416,"width":741,"height":444}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-iphone-4-reduce-motion.png

Moved on 4 October 2026 to `migrate_accessibility/lamp-ritual/` (no-accessibility rule); the hash below is for the moved file. The overview board still shows its panel.

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesser.imageset/RoadwardenLampLesser.png
  SHA-256: 9c1b0dc75215c25dd9bd520a71fd616567c49561d05b7423625bae7eb9efd161
  Alpha trim: {"left":260,"top":416,"width":741,"height":444}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-iphone-5-result.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-iphone-6-edge.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillFlexibility.imageset/SkillFlexibility.png
  SHA-256: ab2cdeac4e39ab9a402ccf559362b3787327d9f8e0bcb82f7bc8ee01edfec8ac
  Alpha trim: {"left":25,"top":16,"width":206,"height":224}

### lamp-ritual-watch-W1-choose.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesserIcon.imageset/RoadwardenLampLesserIcon@3x.png
  SHA-256: 354e02fc023185745fbf2b7963761260730ff696acd226cc612302ba1937e759
  Alpha trim: {"left":12,"top":38,"width":120,"height":72}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-watch-W2-hold.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Users/olliepage/Developer/ironroad/Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLampLesserIcon.imageset/RoadwardenLampLesserIcon@3x.png
  SHA-256: 354e02fc023185745fbf2b7963761260730ff696acd226cc612302ba1937e759
  Alpha trim: {"left":12,"top":38,"width":120,"height":72}
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-watch-W3-light.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5
- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/reward-light.png
  SHA-256: 3f67cd201a9336b8e26814c103f8a44fae8082ce8b9b2133aabfdb726dc6faf1
- /Users/olliepage/Developer/ironroad/Apps/Shared/SkillIcons.xcassets/SkillQuads.imageset/SkillQuads.png
  SHA-256: 3f0cac50ad16811a4253126bce0741c9ad7c62252e6af6ef99cd034511757519
  Alpha trim: {"left":40,"top":16,"width":176,"height":224}

### lamp-ritual-watch-W4-unreachable.png

- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png
  SHA-256: ba0d3f784322bb11eee12b5bfb48f68da395a0a85eb16d51ad58895ea6d654c5

## Output hashes

- lamp-ritual-board.png: 3840 × 2220; 3960575 bytes; SHA-256 f7cbb36a2733e67e63998464efe50cb4564c65b91ec5fd7ae954bfcdc3d8759e
- lamp-ritual-iphone-1-inventory.png: 1206 × 2622; 1585360 bytes; SHA-256 b1d6bd98cd3ab836c4f8c9c27347e303bbff40131c91beb2e43fea61933a9351
- lamp-ritual-iphone-2-choose.png: 1206 × 2622; 2352117 bytes; SHA-256 a3196af231f7d64ac591523c7a64a906944e4796d0c1043e680d00bb05593a76
- lamp-ritual-iphone-3-hold.png: 1206 × 2622; 2156184 bytes; SHA-256 59d8b7108c93a32a05567d552e64708f5abab97499642bf135deee5be1fc067f
- lamp-ritual-iphone-4-light.png: 1206 × 2622; 2773389 bytes; SHA-256 2222070548670413249761696e5ccbf3b52961d429cff32940ad38e11899fe35
- lamp-ritual-iphone-4-reduce-motion.png: 1206 × 2622; 2400655 bytes; SHA-256 bc74244e0f53fefffb6e7c615383bf92465a22c0e30199ed6a3c524fa183013f
- lamp-ritual-iphone-5-result.png: 1206 × 2622; 2182822 bytes; SHA-256 373bb5337b1d5b48421dc984460a140f3ed194b99b7f1c5a877bb798c43b2ae2
- lamp-ritual-iphone-6-edge.png: 1206 × 2622; 2212525 bytes; SHA-256 a350192957eefb3a5e0957b54b884f1c503036423f99aee6f4068c030205a10b
- lamp-ritual-watch-W1-choose.png: 410 × 502; 182669 bytes; SHA-256 e0767e9d02462c2f14ed43ce9150c70ae55acee29da21289083f78c57871b865
- lamp-ritual-watch-W2-hold.png: 410 × 502; 183933 bytes; SHA-256 432db2865caac00064c721f74b411e91344f7c23bbd1a80561e8a70e2a7515c8
- lamp-ritual-watch-W3-light.png: 410 × 502; 223042 bytes; SHA-256 768cefc04e906af1d301fca0c5c9d1e756badadf582455f8dc30ff489aed0eb3
- lamp-ritual-watch-W4-unreachable.png: 410 × 502; 188370 bytes; SHA-256 ef58a16f6cfa64d0c923fd3e884f28e70f06dff463c68ce71fec6b7e62aaf164

## Storage and retention

Approved SSD mount UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable. Before generation: approximately 614 GiB external / 32 GiB internal available; planned peak below 200 MiB. Built-in generator temporary outputs were promptly copied to this SSD folder, hash-verified, and only these two task originals removed under the standing generation-transfer instruction. Generated layers, reproducible compositor, exact prompts and output manifest are retained here for owner review. No disposable diagnostic copies remain. Preserve the requested renders and sources pending owner acceptance; do not treat the Scratch pathname alone as deletion authority.
