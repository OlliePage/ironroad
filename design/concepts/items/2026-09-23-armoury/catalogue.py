"""The Ironroad Armoury design catalogue: one source for the page, the drop table and the checks.

Every number here is a design proposal for it-progression-contracts to calibrate, except rows
marked status="existing", which copy Sources/IronroadCore/ItemCatalog.swift as it stands on
2026-09-23, and rows marked live=True, which copy the odds the server rolls today.
"""

import json
import sys
from pathlib import Path

OUT = Path(__file__).with_name("items.json")

items = []


def add(**kw):
    kw.setdefault("status", "new")
    kw.setdefault("req", None)
    kw.setdefault("moves", [])
    kw.setdefault("defence", 0)
    kw.setdefault("heals", 0)
    kw.setdefault("fight", "")
    kw.setdefault("xp", "")
    kw.setdefault("needs", [])
    kw.setdefault("set", None)
    kw.setdefault("twoHanded", False)
    kw.setdefault("dmg", None)
    kw.setdefault("boss", None)
    kw.setdefault("lore", "")
    kw.setdefault("concept", "")
    kw.setdefault("art", "")
    kw.setdefault("live", None)
    kw.setdefault("recipe", None)
    items.append(kw)


def weapon(id, name, rarity, skill, level, dmg, m1, m2, stagger=0, **kw):
    add(
        id=id,
        name=name,
        kind="weapon",
        slot="weapon",
        rarity=rarity,
        req=[skill, level],
        dmg=dmg,
        moves=[[m1[0], m1[1], 1, 0], [m2[0], m2[1], 2, stagger]],
        **kw,
    )


def armour(id, name, rarity, slot, skill, level, defence, **kw):
    add(
        id=id,
        name=name,
        kind="armour",
        slot=slot,
        rarity=rarity,
        req=[skill, level] if skill else None,
        defence=defence,
        **kw,
    )


def trinket(id, name, rarity, slot, skill=None, level=None, **kw):
    add(
        id=id,
        name=name,
        kind="trinket",
        slot=slot,
        rarity=rarity,
        req=[skill, level] if skill else None,
        **kw,
    )


