# Diary and visitor rewards, the food and the draughts · v1

29 December 2026 · in the app (AD-058) · **Ollie has not looked at these yet**

These fifteen items were a plain box in the bag. Eleven are made from an approved picture: the
drawing is the source's own, the colours change, and most gain one detail (only the necklace's
sea glass is new). Four are drawn from nothing, because no approved picture is near enough. Each
was judged beside the bag's own pictures, on the bag's tiles, at the size the bag shows it.

They went in under Ollie's words of 28 December, 23:16: "you can decide and ship". To take one
out, delete its image set and put its id back in `Tests/Allowlists/catalogue-art-gaps.txt`; the
bag then shows the box again.

| Item id | Picture | Made from (approved) | What changed |
|---|---|---|---|
| `knurled_tabard` | Barbell Vest | Fellrunner's Vest | Navy cloth and a crimson band; a steel barbell across the chest |
| `twinbell_bracers` | Twin Bell Gloves | Fellrunner's Gloves | Charcoal cloth and crimson cord; a brass dumbbell on each glove |
| `chalked_cape` | Chalk Cape | Cape of the Iron Bar | White cloth; the mace is gone and the folds behind it are filled in |
| `mile_eaters_leggings` | Marathon Leggings | Tidewalker's Breeches | Crimson cloth |
| `summit_hood` | Mountain Hood | Tidewalker's Hood | Slate blue, as in the diary's celebration, with snow on the peak |
| `tidewater_amulet` | Sea Glass Necklace | Road Amulet (shipped) | Hemp cord; a frosted green pebble in place of the medallion |
| `stoker_gauntlets` | Stoker's Gauntlets | Tidewalker's Gloves | Black leather and ember cuffs |
| `tattered_cape` | Tattered Cape | Cape of the Long Road | Brown rag with a torn hem, three blue patches and blue mending that stops partway |
| `strength_draught` | Strength Draught | Preservation Potion (shipped) | Red glass |
| `hawkeye_tonic` | Hawkeye Tonic | Bonus XP Potion (shipped) | Teal glass |
| `stoneskin_draught` | Stoneskin Draught | Red Mist Draught | Grey liquid |

| Item id | Picture | Drawn from nothing |
|---|---|---|
| `lotus_band` | Lotus Ring | A gold band and a pink lotus |
| `bread` | Bread | A cut loaf, on the approved whey paper turned to striped linen |
| `stew` | Stew | A wooden bowl of meat, potato, carrot and peas, with a spoon |
| `pie` | Pie | A berry pie in a tin dish |

Sources marked shipped are in `Apps/Shared/SkillAssets.xcassets/Items`; the rest are in
`design/items/approved/armoury-runtime-v1`. No image model was used, so there is no prompt.

The 256, 512 and 768 px pictures live in `Apps/Shared/SkillAssets.xcassets/Items/Item_<id>.imageset/`.
Make them again with `python3 tools/design/compose_item_pictures.py` and, for the four,
`python3 tools/design/draw_item_pictures.py`; add `--check` to prove the committed files still match
their sources, or name an item to do only that one.

Waller's Ring (`quarryman_ring`) and the Gatepost Sash (`ironbelly_sash`) are not made here. They
come from `design/concepts/random-events/2026-12-28-visitor-choices` (AD-056).

The pictures as they went in, by the hash of the 768 px file:

| Picture | SHA-256 |
|---|---|
| Barbell Vest | `22a9fbb45b706867a21c52e9d1879f48a6e08e74e5a93cb21a30d56c0b85a0b1` |
| Twin Bell Gloves | `7be1524e501d8b99bd51430b2e797b8e4779ea9766f5e26c408ff48871c3bb15` |
| Chalk Cape | `f4c0d409a3f96a7ae46261ac451b8b69161435f4ea700bd4b14cc851dd2d04cc` |
| Marathon Leggings | `f09ad1ddc84ec97a9a3e8833e8c7cb13a4b0b5897710bdda6cb86e3a1a5fae23` |
| Mountain Hood | `1f46a6574ec957f1758c46d165978e8ea730bbc967d76a970a27105f867c4fde` |
| Sea Glass Necklace | `434b526c24c35a6738610ee4d12809360935a9ac70d21d2b8bc86dbbd59cfded` |
| Stoker's Gauntlets | `6aabfa7931291455fab8d45025171ea9f0d418280469eff9a728f7b1525636ef` |
| Tattered Cape | `a4d56d94f8db28ae975319451cfb3a8091d1d8afd70a5c6fbd2e61196041bf8a` |
| Strength Draught | `09a06d3e2b88a4105cc9cebc3ef8b2af835abc5cbd039399ea378a665c587cf8` |
| Hawkeye Tonic | `c132dc789a408915d0678756e7a2a93741ba660f8de5ff7e9244cde0a7bfac29` |
| Stoneskin Draught | `80eab357d2786adf22da995431c1604f4e7170bff428b74118b0b2c866c1a5bb` |
| Lotus Ring | `44e063e7c184fc39223851d321a6f1c75f453f0f05b3a65f43c696382363dba9` |
| Bread | `a5c34d9c1ba4bce65686c59986086e616d63feba5aa12e5a4b111f6f5c68468e` |
| Stew | `02d0b7a424c959bab9754ae3e667ae0e8472e576e5c72cee6fd11841b45bc11e` |
| Pie | `122f590e842f729a643c60b1861419103eda7ad6780dfa9b31fdf545055c1754` |
