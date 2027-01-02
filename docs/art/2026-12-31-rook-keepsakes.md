# Rook’s visitors and keepsakes

> Historical record. [Rook's current appearance](2027-01-02-rook-parity.md)
> replaces the fixed costume and the earlier clothing fits. The old illustrations
> are preserved at revision `c7762e640`.

Ollie approved the three encounter paintings and the three collection pictures on 31 December 2026 (AD-084). The originals came from OpenAI ImageGen on 30 December. The archived review folder is `2026-12-30-sh-rook-profile/rook-visitors`. Its study labels describe the day before the decision. No new painting was made for the export.

## Encounters

The challenge chooses the picture. In the road race the two flags stand over the arch. In the yard the elbow rests on the pad. At the inn the open book is in sight. Each 1254 px square was copied unchanged into [SkillAssets](../../app/sources/Shared/SkillAssets.xcassets). The Watch artwork build phase fits its copy to 184 px.

| Original | Shared asset | SHA-256 |
| --- | --- | --- |
| `road.png` | [VisitorRookRoad](https://github.com/OlliePage/ironroad/blob/c7762e640/app/sources/Shared/SkillAssets.xcassets/VisitorRookRoad.imageset/VisitorRookRoad.png) | `046891b7c433a812257b230910f1312f872da2f752046c9668ffdfdd4693d2e3` |
| `yard.png` | [VisitorRookYard](https://github.com/OlliePage/ironroad/blob/c7762e640/app/sources/Shared/SkillAssets.xcassets/VisitorRookYard.imageset/VisitorRookYard.png) | `585666bcbffda7cffce77856c1016c2f1f8424fd134712f03d53caa87350232e` |
| `rook-at-the-inn.png` | [VisitorRookInn](https://github.com/OlliePage/ironroad/blob/c7762e640/app/sources/Shared/SkillAssets.xcassets/VisitorRookInn.imageset/VisitorRookInn.png) | `67ccda7f2e1c75be179c2004d49e199f07032b7ceb96760213f5c8b7a608d7ed` |

## Keepsakes

The source is the transparent 2172 × 724 px sheet `keepsakes.png`, SHA-256 `a57f15357a28eeb4cb88ee33c55c06fdd7922e8ba3534ed2bf2968492c3f6eae`. The pictures are collection art. No equipment slot, fitted garment or movement painting is supplied by the sheet.

Each rendition comes directly from the original. The macOS sips Canvas export uses the field guide’s alpha threshold of 8, centres the visible bounds and fits the longest side to 76% of a transparent square of 160, 320 or 480 px. The cuts at x = 760 and 1350 fall in clear space. Equal thirds would remove the left edge of the cloak. The limits below are inclusive, measured from the lower left.

| ID | Horizontal pixels | Vertical pixels |
| --- | --- | --- |
| `rook_plum_knot` | 68–697 | 59–560 |
| `rook_missing_page` | 851–1291 | 30–685 |
| `rook_last_laugh` | 1419–2115 | 16–714 |

| Shared rendition | SHA-256 |
| --- | --- |
| [Item_rook_plum_knot.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_plum_knot.imageset/Item_rook_plum_knot.png) | `6f41535c779e8043041c8ec8ae08afd5c4c57a6e4e1c881c1c5ecdfc9eb6ad8f` |
| [Item_rook_plum_knot@2x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_plum_knot.imageset/Item_rook_plum_knot@2x.png) | `0cf863232ab82cde67ab7862106b65e03e9ca5bc1ffc70081fbc36ea675ba8ba` |
| [Item_rook_plum_knot@3x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_plum_knot.imageset/Item_rook_plum_knot@3x.png) | `e350003d292b557896504136a5e36711ee14a07b774786be2195f9561647ea0e` |
| [Item_rook_missing_page.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_missing_page.imageset/Item_rook_missing_page.png) | `1cf6f3192fc9dbd59830a2a44ad0d7fcbe8f347c944a9722613cf7bf8851f18f` |
| [Item_rook_missing_page@2x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_missing_page.imageset/Item_rook_missing_page@2x.png) | `729188378cf16fa0c8a3dab0f7ea08165ae65d9004a6c363971136d9edc47c46` |
| [Item_rook_missing_page@3x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_missing_page.imageset/Item_rook_missing_page@3x.png) | `25b7b9cc7f51e06856613ce065133abf329365be989c2a902f6491dfc0b6c2e1` |
| [Item_rook_last_laugh.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_last_laugh.imageset/Item_rook_last_laugh.png) | `f8e4e1c44c679e322f4c61b05c05a52d6b2294e2836afb106597ae8b3c71d811` |
| [Item_rook_last_laugh@2x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_last_laugh.imageset/Item_rook_last_laugh@2x.png) | `6aa0e07a28fc678dcb5cc7dab478192395549a1020b13ff27465e405093f9a60` |
| [Item_rook_last_laugh@3x.png](../../app/sources/Shared/SkillAssets.xcassets/Items/Item_rook_last_laugh.imageset/Item_rook_last_laugh@3x.png) | `5f09a89e906d23b23c77eb3a6ecc428040cf5431deacca885f9a3668ccbdfa3d` |

## Showing who wears the Knot

The first panel of RookAtPractice already shows the ribbon tied on the upper arm. RookWearingKnot shows a 422 px square from (365, 37) in the original 887 × 1774 painting. Season, Gear and Watch Challenges use this view only while the rival holds the Knot. The shelf dims the ribbon and preserves discovery. The portrait uses no extra equipment slot or new animation.

The related six [conversation portraits](../product/rook-soul.md) use the same practice painting as their reference. The delivered `RookExpressions.jpg` from the dialogue change has SHA-256 `dbe93e10d929a2a7c3e70c8f2bf3c2caaee29d6031df5174f3a92b32fd451964`.

## Small sizes

At 26 px the cloak has a flared 20 × 20 silhouette, the book is 14 × 20 and the knot is 20 × 16 with two hanging ends. The hole through the ribbon becomes very small, so the tails carry its identity. The three silhouettes stay inside the frame at 29, 48, 52 and 240 px. These are in-memory alpha checks, with native fit still to be checked on a device.

## Original production notes

The following prompts and references come from `credits.md` (SHA-256 `a64f7f96b72dc9f23ceeb1ce85ecfbe3c7e1a04d4243e405eb29fa3fc570eff9`). The reference `rook-at-the-inn.png` is the unchanged VisitorRookInn image above.

### rook-at-the-inn.png

```text
references: app/sources/watchOS/WatchArt.xcassets/RookAtPractice.imageset/RookAtPractice.png and app/sources/iOS/RoadwardenAssets.xcassets/VisitorQuarrymanBackdrop.imageset/VisitorQuarrymanBackdrop.png

prompt: Create one finished, square 1:1 fantasy game visitor illustration, edge to edge with no text. First reference is a character sheet. Keep the exact recurring adult man's face from its upper panel, Rook, tangled black hair, dark expressive slightly arched eyebrows, long straight nose, light black stubble, confident crooked grin, charcoal rolled-sleeve linen henley, dusty plum ribbon knotted on his upper arm and warm tan skin. SECOND reference is the art director's approved style to match, with clean warm dark contour accents, broad gouache painted shapes, sunny natural colours, dimensional stylised western adventure RPG storybook illustration and simplified receding landscape. Paint a completely new single scene with that man, do not draw a collage. Title concept 'The last word'. At a busy medieval mountain-pass coaching inn where a stone arched bridge leads up the road into distant blue hills, Rook has commandeered the outdoor table. Medium-close waist up view, looking directly at the viewer with mischievous bright eyes and a lopsided smile as if just caught telling a tall tale about how he beat you. He proudly holds up a small well-worn little brown leather book at chest height with a big visible stitched brass clasp dangling free and simple crossed tally scratches, pages facing him. With his other hand he is pushing a small, beautiful brass genie oil lamp on a wooden table towards the viewer, a hint of a plum blue flame as a challenge prize. A long spare faded plum ribbon with a small brass double-notch pin lies on the table next to it. A laughing stout red-headed innkeeper and two amused adult travellers behind him on one side lean in to listen. Casks and carved pub beams, warm golden light from upper left, atmospheric lowland sunset, cool distant mountains and rising road across the river on the opposite side. Strong central recognisable portrait, hair begins about 8% below top, eyes at 26% height, put his entire face and book in upper 58 percent of the image so it works cropped to a low wide phone hero as well. Keep his arms anatomically correct, a single book and a single lamp. Rich illustrated material texture in the front and painterly softer setting behind. No printed letters or words, borders, watermarks, UI, panels, titles or typography. Do not paint the bearded wall builder from ref 2.
```

### keepsakes.png

```text
references: rook-at-the-inn.png and app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenLampGreaterIcon.imageset/RoadwardenLampGreaterIcon@3x.png

prompt: Draw a beautiful RPG item sprite sheet with a transparent background, landscape 3:1 ratio if possible. Three and only three isolated inventory icons, arranged in one horizontal row. Use the attached painting for the prop designs and colours; omit all people and scenery. The second picture is a style reference only for a small icon. This is high-end, hand-painted game art in a grounded, rustic, medieval travelling world. Make each of the three keepsakes instantly readable even as a thumbnail. Equal-size square invisible cells at horizontal centres 16.7%, 50% and 83.3% of the canvas. Show the whole outline of each object with generous transparent space all around it. Each occupies about 26% of canvas width, all centred vertically. No overlap. LEFT: Rook's faded dusty plum linen armband as a short open oval, tied in a simple knot with two short frayed tails and a rustic brass double slash keeper pin (two short brass bars crossed by a long one) exactly like the purple ribbon at lower right of the painting. CENTRE: Rook's thick, worn, closed chestnut brown leather pocket journal, upright and at a jaunty three quarter angle, brass loop clasp, a group of tally scratches deeply cut into the cover, warm parchment page edges, a short slim plum bookmark hanging out. RIGHT: a flowing dark plum purple travel cloak with a folded down hood, shown in a generous flaring triangular silhouette as an individual equipment item, worn oatmeal-coloured repairs and a stitched hem, a double tally gold brass clasp like the armband, nothing inside it. No head, no mannequin. Directional warm light from upper left, strong distinct silhouettes, painterly broad highlights on cloth folds, dimensional, dark warm contour, a few lovingly chosen details of wear. Three items belong together as rewards from one roguish character. No cast shadows outside the icons, no glow, no lettering, no frames, no white stickers, no words, no logo, no pedestal, no characters, no grid lines, no other objects.
```

### road.png

```text
references: rook-at-the-inn.png and app/sources/watchOS/WatchArt.xcassets/RookAtPractice.imageset/RookAtPractice.png

prompt: Create the next single finished SQUARE full-bleed illustration for Ironroad, a handheld fantasy roleplaying game. This is a new encounter painting in a series, and the same specific man Rook MUST recur. First supplied image is a character and paint style reference only. The second image is his practice character sheet for likeness. Match the first image's rich brush work, quality, warm dark contours, strong clear anatomy and softly textured, dimensional storybook realism. One painting, absolutely NO lettering, UI, borders, collage or panels. New setting and completely different action. No pub objects, book, lamp, mug or gym.
AN OPEN ROAD RACE, crisp blue morning. The charming lean athletic dark-haired man Rook has already got a few strides ahead of the viewer on a winding ochre gravel mountain road. Viewed from slightly below, an arresting dynamic three-quarter view. Rook is large, LEFT of centre foreground, cropped around mid-thigh, poised to run away up the road with his torso half turned back, looking directly over his shoulder into our eyes, eyebrows raised and THAT cocky friendly crooked grin. Tangled wavy black hair windswept, olive skin, warm brown eyes, long nose, black stubble, recognisably the exact same adult man. His charcoal henley linen shirt has sleeves rolled to elbows, leather belt, worn dark brown road trousers, his signature dusty plum band knotted on upper arm with loose fabric ends streaming in the breeze. ONE arm is raised, strong clear foreshortening, index finger points diagonally right up the mountain ROAD toward a clearly visible honey coloured stone arch on a hill in the right middle distance with two small plum pennants. His other arm bent low in a natural sprinter gesture. Make the anatomy of the pointing hand beautiful. The road itself is a character: make its bright sunlit serpentine shape read in foreground all the way to the arch. Ancient squat worn stone milestone with two engraved slashes very close in the lower right among daisies, low dry stone walls, heather, cypress trees, river and atmospheric slate-blue mountain ridges far off, vivid morning sky with broken scudding ivory clouds. Strong warm sunlight from upper left catches the edge of his cheek and hair, deep cool violet shadow. No modern sports kit, signs or written words. His expression, the pointing hand and the distant arch are the THREE essential story beats, all immediately legible in the TOP 55% of canvas so it is also compelling in a landscape top crop. Head near horizontal 32% and eye-line at vertical 26%. The face large enough to recognise in a phone icon. Beautiful polished painterly adventure game key art, premium and tactile.
```

### yard.png

```text
references: rook-at-the-inn.png and app/sources/watchOS/WatchArt.xcassets/RookAtPractice.imageset/RookAtPractice.png

prompt: Paint ONE complete edge-to-edge SQUARE 1:1 illustration. A new strength encounter for the same game. Match exactly the recurring adult character Rook in the reference paintings. First is your portrait/style reference and the second sheet shows more of him. Use the same warm directional light, stylised realistic western adventure game painting, line accents, expressive face, brush strokes and rich tactile detail as the first. New setting, no inn, no books, NO lamp, no UI or words.
THE OPEN CHALLENGE. Rook offering an arm wrestle. Eye level from the player's position immediately opposite him across a thick scarred oak training table, as if we have just sat down. He sits squarely ON THE FAR SIDE of the table leaning slightly forward, elbows on the surface. A rakish challenging one-eyebrow-up grin and unwavering eye contact: the rival is daring you to try him. Exact same handsome, wiry, strong young adult, tumbled curly black hair, long nose, dark eyebrows, light scruffy stubble, charcoal buttoned roll sleeve linen shirt, dusty PLUM ribbon knotted round his RIGHT biceps. Show the classic waiting-for-an-arm-wrestle position: his RIGHT ELBOW firmly planted on a dark brown stitched leather elbow pad lying FLAT on the tabletop, his muscular right forearm rises VERTICALLY UP from that elbow on the LEFT of the picture, ending in a clean, upright open hand at his own eye height ready to receive an opponent's grip. His right palm turned three quarters inwards towards the right, thumb apart, exactly four fingers slightly hooked together, beautifully accurate natural anatomy, thin chalk dust on fingertips. His other hand is simply braced flat on the table to our right. No second person's hands or limbs in the foreground. The foreground closest to the camera is an unoccupied leather elbow pad inviting us to sit opposite. A vivid chalk line across the wood between us, chalk fragments on the wood. Frame Rook's head just to the RIGHT of centre and his raised palm just to the LEFT so neither obscures the other; hair begins 6% from top, eyes 25%, far elbow about 65% down. Strong iconic silhouette with both the face and raised hand fully clear within the TOP 55%.
Setting: medieval open-air blacksmith's training yard at blue hour, arch of a massive timber shed framing this challenge. The brick forge glows amber on the left, warm furnace light edging forearm, stray orange sparks in air, soft cool indigo twilight beyond stone walls, distant hoops of wrought iron, heavy iron weights and a primitive lifting bar on racks, ONE amused stout ginger-bearded smith in a leather apron in the back left and a grinning woman athlete in background on right watching from a distance. Background quiet, atmospheric, painterly. This is a candid witty personal invitation to a contest, not an attack. Clear lighting, expressive, tangible. One uninterrupted painting, no panels, margins, words, lettering, interface, banners, timers or logos.
```

## The two earlier portraits

The practice portrait supplied Rook’s face for this set. It matches the original in the 30 December review byte for byte. The bench painting used the same portrait and the earlier shared rack study. Both are existing Codex image tool outputs. Their files are unchanged.

| Shared reference | Original in the Ironroad review archive | Evidence beside the original | SHA-256 |
| --- | --- | --- | --- |
| [Rook at practice](https://github.com/OlliePage/ironroad/blob/c7762e640/app/sources/watchOS/WatchArt.xcassets/RookAtPractice.imageset/RookAtPractice.png) | `2026-12-30-rook-banter-1c156f8f/Rook.png` | `approved-rook.md` and the generation record in `receipt.txt` | `48aa5b5f0fe37732831789fb24c3e45f48ae192ba6b9b36d81ffc26452dce343` |
| [Rook at the bench](https://github.com/OlliePage/ironroad/blob/c7762e640/app/sources/watchOS/WatchArt.xcassets/RookAtBench.imageset/RookAtBench.png) | `2026-12-30-sh-rook-match-9774a652/bench-identity.png` | `bench-identity.json` records the prompt and inputs. `receipt.txt` records the output. | `21d10d27f807cba9b1c69b2a6ef515ef5f12a174a47a0a5c216b45524db7de26` |