# ---------------------------------------------------------------- new weapons
# The implement lines carry an XP boost, so the ledger rule keeps them to the workout table.
weapon(
    "blued_steel_barbell",
    "Blued-Steel Barbell",
    "uncommon",
    "chest",
    25,
    "crush",
    ("Press", 15),
    ("Slam", 18),
    15,
    twoHanded=True,
    sources=["workout"],
    nod="overt",
    sell=120,
    xp="+10% Chest and Quads XP from barbell exercises",
    needs=["quads-barbell-tag"],
    lore="Tempered blue in the quarry forges, where no smith will talk to a stranger until the bar is loaded.",
    concept="The Barbell's first upgrade. Same one-ended mace build, blued steel shaft, "
    "three bronze-rimmed plates.",
    art="One-ended barbell mace on a diagonal, grip lower-left, plates upper-right, like the "
    "Ironbound Barbell. Shaft blued steel with a cool blue sheen; leather-wrapped grip with "
    "wrist loop; three iron plates with thin bronze rims.",
)
weapon(
    "star_iron_barbell",
    "Star-Iron Barbell",
    "rare",
    "quads",
    50,
    "crush",
    ("Press", 23),
    ("Slam", 27),
    25,
    twoHanded=True,
    sources=["workout"],
    nod="overt",
    sell=320,
    xp="+20% Chest, Quads and Back XP from barbell exercises",
    needs=["back-quads-barbell-tag"],
    lore="Plates cut from a stone that fell burning onto the high fell. Heavier than any iron has a right to be.",
    concept="Meteoric iron plates with a silvery Widmanstatten crosshatch; the requirement moves "
    "from Chest to Quads, a quiet nod to the second big barbell lift.",
    art="Barbell mace, diagonal. Plates are dark meteoric iron with a pale etched crosshatch "
    "pattern and a faint blue-white rim light; knurled steel shaft; dark red leather grip "
    "with a steel pommel cap and wrist loop.",
)
weapon(
    "lodestone_barbell",
    "Lodestone Barbell",
    "epic",
    "back",
    75,
    "crush",
    ("Press", 31),
    ("Groundshaker", 36),
    30,
    twoHanded=True,
    sources=["workout"],
    nod="overt",
    sell=900,
    xp="+35% XP in every skill from barbell exercises",
    needs=["any-skill-barbell-tag"],
    lore="Loose iron creeps towards it in the dark. The old smiths would not keep one under their roof.",
    concept="End-grade barbell. Plates of black lodestone bound in gold, with iron filings "
    "standing up along their edges like frost. The requirement is Back, the third lift.",
    art="Barbell mace, diagonal. Plates are glossy black lodestone discs bound with gold bands; "
    "tiny spiky iron filings bristle along the plate edges; gilded shaft collars; black "
    "leather grip with gold wire wrap; heather-purple glint.",
)
weapon(
    "hex_iron",
    "Hex Iron",
    "common",
    "biceps",
    1,
    "crush",
    ("Knock", 8),
    ("Hammer", 10),
    sources=["workout"],
    nod="overt",
    sell=15,
    xp="+5% Biceps XP from dumbbell exercises",
    needs=["dumbbell-tag"],
    lore="A six-sided weight from a merchant's scale, long since turned to harder work.",
    concept="A single hexagonal dumbbell carried as a club. The first rung of the dumbbell line.",
    art="A single hex dumbbell held as a club, diagonal: two hexagonal cast-iron heads on a short "
    "knurled handle, one head bigger/nearer; worn black paint chipped to bare iron on the edges.",
)
weapon(
    "globe_dumbbell",
    "Globe Dumbbell",
    "rare",
    "shoulders",
    40,
    "crush",
    ("Knock", 17),
    ("Counterweight", 20),
    20,
    sources=["workout"],
    nod="overt",
    sell=300,
    xp="+12% Shoulders, Biceps and Triceps XP from dumbbell exercises",
    needs=["dumbbell-tag"],
    lore="Two hollow globes packed with shot. The founder who filled them left no other mark.",
    concept="The Victorian strongman's globe dumbbell: two iron spheres on a short bar, a "
    "filler plug in one. Pretty enough to hang on a wall.",
    art="Victorian globe dumbbell: two large polished dark-iron spheres joined by a short "
    "thick handle, diagonal; one sphere shows a brass screw plug; warm highlights; subtle "
    "engraved band around each globe.",
)
weapon(
    "inchworths_dumbbell",
    "Inchworth's Dumbbell",
    "legendary",
    "forearms",
    80,
    "crush",
    ("Crushing Grip", 33),
    ("Unyielding", 38),
    35,
    sources=["workout"],
    nod="overt",
    sell=2400,
    xp="+40% XP in every skill from dumbbell exercises",
    needs=["any-skill-dumbbell-tag"],
    lore="Its handle is thicker than any hand can close around. Inchworth's could. No one has seen Inchworth since.",
    concept="A nod to the Thomas Inch 'unliftable' dumbbell: one enormous globe dumbbell whose "
    "handle is as thick as a wrist. The requirement is Forearms, because grip is the whole story.",
    art="One huge single globe dumbbell with a very thick short handle, diagonal, heavier and "
    "rounder than the Globe Dumbbell; dark bronze-black iron with a gold maker's ring and a "
    "faint ember-orange rim glow; chalk marks on the handle.",
)
weapon(
    "cast_iron_kettlebell",
    "Cast-Iron Kettlebell",
    "common",
    "glutes",
    10,
    "crush",
    ("Arc", 10),
    ("Heave", 12),
    sources=["workout"],
    nod="overt",
    sell=20,
    xp="+5% Glutes XP",
    needs=["broad-skill-boost"],
    lore="A market weight, cast for the grain trade. The grain trade is gone. The weight remains.",
    concept="A plain market kettlebell, the girya the whole tradition grew from, swung on a "
    "short leather strap.",
    art="A classic round cast-iron kettlebell with a thick handle, rough black-iron casting "
    "texture, a stamped weight mark that is just an abstract glyph (no numbers or letters), "
    "a short leather strap looped through the handle.",
)
weapon(
    "kettlebell_morningstar",
    "Kettlebell Morningstar",
    "rare",
    "glutes",
    35,
    "crush",
    ("Arc", 17),
    ("Bell Toll", 21),
    25,
    sources=["workout"],
    nod="overt",
    sell=280,
    xp="+12% Glutes and Hamstrings XP",
    needs=["broad-skill-boost"],
    lore="A market weight hammered full of spikes and chained to a haft, by someone with no better iron to hand.",
    concept="A kettlebell with forged spikes, chained to a short haft.",
    art="Morningstar: a short wooden haft with iron bands, a chain, and on the end a round iron "
    "kettlebell studded with short forged spikes; handle of the kettlebell visible on top.",
)
weapon(
    "coal_kettle",
    "Coal Kettle",
    "epic",
    "hamstrings",
    60,
    "fire",
    ("Scatter Coals", 25),
    ("Stoke", 29),
    sources=["workout"],
    nod="subtle",
    sell=650,
    xp="+22% Glutes, Hamstrings and Core XP",
    needs=["broad-skill-boost"],
    lore="It holds live coals from dusk until dawn, and burns the hands that carry it for as long.",
    concept="A kettlebell-shaped brazier full of live coals: the kettlebell becomes a fire "
    "weapon, and only a lifter would clock the silhouette.",
    art="A kettlebell-shaped iron brazier with pierced vent holes glowing orange, live coals "
    "heaped in the open top, embers and a little smoke rising, wrapped handle.",
)
weapon(
    "sandbag_cosh",
    "Sandbag Cosh",
    "common",
    "core",
    1,
    "crush",
    ("Thump", 8),
    ("Wallop", 10),
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=8,
    lore="Sand and sailcloth on a strap. It carries badly, strikes dully and never breaks.",
    concept="A stitched canvas sandbag on a wrist strap. The strongman's most honest tool.",
    art="A lumpy stitched sailcloth sandbag, cinched at one end with rope, with a leather "
    "carrying strap; sand trickling from one seam.",
)
weapon(
    "plate_flail",
    "Plate Flail",
    "uncommon",
    "forearms",
    15,
    "crush",
    ("Whirl", 11),
    ("Flail", 13),
    20,
    sources=["fight", "workout"],
    nod="overt",
    sell=45,
    lore="Two iron plates on a chain. They toll like a cracked bell as they come round.",
    concept="Two small weight plates hung from a chain on a short handle.",
    art="Flail: short wooden handle with iron cap, a chain, and two small round iron weight "
    "plates with centre holes threaded on the chain end, overlapping.",
)
weapon(
    "larch_caber",
    "Larch Caber",
    "uncommon",
    "back",
    45,
    "crush",
    ("Topple", 21),
    ("Toss", 25),
    25,
    twoHanded=True,
    sources=["fight", "workout"],
    nod="subtle",
    sell=110,
    lore="A whole larch, stripped. The fell folk toss these at their gatherings, and at whatever comes down from the high ground.",
    concept="The Highland games caber as a two-handed club: a strength tradition from exactly "
    "the part of the world Ironroad draws on.",
    art="A long stripped larch trunk, diagonal, slightly tapered, bark stripped to pale wood "
    "with a few knots, the thick end bound with an iron hoop and a rope grip at the thin end.",
)
weapon(
    "braemar_hammer",
    "Braemar Hammer",
    "rare",
    "triceps",
    30,
    "crush",
    ("Spin", 15),
    ("Release", 19),
    20,
    sources=["fight", "workout"],
    nod="subtle",
    sell=180,
    lore="An iron ball on a willow cane, thrown for distance at the gatherings. The fell folk have always thrown it at other things too.",
    concept="The Highland heavy-events hammer: a round iron head on a long whippy cane.",
    art="Highland throwing hammer: a round iron ball on a long thin flexible willow cane with a "
    "wrapped leather grip at the end, diagonal, slight bend in the cane.",
)
weapon(
    "wheelwrights_axle",
    "Wheelwright's Axle",
    "legendary",
    "quads",
    75,
    "crush",
    ("Roll Out", 32),
    ("Axlebreak", 38),
    35,
    twoHanded=True,
    sources=["boss", "workout"],
    boss=["The Quarry King", 25],
    nod="subtle",
    sell=2600,
    lore="Two cartwheels on an axle as thick as a wrist. Many have tried to raise it. The road remembers the few.",
    concept="A nod to Apollon's Wheels, the railway axle the strongman Louis Uni made famous: "
    "a thick iron axle with a spoked cartwheel at each end.",
    art="A thick iron axle on a diagonal with a heavy wooden spoked cartwheel with iron tyre at "
    "each end, one wheel nearer and larger; gold-leaf maker's band in the middle of the axle.",
)
weapon(
    "stack_pin_dirk",
    "Stack-Pin Dirk",
    "common",
    "forearms",
    5,
    "pierce",
    ("Stab", 8),
    ("Pin", 10),
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=10,
    lore="A long pin that once held a stack of iron weights. Sharpened, it holds a point just as well.",
    concept="The weight-stack selector pin, lengthened into a rondel dagger. The pull-ring pommel "
    "gives it away.",
    art="A slim rondel-style dagger whose blade is a long round steel pin with a sharpened tip; "
    "pommel is a steel ring; short leather-wrapped grip; small disc guard.",
)
weapon(
    "chalked_hatchet",
    "Chalked Hatchet",
    "common",
    "shoulders",
    10,
    "slash",
    ("Chop", 10),
    ("Hack", 12),
    sources=["fight", "workout", "shop"],
    nod="subtle",
    sell=12,
    lore="The haft is white with chalk where the hand goes. A slipped grip has ended better fighters.",
    concept="An ordinary hatchet whose ash haft is chalked white where the hand goes.",
    art="A small hatchet, diagonal: iron head with a bright bevel, ash haft, the grip half "
    "dusted white with chalk and a white chalk handprint smudge.",
)
weapon(
    "skipping_rope_lash",
    "Skipping-Rope Lash",
    "uncommon",
    "calves",
    20,
    "slash",
    ("Lash", 13),
    ("Crack", 16),
    sources=["fight", "workout"],
    nod="overt",
    sell=40,
    lore="A weighted cord between brass handles. It whistles as it turns, and it does not stop turning.",
    concept="A weighted skipping rope used as a whip. The requirement is Calves, which anyone who "
    "has used one will understand.",
    art="A weighted skipping rope coiled into a loose whip shape: two turned brass-capped wooden "
    "handles and a thick braided leather cord looping between them.",
)
weapon(
    "hex_bar_halberd",
    "Hex-Bar Halberd",
    "rare",
    "hamstrings",
    40,
    "slash",
    ("Hook", 18),
    ("Sweep", 22),
    20,
    twoHanded=True,
    sources=["fight", "workout"],
    nod="overt",
    sell=260,
    lore="A six-sided frame of bar iron, beaten into a hooked blade by a smith who wasted nothing.",
    concept="A trap-bar frame reforged: the hexagon survives as the halberd's head.",
    art="Halberd, diagonal: long iron-banded wooden pole; the head is a flat hexagonal iron "
    "frame with the outer edge ground into an axe blade and a hook, a spike on top.",
)
weapon(
    "fellrunners_spear",
    "Fellrunner's Spear",
    "epic",
    "calves",
    70,
    "pierce",
    ("Long Stride", 29),
    ("Downhill Charge", 34),
    sources=["fight", "workout"],
    nod="subtle",
    sell=800,
    lore="Light enough to carry up the fell, sharp enough to meet what waits at the top.",
    concept="Fell running is the north's own hill race. A light ash spear with a leaf blade and "
    "a heather-dyed pennant.",
    art="A long slender ash spear, diagonal, leaf-shaped polished steel head with a thin blue "
    "sheen, a small heather-purple pennant tied below the head, leather binding at the grip.",
)
weapon(
    "tidewrack_greatsword",
    "Tidewrack Greatsword",
    "epic",
    "back",
    70,
    "slash",
    ("Undertow", 30),
    ("Breaker", 35),
    25,
    twoHanded=True,
    sources=["boss", "fight"],
    boss=["The Drowned Warden", 8],
    nod="world",
    sell=850,
    lore="It was raised from the causeway at low tide, still dripping. It has never quite dried.",
    concept="The Drowned Warden's blade: barnacled, green with verdigris, forever wet.",
    art="Two-handed greatsword, diagonal, broad blade with verdigris-green bronze fittings, "
    "barnacles and a strand of kelp on the crossguard, water droplets, a cold teal glint.",
)

# ---------------------------------------------------------------- armour, fight-side
armour(
    "linen_vest",
    "Linen Vest",
    "common",
    "body",
    "endurance",
    1,
    3,
    sources=["fight", "workout", "shop"],
    nod="subtle",
    sell=4,
    lore="Undyed linen, sleeveless, darned at the seams. Nothing to catch, nothing to spare.",
    concept="The sleeveless vest the approved character already wears: a tank top that passes "
    "for peasant linen.",
    art="A sleeveless undyed linen vest with a scooped neck, rough weave, a darned patch, "
    "sweat-darkened at the collar.",
)
armour(
    "hobnailed_boots",
    "Hobnailed Boots",
    "common",
    "feet",
    "endurance",
    5,
    2,
    sources=["fight", "workout", "shop"],
    nod="world",
    sell=6,
    lore="Iron nails driven through thick soles. The long road wears through everything else first.",
    art="A pair of brown leather ankle boots with thick soles lined with iron hobnails, laces "
    "of rawhide, scuffed toes.",
)
armour(
    "linen_wrist_wraps",
    "Linen Wrist-Wraps",
    "common",
    "hands",
    "flexibility",
    1,
    1,
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=3,
    lore="Bound tight before anything heavy. The wrists remember the times they were not.",
    concept="Lifters' wrist wraps in hand-spun linen, with a thumb loop.",
    art="A pair of rolled linen wrist wraps, one rolled up, one partly unwound, with a thumb "
    "loop and a small bronze toggle.",
)
armour(
    "bumper_plate_buckler",
    "Bumper-Plate Buckler",
    "common",
    "shield",
    "endurance",
    10,
    5,
    sources=["fight", "workout"],
    nod="overt",
    sell=14,
    lore="A thick plate with a yielding rim and a strap riveted behind. Blows that should break it glance away.",
    concept="A thick rimmed weight plate with a strap riveted to the back: a round shield hiding "
    "in plain sight.",
    art="A round buckler that is clearly a thick weight plate: black rim, steel centre hub with "
    "a hole, a raised lip ring, riveted leather strap at the edge.",
)
armour(
    "iron_plate_targe",
    "Iron Plate Targe",
    "uncommon",
    "shield",
    "endurance",
    30,
    10,
    sources=["fight", "workout"],
    nod="subtle",
    sell=70,
    lore="Cast iron faced with oxhide and studded in brass, in the manner of the old clans of the fell.",
    concept="A Highland targe built on a cast-iron plate. The centre boss is the plate's hub.",
    art="A round Highland targe: oxhide face with a Celtic knotwork tooled border, rows of brass "
    "studs, a central iron boss.",
)
armour(
    "basalt_tower_shield",
    "Basalt Tower Shield",
    "common",
    "shield",
    "endurance",
    60,
    18,
    sources=["fight", "workout", "shop"],
    nod="world",
    sell=150,
    lore="Quarried, not forged. Ugly and heavy, and it has outlasted every smith who sneered at it.",
    concept="Late-grade and common on purpose: an ordinary slab of basalt with iron straps. "
    "Proof that level and rarity are separate.",
    art="A tall rectangular slab of dark grey hexagonal-jointed basalt, iron straps bolted "
    "across it, chipped edges.",
)
armour(
    "heather_kilt",
    "Heather Kilt",
    "epic",
    "legs",
    "flexibility",
    10,
    5,
    sources=["fight", "workout"],
    nod="subtle",
    sell=400,
    lore="Woven in the purple of the high moor in late summer, when the heather is full and the days already shortening.",
    concept="Rare and early on purpose: a fashion piece with modest stats, worn by Highland "
    "games athletes and anyone who wants to look like one.",
    art="A pleated kilt in heather-purple and moss-green tartan, leather strap buckles, a "
    "silver kilt pin, folded as if laid out.",
)
armour(
    "blackiron_helm",
    "Blackiron Helm",
    "uncommon",
    "head",
    "flexibility",
    75,
    16,
    sources=["fight", "workout"],
    nod="world",
    sell=500,
    set="blackiron",
    lore="Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.",
    art="A closed great-helm in blackened iron, narrow eye slit, riveted brow band, a faint "
    "blue-black sheen, dented once and polished.",
)
armour(
    "blackiron_cuirass",
    "Blackiron Cuirass",
    "uncommon",
    "body",
    "endurance",
    80,
    32,
    sources=["fight", "workout"],
    nod="world",
    sell=800,
    set="blackiron",
    lore="Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.",
    art="A blackened iron breastplate with a raised central ridge and gold-bronze edging, "
    "leather side straps, a faint blue-black sheen.",
)
armour(
    "blackiron_greaves",
    "Blackiron Greaves",
    "uncommon",
    "legs",
    "flexibility",
    85,
    24,
    sources=["fight", "workout"],
    nod="world",
    sell=650,
    set="blackiron",
    lore="Black iron from the forge road, folded until it would take no more dents. The last smiths of the road made nothing lighter.",
    art="A pair of blackened iron greaves with articulated knee cops, bronze rivets, leather straps.",
)

# ---------------------------------------------------------------- the four boost sets
# Gear whose job is an XP boost names the skill it boosts (proposed exception to the
# endurance-or-flexibility armour rule), and every piece is workout-only.
armour(
    "abbey_cowl",
    "Abbey Cowl",
    "uncommon",
    "head",
    "prayer",
    5,
    1,
    set="abbey",
    sources=["workout"],
    nod="subtle",
    sell=20,
    xp="+2% Prayer XP",
    fight="+2 Chi",
    needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
    lore="Grey wool, worn thin at the brow by years bowed over stone.",
    art="A deep hooded cowl of undyed grey-brown wool, rope tie at the throat, soft folds.",
)
armour(
    "abbey_robe",
    "Abbey Robe",
    "uncommon",
    "body",
    "prayer",
    10,
    2,
    set="abbey",
    sources=["workout"],
    nod="subtle",
    sell=30,
    xp="+3% Prayer XP",
    fight="+3 Chi",
    needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
    lore="The brothers of the drowned abbey sat for hours in these, in silence, while the water rose.",
    concept="RuneScape's monk's robe, from Ironroad's own drowned abbey. The Prayer XP comes from "
    "sitting still: it rolls on days with meditation minutes.",
    art="A long grey-brown wool monk's robe laid flat, wide sleeves, a knotted rope belt, a "
    "small bronze abbey badge on the breast.",
)
armour(
    "abbey_robe_skirt",
    "Abbey Robe Skirt",
    "uncommon",
    "legs",
    "prayer",
    10,
    1,
    set="abbey",
    sources=["workout"],
    nod="subtle",
    sell=25,
    xp="+2% Prayer XP",
    fight="+2 Chi",
    needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
    lore="Heavy enough to kneel in on cold flagstones, and to be buried in.",
    art="The lower half of a grey-brown wool monk's robe: long heavy skirt with a rope waist tie.",
)
armour("rope_sandals", "Rope Sandals", "common", "feet", "prayer", 1, 0, set="abbey", sources=["workout"],
       nod="subtle", sell=5, xp="+1% Prayer XP", needs=["prayer-requirement", "derived-award-boost"],
       lore="Plaited rope soles, quiet on stone. The brothers went nowhere in haste.",
       art="A pair of plaited rope-soled sandals with leather thongs.")
trinket(
    "breath_counting_beads",
    "Breath-Counting Beads",
    "uncommon",
    "neck",
    "prayer",
    20,
    sources=["workout"],
    nod="subtle",
    sell=40,
    xp="+6% Prayer XP",
    fight="+3 Chi",
    needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
    lore="One bead for each breath in, one for each breath out. The count matters less than keeping it.",
    concept="Prayer beads, as asked. The name had to avoid 'prayer': the game's word check bars "
    "skill names from item names, so the beads are named for what you do with them.",
    art="A loop of wooden prayer beads (mala), warm brown wood beads, one larger bronze guru "
    "bead and a small tassel of undyed wool.",
)
trinket(
    "drowned_abbots_rosary",
    "Drowned Abbot's Rosary",
    "epic",
    "neck",
    "prayer",
    60,
    sources=["workout"],
    nod="subtle",
    sell=700,
    xp="+15% Prayer XP",
    fight="+6 Chi",
    needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
    lore="The abbot's own beads, washed ashore long after the abbey went under. His count was never finished.",
    concept="The late-grade prayer upgrade. It cannot drop from the Drowned Abbot himself, "
    "because fights never pay XP gear, so the lore has it wash ashore instead.",
    art="A rosary of pale sea-worn pearls and green-bronze beads with a small verdigris "
    "abbey medallion, a tiny barnacle and a strand of seaweed caught on it.",
)

armour(
    "fellrunners_cap",
    "Fellrunner's Cap",
    "uncommon",
    "head",
    "endurance",
    15,
    2,
    set="fellrunner",
    sources=["workout"],
    nod="subtle",
    sell=20,
    xp="+2% Endurance XP",
    fight="+3% chance to flee",
    needs=["flee-bonus", "derived-award-boost"],
    lore="Waxed linen with a short peak. The rain on the fell comes sideways.",
    art="A waxed dark-green linen cap with a short peak and a heather-purple band.",
)
armour(
    "fellrunners_vest",
    "Fellrunner's Vest",
    "uncommon",
    "body",
    "endurance",
    20,
    4,
    set="fellrunner",
    sources=["workout"],
    nod="subtle",
    sell=30,
    xp="+3% Endurance and Conditioning XP",
    fight="+5% chance to flee",
    needs=["flee-bonus", "derived-award-boost"],
    lore="Light enough to forget, until the wind off the tops finds you.",
    concept="The fell runner's kit: RuneScape's Graceful outfit, reimagined for the moors. "
    "It rolls on days with runs, walks or rides.",
    art="A light sleeveless waxed-linen vest in moss green with a heather-purple chest stripe "
    "and a small pinned cloth number square that is blank (no digits).",
)
armour(
    "fellrunners_breeches",
    "Fellrunner's Breeches",
    "uncommon",
    "legs",
    "endurance",
    20,
    3,
    set="fellrunner",
    sources=["workout"],
    nod="subtle",
    sell=25,
    xp="+2% Endurance XP",
    fight="+3% chance to flee",
    needs=["flee-bonus", "derived-award-boost"],
    lore="Cut above the knee. By noon the bog has claimed the rest.",
    art="Short moss-green breeches cut above the knee, mud splashed up the legs, a drawstring waist.",
)
armour(
    "fellrunners_studs",
    "Fellrunner's Studs",
    "uncommon",
    "feet",
    "endurance",
    25,
    2,
    set="fellrunner",
    sources=["workout"],
    nod="subtle",
    sell=30,
    xp="+3% Endurance XP",
    fight="+5% chance to flee",
    needs=["flee-bonus", "derived-award-boost"],
    lore="Iron studs in thin soles, for wet grass, loose scree and the long way down.",
    art="A pair of light low leather shoes with thin soles and prominent iron studs, bright "
    "heather laces, mud on the heels.",
)
trinket(
    "medal_of_the_long_road",
    "Medal of the Long Road",
    "epic",
    "neck",
    "endurance",
    70,
    sources=["workout"],
    nod="overt",
    sell=750,
    xp="+12% Endurance XP",
    fight="+10 hit points",
    needs=["max-hp-bonus", "derived-award-boost"],
    lore="Struck in bronze for those who finished the long road. Fewer finished than began it.",
    concept="A finisher's medal on a ribbon, worn in the amulet slot. Everyone who has run a "
    "long race owns one of these.",
    art="A heavy round bronze medal on a wide heather-purple and gold striped ribbon; the "
    "medal shows an embossed winding road over a hill; warm bronze shine.",
)

armour(
    "willow_weave_wrap",
    "Willow-Weave Wrap",
    "uncommon",
    "body",
    "flexibility",
    15,
    3,
    set="willow",
    sources=["workout"],
    nod="subtle",
    sell=25,
    xp="+3% Flexibility XP",
    needs=["derived-award-boost"],
    lore="Pale willow bast, loosely woven, so it bends wherever the body does.",
    concept="The mobility set, completing the existing Willow Wreath visitor reward. Rolls on "
    "days with yoga or mobility minutes.",
    art="A loose wrap-over tunic of pale green-gold woven willow bast, soft drape, a willow-leaf "
    "embroidered hem.",
)
armour(
    "willow_weave_trousers",
    "Willow-Weave Trousers",
    "uncommon",
    "legs",
    "flexibility",
    15,
    2,
    set="willow",
    sources=["workout"],
    nod="subtle",
    sell=20,
    xp="+2% Flexibility XP",
    needs=["derived-award-boost"],
    lore="Wide at the hip, tied at the ankle, and never in the way.",
    art="Loose wide pale willow-bast trousers gathered and tied at the ankles.",
)
armour(
    "barefoot_bindings",
    "Barefoot Bindings",
    "common",
    "feet",
    "flexibility",
    5,
    0,
    set="willow",
    sources=["workout"],
    nod="subtle",
    sell=5,
    xp="+1% Flexibility XP",
    needs=["derived-award-boost"],
    lore="Strips of soft hide that keep the ground close and the feet honest.",
    art="A pair of soft hide foot bindings, toes and heel bare, wrapped strips tied at the ankle.",
)

armour(
    "knurled_gauntlets",
    "Knurled Gauntlets",
    "rare",
    "hands",
    "endurance",
    30,
    4,
    set="ironbound",
    sources=["workout"],
    nod="overt",
    sell=220,
    xp="+8% Forearms XP",
    fight="+5% hit chance",
    needs=["hit-bonus", "broad-skill-boost"],
    lore="The palms are cut in a fine diamond pattern, like the grip of a good bar. What they hold, they keep.",
    concept="Knurling is the crosshatch cut into a barbell so it doesn't slip. Here it is on "
    "the palms of a pair of gauntlets.",
    art="A pair of steel-and-leather gauntlets, one palm up showing a fine diamond knurled "
    "crosshatch across the palm plate, chalk dust in the grooves.",
)
armour(
    "strongmans_harness",
    "Strongman's Harness",
    "uncommon",
    "body",
    "endurance",
    35,
    12,
    set="ironbound",
    sources=["workout"],
    nod="overt",
    sell=160,
    xp="+5% Back XP",
    needs=["broad-skill-boost"],
    lore="A broad lever-buckled belt and straps enough to drag a laden cart. Its marks take days to fade.",
    concept="A thick lever-buckle belt with shoulder straps and a towing ring: the strongman's "
    "truck-pull harness as body armour.",
    art="A heavy leather harness: very wide belt with a steel lever buckle, crossed shoulder "
    "straps, an iron towing ring at the back, rivets.",
)
armour(
    "quilted_knee_wraps",
    "Quilted Knee-Wraps",
    "uncommon",
    "legs",
    "flexibility",
    25,
    7,
    set="ironbound",
    sources=["workout"],
    nod="overt",
    sell=90,
    xp="+5% Quads XP",
    needs=["broad-skill-boost"],
    lore="Quilted linen bound tight, for the bottom of a deep crouch and the hard climb out of it.",
    art="Linen breeches with thick quilted padding wrapped tightly around both knees with "
    "crisscross red-and-cream binding.",
)
armour(
    "wooden_heeled_boots",
    "Wooden-Heeled Boots",
    "rare",
    "feet",
    "flexibility",
    40,
    4,
    set="ironbound",
    sources=["workout"],
    nod="overt",
    sell=240,
    xp="+8% Quads XP from barbell exercises",
    needs=["quads-barbell-tag"],
    lore="Raised hardwood heels and a strap across the instep. They let a body sink lower and rise the stronger for it.",
    concept="Old weightlifting shoes had stacked wooden heels. Wear them to find more Quads XP "
    "under the bar.",
    art="A pair of stiff brown leather boots with raised stacked hardwood heels, a single wide "
    "strap with a steel buckle across the instep.",
)
trinket(
    "chalk_pouch",
    "Chalk Pouch",
    "common",
    "ammunition",
    "forearms",
    5,
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=6,
    fight="Your first Chalk Up each fight is free and uses no chalk",
    needs=["chalked-state"],
    lore="Enough chalk for a whole fight, if the hands are sparing.",
    concept="Chalk in the ammunition slot: it makes the first Chalk Up of every fight free.",
    art="A small leather drawstring pouch spilling white chalk powder, a white puff cloud and a "
    "chalk block half out of the mouth.",
)
trinket(
    "quarry_kings_chalk",
    "Quarry King's Chalk",
    "rare",
    "ammunition",
    "forearms",
    40,
    sources=["boss"],
    boss=["The Quarry King", 6],
    nod="overt",
    sell=260,
    fight="Start every fight Chalked; +5% critical chance",
    needs=["chalked-state", "crit-bonus"],
    lore="Ground from the Quarry King's own seam. Whatever is held with it stays held.",
    art="A block of luminous white chalk carved with a small crown mark, in a bronze-banded "
    "cup, faint glow.",
)

# ---------------------------------------------------------------- the prayer build (Ollie, mid-session)
# Holy books take the shield hand, as in RuneScape, so a prayer build gives up two-handed weapons.
armour("book_of_hours", "Book of Hours", "uncommon", "shield", "prayer", 5, 1, sources=["workout"], nod="subtle",
       sell=25, xp="+2% Prayer XP", fight="+2 Chi",
       needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
       lore="A prayer for every hour of the day. One page is worn thinner than the rest.",
       concept="The first holy book: a medieval book of hours carried in the off hand.",
       art="A small thick book of hours bound in worn red leather with brass corners and a brass clasp, "
           "a ribbon marker hanging out, held slightly open at an angle.")
trinket("memento_mori_ring", "Memento Mori Ring", "rare", "ring", "prayer", 30, sources=["workout"],
        nod="subtle", sell=240, xp="+5% Prayer XP", fight="+3 Chi",
        needs=["prayer-requirement", "chi-bonus", "derived-award-boost"],
        lore="Remember that you will die. It was never meant as a threat.",
        concept="The Stoics kept death in view, and Tudor mourning rings carried a small skull for the "
                "same reason.",
        art="A heavy gold ring whose bezel is a small carved white-enamel skull, black enamel in the "
            "engraved band, warm gold shine.")
armour("book_of_the_dead", "Book of the Dead", "epic", "shield", "prayer", 70, 3, sources=["workout"],
       nod="subtle", sell=900, xp="+15% Prayer XP",
       fight="+6 Chi; 15% more damage against the dead; aura sight as if Prayer were 20 levels higher",
       needs=["prayer-requirement", "chi-bonus", "derived-award-boost", "undead-bonus", "aura-sight"],
       lore="Read aloud to the dying, to guide them through what lies between one life and the next. The drowned monks read it to the living as well.",
       concept="After the Tibetan Book of the Dead, read to the dying to guide them through the bardo. "
               "In a world of revenants, wights and drowned monks it is also a field guide: more damage "
               "against the dead, like RuneScape's salve amulet, and a deeper aura sight.",
       art="A large ancient book bound in dark indigo cloth over boards, a gold mandala-like wheel "
           "tooled on the cover, loose prayer-flag coloured ribbons (muted red, gold, blue) as "
           "markers, a faint pale glow at the page edges, soft ir-glow behind.")

# ---------------------------------------------------------------- goggles (Ollie, mid-session)
# No Swimming skill exists: swims earn Endurance XP through Apple Health, so the goggles boost that.
armour("pearl_divers_goggles", "Pearl-Diver's Goggles", "uncommon", "head", "endurance", 10, 1,
       sources=["workout"], nod="overt", sell=30, xp="+4% Endurance XP from swims",
       fight="+5% hit chance against drowned and bog creatures",
       needs=["swim-tag", "derived-award-boost", "hit-bonus-vs-kind"],
       lore="Brass and glass, sealed with tallow. The shingle divers wore them into water no one else would enter.",
       concept="Swimming goggles as a pearl diver's brass-rimmed pair. They roll only on days with a swim.",
       art="A pair of old brass-rimmed diving goggles with round clear glass lenses, a stitched leather "
           "strap looping behind, water droplets on the glass.")
armour("night_divers_goggles", "Night-Diver's Goggles", "rare", "head", "endurance", 40, 3,
       sources=["workout"], nod="overt", sell=260, xp="+10% Endurance XP from swims",
       fight="Immune to poison; +10% hit chance against drowned and bog creatures",
       needs=["swim-tag", "derived-award-boost", "hit-bonus-vs-kind", "poison-status"],
       lore="Green glass ground by the drowned monks, for reading in the dark beneath the water. Some of what they read is still down there.",
       concept="The pun: swimming goggles crossed with night-vision goggles. Sealed lenses keep poison "
               "out of the eyes, which would matter once the Moss Witch's Blight can poison.",
       art="A pair of brass diving goggles with thick round green glass lenses that glow faintly as if "
           "lit from inside, riveted side shields, a moss-green rubberised strap, a soft green glow.")

# ---------------------------------------------------------------- jewellery, capes and cosmetics
trinket(
    "tin_whistle",
    "Tin Whistle",
    "rare",
    "neck",
    None,
    None,
    sources=["fight", "workout"],
    nod="subtle",
    sell=90,
    fight="+1 Stamina on your first turn",
    needs=["opening-stamina"],
    lore="One sharp note, and every head turns. The old drill-masters wore them on a cord.",
    concept="The coach's whistle, as a folk tin whistle on a cord. Rare but no level: small, "
    "shiny, useful from day one.",
    art="A slim tin whistle on a braided leather cord, bright tinned metal with a brass "
    "mouthpiece and six finger holes.",
)
trinket(
    "collar_ring",
    "Collar Ring",
    "common",
    "ring",
    None,
    None,
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=5,
    fight="+1 max hit",
    needs=["max-hit-bonus"],
    lore="A spring clip bent to fit a finger. It still bites.",
    art="A ring made from a spring barbell collar clip: coiled spring steel with two little "
    "squeeze handles, bent into a ring shape.",
)
trinket(
    "ring_of_the_second_wind",
    "Ring of the Second Wind",
    "epic",
    "ring",
    "endurance",
    50,
    sources=["fight", "workout"],
    nod="subtle",
    sell=600,
    fight="Once a fight, when Stamina runs out, regain 3",
    needs=["second-wind"],
    lore="When the lungs give out, it gives a little more. Never as much as was lost.",
    art="A silver ring set with a pale blue swirling stone that looks like trapped wind, "
    "tiny wing engravings either side.",
)
trinket(
    "torc_of_the_fell",
    "Torc of the Fell",
    "rare",
    "neck",
    "endurance",
    45,
    sources=["fight", "workout"],
    nod="world",
    sell=280,
    fight="+12 hit points",
    needs=["max-hp-bonus"],
    lore="Twisted gold from a hill-fort barrow. Its owner did not give it up willingly.",
    art="A Celtic twisted-gold torc with round terminals, open at the front, warm gold.",
)
trinket(
    "forge_born_cape",
    "Forge-Born Cape",
    "epic",
    "cape",
    "endurance",
    50,
    sources=["boss"],
    boss=["The Anvil", 8],
    nod="world",
    sell=700,
    defence=5,
    fight="Take 20% less fire damage",
    needs=["fire-resistance"],
    lore="Woven from the ash the Anvil leaves behind. Fire slides from it as it once slid from the Anvil.",
    concept="RuneScape's fire cape: the trophy you wear to show you beat the forge.",
    art="A cape of dark woven ash-grey cloth with glowing molten-orange veins running through "
    "it like cooling lava, ember sparks at the hem.",
)
add(
    id="belted_plaid",
    name="Belted Plaid",
    kind="cosmetic",
    slot="cape",
    rarity="epic",
    sources=["fight", "workout"],
    nod="subtle",
    sell=300,
    lore="Nine yards of tartan, pleated and belted by hand before first light. A cloak by day and a bed by night.",
    art="A great kilt / belted plaid cloak in heather and moss tartan draped over a shoulder with "
    "a round silver brooch.",
)
add(
    id="gilded_laurel",
    name="Gilded Laurel",
    kind="cosmetic",
    slot="head",
    rarity="legendary",
    sources=["workout"],
    nod="subtle",
    sell=1500,
    lore="The oldest games crowned the strongest and the swiftest with leaves. These leaves will not wither.",
    concept="The victor's wreath of the ancient games, in gold. RuneScape's party hat: no stats, "
    "no level, and the thing everyone asks about.",
    art="A laurel wreath of gold leaves tied with a heather-purple ribbon, bright gleam.",
)
for cid, cname, cskill, cart in [
    (
        "cape_of_the_still_hour",
        "Cape of the Still Hour",
        "prayer",
        "A long cape of deep indigo wool with a pale gold border and an embroidered closed-eye sigil.",
    ),
    (
        "cape_of_the_long_road",
        "Cape of the Long Road",
        "endurance",
        "A long cape of moss-green wool with a gold border and an embroidered winding road.",
    ),
    (
        "cape_of_the_iron_bar",
        "Cape of the Iron Bar",
        "chest",
        "A long cape of iron-grey wool with a gold border and an embroidered barbell-mace sigil.",
    ),
]:
    add(
        id=cid,
        name=cname,
        kind="award",
        slot="cape",
        rarity="legendary",
        req=[cskill, 99],
        sources=["award"],
        nod="subtle",
        sell=0,
        xp=f"Halves decay in {cskill.title()} while worn",
        needs=["mastery-cape", "decay-modifier"],
        lore="Given, never found.",
        concept="RuneScape's skillcape: one per skill, awarded at 99, never dropped. Three of "
        "fifteen shown.",
        art=cart,
    )

# ---------------------------------------------------------------- food
add(
    id="mug_of_raw_eggs",
    name="Mug of Raw Eggs",
    kind="food",
    rarity="common",
    heals=8,
    sources=["fight", "gather", "workout"],
    nod="overt",
    sell=1,
    lore="Cracked into a mug and taken in one swallow. Not pleasant, but it does the work.",
    concept="The boxer's breakfast of the old films. Cheap and common.",
    art="A chipped earthenware mug full of cracked raw eggs, a yolk sliding over the rim, "
    "eggshells beside it.",
)
add(
    id="bowl_of_porridge",
    name="Bowl of Porridge",
    kind="food",
    rarity="common",
    heals=18,
    sources=["fight", "gather", "workout", "shop"],
    nod="subtle",
    sell=3,
    lore="Oats, salt and water. The fell folk were raised on little else.",
    art="A wooden bowl of steaming oat porridge with a horn spoon standing up in it, a pinch of salt.",
)
add(
    id="kipper",
    name="Kipper",
    kind="food",
    rarity="common",
    heals=22,
    sources=["fight", "gather", "shop"],
    nod="world",
    sell=4,
    lore="Salted, opened flat and smoked over oak.",
    art="A split golden-brown smoked kipper herring on a scrap of paper.",
)
add(
    id="curds_and_whey",
    name="Curds and Whey",
    kind="food",
    rarity="uncommon",
    heals=25,
    fight="Heals 25 and restores 1 Stamina",
    sources=["fight", "gather", "workout"],
    nod="subtle",
    sell=6,
    needs=["stamina-restore"],
    lore="Milk turned and pressed. What remains feeds those who do heavy work.",
    concept="Whey is where protein powder comes from; in a world without tubs, it comes in a bowl.",
    art="A small stoneware crock of white curds in pale whey with a wooden spoon.",
)
add(
    id="wild_honeycomb",
    name="Wild Honeycomb",
    kind="food",
    rarity="uncommon",
    heals=12,
    fight="Heals 12 and restores 2 Stamina",
    sources=["gather", "workout"],
    nod="subtle",
    sell=6,
    needs=["stamina-restore"],
    lore="Cut from a hollow oak at the price of many stings.",
    concept="The runner's energy gel, as it was before sachets.",
    art="A dripping slab of golden wild honeycomb on a leaf, a bee on the edge.",
)
add(
    id="roast_hen_and_barley",
    name="Roast Hen and Barley",
    kind="food",
    rarity="uncommon",
    heals=40,
    sources=["fight", "workout", "shop"],
    nod="subtle",
    sell=9,
    lore="The same plain supper in the same battered tin. It sustains, and that is all it is asked to do.",
    concept="Chicken and rice, meal-prepped, in a battered tin.",
    art="An open battered tin lunch box with a roast chicken leg on a bed of barley and greens.",
)
add(
    id="fell_haggis",
    name="Fell Haggis",
    kind="food",
    rarity="rare",
    heals=75,
    sources=["fight", "workout"],
    nod="world",
    sell=20,
    lore="Oatmeal, suet and the parts of the sheep no one names, boiled in a bag. It keeps for weeks.",
    art="A plump round haggis tied with string on a wooden board, steam rising, a sprig of heather.",
)

# ---------------------------------------------------------------- potions
add(
    id="pitch_black_brew",
    name="Pitch-Black Brew",
    kind="potion",
    rarity="common",
    fight="Restores 2 Stamina",
    sources=["fight", "gather", "workout", "shop"],
    nod="subtle",
    sell=5,
    needs=["stamina-restore"],
    lore="Bitter and black. It clears the head and quickens the hand, for a while.",
    concept="Black coffee, the original pre-lift ritual.",
    art="A small corked stoneware flask with black liquid and a single roasted bean tied to the cord.",
)
add(
    id="smelling_salts",
    name="Smelling Salts",
    kind="potion",
    rarity="uncommon",
    fight="+30% max hit for one turn",
    sources=["fight", "workout"],
    nod="overt",
    sell=10,
    needs=["one-turn-duration"],
    lore="One breath and the world turns sharp and near. It does not stay that way.",
    concept="Powerlifters still sniff ammonia before a heavy attempt. In Ironroad it buys one "
    "enormous blow.",
    art="A small cut-glass vial with a silver screw cap and white crystals inside, a sharp "
    "pale vapour curling out.",
)
add(
    id="beetroot_tonic",
    name="Beetroot Tonic",
    kind="potion",
    rarity="uncommon",
    fight="+1 Stamina at the start of each turn, for 3 turns",
    sources=["gather", "workout"],
    nod="subtle",
    sell=10,
    needs=["stamina-regen-potion"],
    lore="Earthy and dark red. The fell folk take it before a long climb.",
    concept="Beetroot juice is the endurance athlete's legal edge.",
    art="A round glass bottle of deep crimson-purple beetroot juice, cork stopper, a small "
    "beetroot with leaves tied to the neck.",
)
add(
    id="wintergreen_liniment",
    name="Wintergreen Liniment",
    kind="potion",
    rarity="common",
    fight="Heals 5 at the start of each turn, for 4 turns",
    sources=["fight", "gather", "workout", "shop"],
    nod="subtle",
    sell=6,
    needs=["heal-over-time"],
    lore="Rubbed into the joints, it drives the ache elsewhere for a time. Only for a time.",
    art="A flat tin of green liniment balm, lid off, with a sprig of wintergreen leaves and red berries.",
)
add(
    id="oxblood_draught",
    name="Oxblood Draught",
    kind="potion",
    rarity="rare",
    fight="+30% max hit for 3 turns",
    sources=["fight", "workout"],
    nod="subtle",
    sell=25,
    lore="Dark, salty and faintly warm. Those who drink it seldom ask what it is.",
    concept="The greater Strength Draught. Creatine comes from red meat; so does this.",
    art="A heavy dark-red glass potion bottle with a horn stopper and an iron ring, liquid dark red.",
)
add(
    id="jug_of_whey",
    name="Jug of Whey",
    kind="ingredient",
    rarity="common",
    sources=["workout"],
    nod="subtle",
    sell=2,
    needs=["mixing"],
    lore="Pour it into a shaker flask. It keeps poorly on its own.",
    concept="Protein, before tubs. On its own it does nothing; poured into an Empty Shaker Flask it "
    "becomes a Whey Shake. Workout-only, because what it makes touches XP.",
    art="A stoneware jug of pale whey with a cloth cover tied with string.",
)

# ---------------------------------------------------------------- mixing and loading (Ollie, mid-session)
# RuneScape's "use one item on another": feathers on shafts make headless arrows, tips finish them.
# A mix that ends up touching XP is built only from workout-dropped ingredients, so the fight
# rule holds: a monster can supply the empty flask, never the creatine.
add(
    id="creatine_salts",
    name="Creatine Salts",
    kind="ingredient",
    rarity="uncommon",
    sources=["workout"],
    nod="overt",
    sell=5,
    needs=["mixing"],
    lore="Fine white crystals that taste of nothing. The strong swear by them without quite knowing why.",
    concept="Creatine, as asked. Stirred into a Whey Shake it adds an XP bump to your next workout.",
    art="A folded paper twist opened to show fine white crystalline powder, a tiny horn scoop beside it.",
)
add(
    id="tingleroot",
    name="Tingleroot",
    kind="ingredient",
    rarity="common",
    sources=["fight", "gather", "workout"],
    nod="subtle",
    sell=2,
    needs=["mixing"],
    lore="Chewed raw, it starts the lips and fingers prickling, and the blood with them.",
    concept="The pre-workout tingle, from a root. Mixed into Pitch-Black Brew it makes Red Mist Draught.",
    art="A pale knobbly root with fine hair roots and a sprig of spiky leaves, small sparkle marks "
    "around it to suggest a prickle.",
)
add(
    id="fell_wolfs_heart",
    name="Fell Wolf's Heart",
    kind="ingredient",
    rarity="uncommon",
    sources=["fight"],
    nod="world",
    sell=6,
    needs=["mixing"],
    lore="Still warm. The Fell Wolf does not give it up easily.",
    concept="Dropped by the Fell Wolf alone. Mixed into Pitch-Black Brew it makes Wolfblood Brew.",
    art="A dark red heart wrapped in a scrap of wolf-grey fur, tied with twine.",
)
add(
    id="pine_resin",
    name="Pine Resin",
    kind="ingredient",
    rarity="common",
    sources=["fight", "gather"],
    nod="subtle",
    sell=2,
    needs=["mixing"],
    lore="Sticky and golden. It will not wash off, which is its whole use.",
    concept="Strongmen smear tacky resin on their forearms for the stones. Mixed into chalk it makes "
    "Tacky Chalk.",
    art="A lump of golden amber pine resin on a curl of pine bark, one drip hanging.",
)
add(
    id="chalk_block",
    name="Chalk Block",
    kind="consumable",
    rarity="common",
    sources=["fight", "gather", "workout", "shop"],
    nod="overt",
    sell=1,
    fight="Chalk Up: Chalked for 3 turns, and 1 more for every 25 Forearms levels",
    needs=["chalked-state"],
    lore="A pinch, a clap of the hands, and the grip holds.",
    concept="Grip, as a fight state. While Chalked, heavy weapons (every barbell, the caber, the axle "
    "and Inchworth's Dumbbell) hit 25% harder and anything else gains 10% hit chance. Grip "
    "strength is Forearms, so a stronger grip keeps the chalk working longer.",
    art="A small rough block of white chalk with a thumb-worn dip in the top, a puff of dust beside it.",
)
add(
    id="iron_plate",
    name="Iron Plate",
    kind="ingredient",
    rarity="common",
    sources=["fight", "workout", "shop"],
    nod="overt",
    sell=4,
    needs=["loading"],
    lore="A single cast plate, to be loaded onto a bar. The weight is the point.",
    concept="Loads one extra plate onto any barbell.",
    art="A single round cast-iron weight plate with a centre hub hole and a raised rim, seen at a "
    "slight angle so it reads as a thick disc.",
)
add(
    id="whey_shake",
    name="Whey Shake",
    kind="ledger",
    rarity="common",
    sources=["mix"],
    recipe=["empty_shaker_flask", "jug_of_whey"],
    nod="overt",
    sell=0,
    xp="Pauses decay in every lifting skill for two days",
    needs=["mixing", "multi-skill-decay-pause"],
    lore="Shaken until smooth. It guards what the body has built.",
    concept="Protein protects muscle, so the shake protects levels: a two-day pause on decay across "
    "every lifting skill. The junk Empty Shaker Flask finally has a use.",
    art="A tall leather-bound shaker flask with a screw cap, pale creamy froth foaming out of the "
    "top and a drip running down the side.",
)
add(
    id="creatine_shake",
    name="Creatine Shake",
    kind="ledger",
    rarity="uncommon",
    sources=["mix"],
    recipe=["whey_shake", "creatine_salts"],
    nod="overt",
    sell=0,
    xp="Pauses decay in every lifting skill for two days, and +10% on the next lifting XP you earn",
    needs=["mixing", "multi-skill-decay-pause", "next-workout-boost"],
    lore="Gritty at the bottom. The strong drink it anyway.",
    concept="The headless arrow finished: a Whey Shake with creatine stirred in. It stacks with "
    "every other bonus, like all XP multipliers in the game.",
    art="The same leather-bound shaker flask as the Whey Shake, froth on top with white crystals "
    "glittering in it, and a faint warm gold glow behind.",
)
add(
    id="red_mist_draught",
    name="Red Mist Draught",
    kind="potion",
    rarity="uncommon",
    sources=["mix"],
    recipe=["pitch_black_brew", "tingleroot"],
    nod="subtle",
    sell=12,
    fight="+40% max hit and 20% less hit chance for 3 turns; free on your first turn",
    needs=["mixing", "accuracy-penalty", "free-first-turn"],
    lore="The ears ring, the skin prickles and the world narrows to one thing. Aim is the first casualty.",
    concept="The pre-workout as rage: more power, worse aim. Free on the first turn, so it works as "
    "the drink you have before the fight.",
    art="A squat dark flask shaped like the Pitch-Black Brew, blood-red liquid glowing through it, "
    "red vapour curling off, a sprig of tingleroot tied at the neck.",
)
add(
    id="wolfblood_brew",
    name="Wolfblood Brew",
    kind="potion",
    rarity="rare",
    sources=["mix"],
    recipe=["pitch_black_brew", "fell_wolfs_heart"],
    nod="world",
    sell=30,
    fight="Costs 12 hit points to drink; +50% max hit and 15% less defence for 3 turns",
    needs=["mixing", "hp-cost", "defence-penalty"],
    lore="It tastes of iron. It takes a little of the drinker's blood to make room for the wolf's.",
    concept="Health for strength, the trade RuneScape's Zamorak brew makes.",
    art="A dark ceramic flask with a band of grey wolf fur round its middle, deep crimson liquid at "
    "the neck, a single fang tied to the cord.",
)
add(
    id="tacky_chalk",
    name="Tacky Chalk",
    kind="consumable",
    rarity="uncommon",
    sources=["mix"],
    recipe=["chalk_block", "pine_resin"],
    nod="overt",
    sell=5,
    fight="Chalked for the rest of the fight",
    needs=["mixing", "chalked-state"],
    lore="Chalk cut with resin, for the stones. Once it is on, nothing leaves the hand.",
    concept="Chalk cut with resin, the strongman's tacky for the stones.",
    art="A lump of chalk marbled with streaks of golden resin, sticky strings pulling away from it.",
)
weapon(
    "loaded_ironbound_barbell",
    "Loaded Ironbound Barbell",
    "common",
    "chest",
    10,
    "crush",
    ("Press", 11),
    ("Slam", 13),
    10,
    twoHanded=True,
    sources=["mix"],
    recipe=["ironbound_barbell", "iron_plate"],
    nod="overt",
    sell=44,
    xp="+5% Chest XP from barbell exercises",
    needs=["loading"],
    lore="One more plate. There is always one more plate.",
    concept="Any barbell takes one extra plate: +2 power on both attacks and a little stagger, for a "
    "requirement five to ten levels higher, since heavier needs stronger. The plate comes "
    "off again whenever you like.",
    art="Exactly the Ironbound Barbell exemplar, but with one extra, slightly larger iron plate "
    "loaded on the outside of the stack and a steel spring collar clip holding it on.",
)

# ---------------------------------------------------------------- junk
for jid, jname, jsell, jnod, jlore, jart in [
    (
        "bent_collar_clip",
        "Bent Collar Clip",
        1,
        "overt",
        "It no longer closes.",
        "A bent, rusty spring collar clip, one handle snapped.",
    ),
    (
        "frayed_skipping_rope",
        "Frayed Skipping Rope",
        1,
        "overt",
        "Snapped mid-turn and left where it fell.",
        "A tangle of frayed rope with one cracked wooden handle.",
    ),
    (
        "cracked_iron_plate",
        "Cracked Iron Plate",
        3,
        "overt",
        "Dropped once too often. The crack runs right through.",
        "A small round iron weight plate with a jagged crack through it.",
    ),
    (
        "sweat_stained_towel",
        "Sweat-Stained Towel",
        1,
        "overt",
        "Stiff with old salt. No one has claimed it.",
        "A crumpled grubby grey linen towel with dark stains.",
    ),
    (
        "odd_glove",
        "Odd Glove",
        1,
        "overt",
        "A single worn glove. Its twin is somewhere on the road.",
        "A single worn fingerless leather glove, stitching coming apart.",
    ),
    (
        "empty_shaker_flask",
        "Empty Shaker Flask",
        1,
        "overt",
        "A chalky crust has dried in the bottom.",
        "An empty tall leather-bound flask with a whisk ball visible through a crack, crusty residue.",
    ),
    (
        "bog_iron_lump",
        "Bog-Iron Lump",
        2,
        "world",
        "Rust-red ore from the causeway mud. A smith might have a use for it.",
        "A knobbly lump of rust-orange bog iron ore with mud on it.",
    ),
    (
        "wolf_chewed_boot",
        "Wolf-Chewed Boot",
        1,
        "world",
        "Torn by teeth and left behind. Its owner was less fortunate.",
        "A single leather boot with ragged tooth marks and a torn sole.",
    ),
    (
        "drowned_hymnal",
        "Drowned Hymnal",
        4,
        "world",
        "Its pages have swollen into a single soft brick. The words are gone.",
        "A waterlogged swollen book with a green-bronze clasp, pages fused, a trickle of water.",
    ),
]:
    add(
        id=jid,
        name=jname,
        kind="junk",
        rarity="junk",
        sources=["fight", "gather"],
        nod=jnod,
        sell=jsell,
        lore=jlore,
        art=jart,
    )


# ---------------------------------------------------------------- existing items (ItemCatalog.swift, 2026-09-23)
def existing_weapon(id, name, rarity, skill, level, dmg, m1, m2, stagger=0, **kw):
    weapon(
        id,
        name,
        rarity,
        skill,
        level,
        dmg,
        m1,
        m2,
        stagger,
        status="existing",
        nod="world",
        **kw,
    )


existing_weapon(
    "moor_cudgel",
    "Moor Cudgel",
    "common",
    "back",
    1,
    "crush",
    ("Clout", 8),
    ("Heavy Clout", 10),
    sources=["fight", "workout", "shop"],
    sell=12,
)
existing_weapon(
    "rusted_dirk",
    "Rusted Dirk",
    "common",
    "forearms",
    1,
    "pierce",
    ("Stab", 7),
    ("Lunge", 9),
    sources=["fight", "workout", "shop"],
    sell=10,
)
existing_weapon(
    "wood_axe",
    "Woodcutter's Axe",
    "common",
    "shoulders",
    5,
    "slash",
    ("Chop", 9),
    ("Cleave", 11),
    sources=["fight", "workout", "shop"],
    sell=14,
)
existing_weapon(
    "pitch_torch",
    "Pitch Torch",
    "common",
    "triceps",
    5,
    "fire",
    ("Scorch", 7),
    ("Flare", 9),
    sources=["fight", "workout", "shop"],
    sell=10,
)
existing_weapon(
    "iron_maul",
    "Iron Maul",
    "uncommon",
    "back",
    25,
    "crush",
    ("Heavy Blow", 16),
    ("Stagger", 12),
    25,
    sources=["fight", "workout"],
    sell=60,
)
existing_weapon(
    "ash_spear",
    "Ash Spear",
    "common",
    "chest",
    20,
    "pierce",
    ("Thrust", 14),
    ("Lunge", 17),
    sources=["fight", "workout", "shop"],
    sell=55,
)
existing_weapon(
    "quarry_blade",
    "Quarry Blade",
    "uncommon",
    "biceps",
    25,
    "slash",
    ("Slash", 15),
    ("Riposte", 13),
    sources=["fight", "workout"],
    sell=60,
)
existing_weapon(
    "ember_brand",
    "Ember Brand",
    "uncommon",
    "shoulders",
    30,
    "fire",
    ("Sear", 15),
    ("Blaze", 18),
    sources=["fight", "workout"],
    sell=65,
)
existing_weapon(
    "reeve_hammer",
    "Reeve's Hammer",
    "rare",
    "quads",
    55,
    "crush",
    ("Crush", 24),
    ("Earthshaker", 28),
    25,
    sources=["boss", "fight"],
    boss=["The Iron Reeve", 8],
    sell=220,
)
existing_weapon(
    "hart_spear",
    "Hart Spear",
    "rare",
    "glutes",
    50,
    "pierce",
    ("Pierce", 22),
    ("Impale", 26),
    sources=["boss", "fight"],
    boss=["The Pale Hart", 8],
    sell=210,
)
existing_weapon(
    "abbot_blade",
    "Abbot's Blade",
    "rare",
    "hamstrings",
    55,
    "slash",
    ("Rend", 23),
    ("Sunder", 27),
    sources=["boss", "fight"],
    boss=["The Drowned Abbot", 8],
    sell=220,
)
existing_weapon(
    "ash_king_brand",
    "Ash King's Brand",
    "epic",
    "calves",
    60,
    "fire",
    ("Immolate", 24),
    ("Conflagration", 28),
    sources=["boss"],
    boss=["The Ash King", 8],
    sell=240,
)
weapon(
    "ironbound_barbell",
    "Ironbound Barbell",
    "common",
    "chest",
    1,
    "crush",
    ("Press", 9),
    ("Slam", 11),
    status="existing",
    twoHanded=True,
    sources=["workout"],
    nod="overt",
    sell=40,
    xp="+5% Chest XP from barbell exercises",
    live="up to 1 in 4 (live today: 25% cap at 1,250 base XP)",
    lore="A plate-loaded weapon wrapped for one more heavy lift.",
    concept="The one item with art today, and the register everything else is set against.",
)
for aid, aname, aslot, aset, askill, alevel, adef, asell, arar in [
    (
        "leather_jerkin",
        "Leather Jerkin",
        "body",
        "leather",
        "endurance",
        1,
        6,
        8,
        "common",
    ),
    (
        "leather_hood",
        "Leather Hood",
        "head",
        "leather",
        "flexibility",
        1,
        3,
        5,
        "common",
    ),
    (
        "leather_leggings",
        "Leather Leggings",
        "legs",
        "leather",
        "flexibility",
        5,
        4,
        6,
        "common",
    ),
    (
        "chain_hauberk",
        "Chain Hauberk",
        "body",
        "chain",
        "endurance",
        25,
        14,
        50,
        "common",
    ),
    ("chain_coif", "Chain Coif", "head", "chain", "flexibility", 20, 7, 30, "common"),
    (
        "chain_leggings",
        "Chain Leggings",
        "legs",
        "chain",
        "flexibility",
        30,
        10,
        40,
        "common",
    ),
    (
        "plate_cuirass",
        "Plate Cuirass",
        "body",
        "plate",
        "endurance",
        55,
        24,
        200,
        "uncommon",
    ),
    (
        "plate_helm",
        "Plate Helm",
        "head",
        "plate",
        "flexibility",
        50,
        12,
        120,
        "uncommon",
    ),
    (
        "plate_greaves",
        "Plate Greaves",
        "legs",
        "plate",
        "flexibility",
        60,
        18,
        160,
        "uncommon",
    ),
]:
    armour(
        aid,
        aname,
        arar,
        aslot,
        askill,
        alevel,
        adef,
        set=aset,
        status="existing",
        nod="world",
        sources=["fight", "workout", "shop"],
        sell=asell,
    )
for fid, fname, fheal, fsell, frar in [
    ("bread", "Bread", 12, 2, "common"),
    ("stew", "Stew", 30, 6, "common"),
    ("pie", "Pie", 60, 15, "uncommon"),
]:
    add(
        id=fid,
        name=fname,
        kind="food",
        rarity=frar,
        heals=fheal,
        status="existing",
        nod="world",
        sources=["fight", "gather", "workout", "shop"],
        sell=fsell,
    )
for pid, pname, ptext in [
    ("strength_draught", "Strength Draught", "+20% max hit for 3 turns"),
    ("hawkeye_tonic", "Hawkeye Tonic", "+15% accuracy for 3 turns"),
    ("stoneskin_draught", "Stoneskin Draught", "+20% defence for 3 turns"),
]:
    add(
        id=pid,
        name=pname,
        kind="potion",
        rarity="common",
        fight=ptext,
        status="existing",
        nod="world",
        sources=["fight", "gather", "workout", "shop"],
        sell=8,
    )
add(
    id="tattered_cape",
    name="Tattered Cape",
    kind="cosmetic",
    slot="cape",
    rarity="common",
    status="existing",
    nod="world",
    sources=["fight"],
    sell=3,
)
# The session drop table as the server rolls it today (SessionDrops.swift): live odds, all ledger-side.
for lid, lname, lkind, cap in [
    ("preservation_potion", "Preservation Potion", "ledger", "1 in 10"),
    ("bonus_xp_potion", "Bonus XP Potion", "ledger", "1 in 10"),
    ("lamp_lesser", "Lesser Lamp", "ledger", "1 in 5"),
    ("lamp_standard", "Standard Lamp", "ledger", "1 in 12.5"),
    ("lamp_greater", "Greater Lamp", "ledger", "1 in 33"),
    ("lamp_radiant", "Radiant Lamp", "ledger", "1 in 200"),
    ("fragments", "Cosmetic fragments (three sets)", "ledger", "1 in 2"),
]:
    add(
        id=lid,
        name=lname,
        kind=lkind,
        rarity="common",
        status="existing",
        nod="world",
        sources=["workout"],
        sell=0,
        live=f"up to {cap} (live today)",
    )
for vid, vname, vslot in [
    ("llama_wool_scarf", "Llama Wool Scarf", "neck"),
    ("roadwarden_boots", "Roadwarden's Boots", "feet"),
    ("stoker_gauntlets", "Stoker's Gauntlets", "hands"),
    ("quarryman_ring", "Quarryman's Ring", "ring"),
    ("ironbelly_sash", "Ironbelly Sash", "cape"),
    ("willow_wreath", "Willow Wreath", "head"),
]:
    add(
        id=vid,
        name=vname,
        kind="cosmetic",
        slot=vslot,
        rarity="uncommon",
        status="existing",
        nod="world",
        sources=["award"],
        sell=3,
        set="willow" if vid == "willow_wreath" else None,
        concept="Paid once by a random-event visitor; never rolled.",
    )


# ---------------------------------------------------------------- derived fields
def grade(req):
    if not req:
        return "any"
    lvl = req[1]
    return "early" if lvl < 20 else "mid" if lvl < 45 else "late" if lvl < 70 else "end"


# Heavy weapons are the ones chalk helps: every barbell, the caber, the axle and the thick-handled dumbbell.
HEAVY = {
    "ironbound_barbell",
    "loaded_ironbound_barbell",
    "blued_steel_barbell",
    "star_iron_barbell",
    "lodestone_barbell",
    "larch_caber",
    "wheelwrights_axle",
    "inchworths_dumbbell",
}
for it in items:
    it["grade"] = grade(it["req"])
    it["heavy"] = it["id"] in HEAVY
    if it["id"] == "empty_shaker_flask":
        it["concept"] = "Junk on its own, and the vessel every shake is mixed in."

ids = [i["id"] for i in items]
dupes = {x for x in ids if ids.count(x) > 1}
if dupes:
    sys.exit(f"duplicate ids: {dupes}")
OUT.write_text(json.dumps(items, indent=1, ensure_ascii=False))
print(f"{len(items)} items ({sum(i['status'] == 'new' for i in items)} new) -> {OUT}")
