"""The world contract's registries (§2), Appendix A generation parameters,
Appendix D banned muscle-group names, Appendix E full biome records, the §5
node-stage socket table, the §9.4 banned vocabulary, the §4.4 step 16 integer
trig tables, and the markdown table/list parser that lets
`tests/test_foundations.py` (W-REG-01) prove none of this has drifted from
`docs/world/world-contract.md`.

Every registry below is copied digit for digit from the contract's tables, in
the document's order. Order is contract (§10): never reorder, never renumber,
never remove an entry -- only append.

This module holds data and a markdown parser only. No trigonometric library
function is ever called here (§8.2): `SIN_E9`/`COS_E9` are pasted literals
produced once by `gen_trig_tables.py`, committed beside this file.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

from . import CONTRACT_VERSION

__all__ = [
    "CONTRACT_VERSION",
    "GENERATOR_PREFIXES",
    "LEANS",
    "WEAKNESSES",
    "KIND_TAILS",
    "STAGE_RADIUS_DEFAULT",
    "BUDGETS",
    "CLASS_DEFAULT_HEIGHT_MM",
    "CLASS_MIN_FOOTPRINT_MM",
    "SIN_E9",
    "COS_E9",
    "SKILL_IDS",
    "BANNED_EXTRA_WORDS",
    "MUSCLE_GROUPS_APPENDIX_D",
    "BANNED",
    "VALENCES",
    "NodeKind",
    "LegKind",
    "Biome",
    "WeatherState",
    "LightRig",
    "PropClass",
    "Band",
    "NpcRole",
    "Boss",
    "GateVerb",
    "NodeStateSpec",
    "MusicSet",
    "GenParams",
    "GenParams110",
    "BiomeRates",
    "Species",
    "StageSocket",
    "NpcReaction",
    "NODE_KINDS",
    "LEG_KINDS",
    "BIOMES",
    "WEATHER_STATES",
    "LIGHT_RIGS",
    "PROP_CLASSES",
    "BANDS",
    "NPC_ROLES",
    "BOSSES",
    "GATE_VERBS",
    "NODE_STATES",
    "OVERLAYS",
    "MUSIC_SETS",
    "PARAMS_DEFAULT",
    "PARAMS_DEFAULT_1_1_0",
    "PARAMS_BY_GENERATOR",
    "GENERATOR_CONTRACTS",
    "BIOME_RATES_1_1_0",
    "GATHER_NAMES",
    "SPECIES",
    "eligible_species",
    "gather_tables",
    "kind_tails",
    "STAGE_SOCKETS",
    "REACTIONS",
    "registries_from_markdown",
    "node_kind_by_id",
    "biome_by_id",
    "biome_assets",
    "boss_by_id",
]

# --------------------------------------------------------------------------
# §4.4 step 16 -- integer trig tables. Pasted from `gen_trig_tables.py`'s
# output; never recomputed here.
#
# The contract writes the lookup literally as `SIN_E9[theta]` /
# `COS_E9[theta]` for `theta` in `[-60, 60]`. The raw pasted tuples below are
# indexed `0 .. 120` (i.e. `theta + 60`); `SIN_E9`/`COS_E9` themselves are
# `dict[int, int]` keyed directly by `theta` so the contract's own notation is
# exactly correct, and any `theta` outside `[-60, 60]` raises `KeyError`
# instead of Python's tuple silently wrapping negative indices around.
# --------------------------------------------------------------------------

_SIN_E9_TABLE: tuple[int, ...] = (
    -866025404, -857167301, -848048096, -838670568, -829037573, -819152044, -809016994, -798635510,
    -788010754, -777145961, -766044443, -754709580, -743144825, -731353702, -719339800, -707106781,
    -694658370, -681998360, -669130606, -656059029, -642787610, -629320391, -615661475, -601815023,
    -587785252, -573576436, -559192903, -544639035, -529919264, -515038075, -500000000, -484809620,
    -469471563, -453990500, -438371147, -422618262, -406736643, -390731128, -374606593, -358367950,
    -342020143, -325568154, -309016994, -292371705, -275637356, -258819045, -241921896, -224951054,
    -207911691, -190808995, -173648178, -156434465, -139173101, -121869343, -104528463, -87155743,
    -69756474, -52335956, -34899497, -17452406, 0, 17452406, 34899497, 52335956,
    69756474, 87155743, 104528463, 121869343, 139173101, 156434465, 173648178, 190808995,
    207911691, 224951054, 241921896, 258819045, 275637356, 292371705, 309016994, 325568154,
    342020143, 358367950, 374606593, 390731128, 406736643, 422618262, 438371147, 453990500,
    469471563, 484809620, 500000000, 515038075, 529919264, 544639035, 559192903, 573576436,
    587785252, 601815023, 615661475, 629320391, 642787610, 656059029, 669130606, 681998360,
    694658370, 707106781, 719339800, 731353702, 743144825, 754709580, 766044443, 777145961,
    788010754, 798635510, 809016994, 819152044, 829037573, 838670568, 848048096, 857167301,
    866025404,
)

_COS_E9_TABLE: tuple[int, ...] = (
    500000000, 515038075, 529919264, 544639035, 559192903, 573576436, 587785252, 601815023,
    615661475, 629320391, 642787610, 656059029, 669130606, 681998360, 694658370, 707106781,
    719339800, 731353702, 743144825, 754709580, 766044443, 777145961, 788010754, 798635510,
    809016994, 819152044, 829037573, 838670568, 848048096, 857167301, 866025404, 874619707,
    882947593, 891006524, 898794046, 906307787, 913545458, 920504853, 927183855, 933580426,
    939692621, 945518576, 951056516, 956304756, 961261696, 965925826, 970295726, 974370065,
    978147601, 981627183, 984807753, 987688341, 990268069, 992546152, 994521895, 996194698,
    997564050, 998629535, 999390827, 999847695, 1000000000, 999847695, 999390827, 998629535,
    997564050, 996194698, 994521895, 992546152, 990268069, 987688341, 984807753, 981627183,
    978147601, 974370065, 970295726, 965925826, 961261696, 956304756, 951056516, 945518576,
    939692621, 933580426, 927183855, 920504853, 913545458, 906307787, 898794046, 891006524,
    882947593, 874619707, 866025404, 857167301, 848048096, 838670568, 829037573, 819152044,
    809016994, 798635510, 788010754, 777145961, 766044443, 754709580, 743144825, 731353702,
    719339800, 707106781, 694658370, 681998360, 669130606, 656059029, 642787610, 629320391,
    615661475, 601815023, 587785252, 573576436, 559192903, 544639035, 529919264, 515038075,
    500000000,
)

assert len(_SIN_E9_TABLE) == 121 and len(_COS_E9_TABLE) == 121

SIN_E9: dict[int, int] = {theta: _SIN_E9_TABLE[theta + 60] for theta in range(-60, 61)}
COS_E9: dict[int, int] = {theta: _COS_E9_TABLE[theta + 60] for theta in range(-60, 61)}

# --------------------------------------------------------------------------
# §4.5 step 21 -- boss lean rotation order.
# --------------------------------------------------------------------------

LEANS: tuple[str, str, str] = ("max_hit", "accuracy", "defence")

# §2.8 -- boss weaknesses, the other closed vocabulary W-BOSS-01 checks.
WEAKNESSES: tuple[str, str, str, str] = ("crush", "pierce", "slash", "fire")

# --------------------------------------------------------------------------
# §10 -- registry prefixes a generator version draws over.
# --------------------------------------------------------------------------

GENERATOR_PREFIXES: dict[str, dict[str, int]] = {
    "1.0.0": {"biomes": 8, "weather": 6, "bosses": 9, "node_kinds": 6},
    "1.1.0": {"biomes": 8, "weather": 6, "bosses": 9, "node_kinds": 8, "species": 18},
}

# The contract version each generator stamps on what it makes (§10).
GENERATOR_CONTRACTS: dict[str, str] = {"1.0.0": "1.0.0", "1.1.0": "1.1.0"}

# --------------------------------------------------------------------------
# §2.1 -- Node kinds.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class NodeKind:
    ordinal: int
    id: str
    description: str
    stage: str


NODE_KINDS: tuple[NodeKind, ...] = (
    NodeKind(0, "waypoint", "nothing; a place on the road with a name", "stage_waypoint"),
    NodeKind(1, "campfire", "restore Energy, upgrade equipment, set the respawn point", "stage_campfire"),
    NodeKind(2, "merchant", "sell loot for coins; buy gear; one reforge service", "stage_merchant"),
    NodeKind(3, "treasure", "a guaranteed drop", "stage_treasure"),
    NodeKind(4, "event", "a clue scroll or a lamp", "stage_event"),
    NodeKind(5, "boss", "the region's encounter", "stage_boss"),
    NodeKind(6, "den", "one species, fought as often as the player likes", "stage_den"),
    NodeKind(7, "gather", "one yield per arrival from the node's gather table", "stage_gather"),
)

# --------------------------------------------------------------------------
# §2.2 -- Leg kinds.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class LegKind:
    ordinal: int
    id: str
    cost: str
    traversal: str
    shows_as: str


LEG_KINDS: tuple[LegKind, ...] = (
    LegKind(0, "road", "cost_mp from §4.4", "always", "the road"),
    LegKind(
        1,
        "shortcut",
        "cost_mp from §4.5, less than the road path it bypasses",
        "gated on `gate` (§2.9)",
        "a faded chalk path with a padlock at its start until unlocked",
    ),
)

# --------------------------------------------------------------------------
# §2.3 + Appendix E -- Biomes, full record.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Biome:
    ordinal: int
    id: str
    affinity: tuple[str, ...]
    floor_permille: int
    amplitude_mm: int
    base_mm: int
    water_mm: int | None
    water_side: str  # "none" | "both" | "right"
    road_style: str
    palette: tuple[str, str, str, str, str]  # sky, far, mid, ground, road
    props_near: tuple[tuple[str, int], ...]
    props_mid: tuple[tuple[str, int], ...]
    props_far: tuple[tuple[str, int], ...]
    framing: tuple[str, ...]
    focal: tuple[str, ...]
    sound: str
    heads: tuple[str, ...]
    tails: tuple[str, ...]
    # Appendix E, final paragraph: "Asset lists per class per biome are
    # `<class>_<biome-word>_01..03` in `contract.py`, and every biome's
    # `marker` assets are `marker_<biome-word>_01..03`". `assets(B, class)`
    # (§6.1's focal draw) and `row.assets` (§6.2 step 3's table-row draw) are
    # this: one three-id list per prop class the biome's near/mid/far tables
    # or `focal` mention. AMBIGUITY (reported, not resolved by the contract):
    # Appendix E's own framing column proves "<biome-word>" is not one fixed
    # word per biome -- e.g. high_fell frames `rock_fell_01` (word "fell",
    # matching `sound`) beside `tree_thorn_01` (word "thorn", matching
    # neither `sound` nor the rock word); shingle_coast pairs "shingle" and
    # "wind" the same way. The word therefore varies per class *within* a
    # biome and the contract gives no rule for choosing it. The literal
    # reading applied here: reuse the exact word `framing` already commits
    # for a class that appears there (extending its two given ids to three,
    # `_01.._03`, exactly as Appendix E's own ellipsis writes it); for a
    # class the biome's tables need but `framing` never names (framing only
    # ever draws `tree` or `rock`, per §6.2 step 2), fall back to the
    # biome's `sound` word, the only other single per-biome word the
    # contract supplies. `marker` always uses `sound`, per the paragraph's
    # own wording ("every biome's `marker` assets", one word, not per-class).
    # This is this implementation's choice, not a fact the contract states;
    # a Swift port must copy these ids verbatim rather than re-derive them.
    assets: tuple[tuple[str, tuple[str, str, str]], ...]
    marker_assets: tuple[str, str, str]


BIOMES: tuple[Biome, ...] = (
    Biome(
        0, "lowland_moor", (), 1000, 1500, 0, None, "none", "packed earth, trail stones",
        ("#9aa7b8", "#6b7a8c", "#6f7f5a", "#7c8a55", "#8a7a5a"),
        (("tree", 20), ("rock", 8)),
        (("tree", 10), ("rock", 6), ("ruin", 1)),
        (("tree", 5), ("rock", 3)),
        ("tree_moor_01", "rock_moor_01"),
        ("ruin", "tree"),
        "moor",
        ("Moor", "Grey", "Low", "Sedge", "Peat", "Long"),
        ("Gate", "Cairn", "Ford", "Hollow", "Rise", "Ditch"),
        (
            ("tree", ("tree_moor_01", "tree_moor_02", "tree_moor_03")),
            ("rock", ("rock_moor_01", "rock_moor_02", "rock_moor_03")),
            ("ruin", ("ruin_moor_01", "ruin_moor_02", "ruin_moor_03")),
        ),
        ("marker_moor_01", "marker_moor_02", "marker_moor_03"),
    ),
    Biome(
        1, "basalt_quarry", ("chest", "back", "shoulders", "quads", "glutes"), 350, 4000, 0, None, "none",
        "cut stone, sleepers",
        ("#8b8f96", "#4a4d55", "#55575e", "#5a5d63", "#45474d"),
        (("rock", 24), ("structure", 2)),
        (("rock", 12), ("ruin", 2), ("structure", 1)),
        (("rock", 6), ("ruin", 1)),
        ("rock_basalt_01", "rock_basalt_02"),
        ("ruin", "structure"),
        "quarry",
        ("Basalt", "Black", "Split", "Cold", "Hewn", "Slag"),
        ("Face", "Cut", "Tip", "Step", "Shelf", "Pit"),
        (
            ("rock", ("rock_basalt_01", "rock_basalt_02", "rock_basalt_03")),
            ("structure", ("structure_quarry_01", "structure_quarry_02", "structure_quarry_03")),
            ("ruin", ("ruin_quarry_01", "ruin_quarry_02", "ruin_quarry_03")),
        ),
        ("marker_quarry_01", "marker_quarry_02", "marker_quarry_03"),
    ),
    Biome(
        2, "pine_scarp", ("quads", "calves", "hamstrings"), 350, 8000, 0, None, "none",
        "switchback earth",
        ("#b7c4d1", "#4f6a5f", "#3e5a4a", "#4a5b3a", "#6e5f48"),
        (("tree", 28), ("rock", 6)),
        (("tree", 14), ("rock", 5), ("ruin", 1)),
        (("tree", 8), ("rock", 2)),
        ("tree_pine_01", "tree_pine_02"),
        ("tree", "ruin"),
        "scarp",
        ("Pine", "High", "Scarp", "Needle", "Ridge", "Far"),
        ("Path", "Ledge", "Turn", "Stair", "Crag", "Watch"),
        (
            ("tree", ("tree_pine_01", "tree_pine_02", "tree_pine_03")),
            ("rock", ("rock_scarp_01", "rock_scarp_02", "rock_scarp_03")),
            ("ruin", ("ruin_scarp_01", "ruin_scarp_02", "ruin_scarp_03")),
        ),
        ("marker_scarp_01", "marker_scarp_02", "marker_scarp_03"),
    ),
    Biome(
        3, "flooded_causeway", ("endurance", "conditioning"), 350, 300, -350, -50, "both",
        "raised causeway",
        ("#a9b7c6", "#6a7f8c", "#5f7a7a", "#566a66", "#7a7468"),
        (("rock", 6), ("structure", 3)),
        (("rock", 4), ("ruin", 2)),
        (("ruin", 1), ("rock", 2)),
        ("rock_wet_01", "rock_wet_02"),
        ("ruin", "structure"),
        "causeway",
        ("Drowned", "Reed", "Still", "Salt", "Grey", "Low"),
        ("Causeway", "Ford", "Shallows", "Stake", "Weir", "Mere"),
        (
            ("rock", ("rock_wet_01", "rock_wet_02", "rock_wet_03")),
            ("structure", ("structure_causeway_01", "structure_causeway_02", "structure_causeway_03")),
            ("ruin", ("ruin_causeway_01", "ruin_causeway_02", "ruin_causeway_03")),
        ),
        ("marker_causeway_01", "marker_causeway_02", "marker_causeway_03"),
    ),
    Biome(
        4, "shingle_coast", ("endurance", "conditioning"), 350, 600, -400, -50, "right",
        "shingle",
        ("#b9c9d6", "#7c8b96", "#8a8b7c", "#9a9484", "#8f8a7a"),
        (("rock", 12), ("tree", 4)),
        (("rock", 8), ("ruin", 1)),
        (("rock", 4), ("ruin", 1)),
        ("rock_shingle_01", "tree_wind_01"),
        ("ruin", "rock"),
        "coast",
        ("Shingle", "Salt", "Wind", "Gull", "Wrack", "Cold"),
        ("Strand", "Head", "Point", "Stair", "Reach", "Skerry"),
        (
            ("rock", ("rock_shingle_01", "rock_shingle_02", "rock_shingle_03")),
            ("tree", ("tree_wind_01", "tree_wind_02", "tree_wind_03")),
            ("ruin", ("ruin_coast_01", "ruin_coast_02", "ruin_coast_03")),
        ),
        ("marker_coast_01", "marker_coast_02", "marker_coast_03"),
    ),
    Biome(
        5, "still_grove", ("prayer", "flexibility"), 350, 1200, 0, None, "none",
        "mossed flags",
        ("#c5cfc0", "#5f7a5a", "#4e6a48", "#55703f", "#6d6a4a"),
        (("tree", 26), ("light", 2)),
        (("tree", 12), ("ruin", 1), ("structure", 1)),
        (("tree", 6),),
        ("tree_grove_01", "tree_grove_02"),
        ("structure", "tree"),
        "grove",
        ("Still", "Green", "Quiet", "Moss", "Deep", "Old"),
        ("Grove", "Shrine", "Well", "Bower", "Stone", "Yew"),
        (
            ("tree", ("tree_grove_01", "tree_grove_02", "tree_grove_03")),
            ("light", ("light_grove_01", "light_grove_02", "light_grove_03")),
            ("ruin", ("ruin_grove_01", "ruin_grove_02", "ruin_grove_03")),
            ("structure", ("structure_grove_01", "structure_grove_02", "structure_grove_03")),
        ),
        ("marker_grove_01", "marker_grove_02", "marker_grove_03"),
    ),
    Biome(
        6, "forge_road", ("chest", "triceps", "shoulders", "forearms"), 350, 400, 0, None, "none",
        "iron-shod road",
        ("#8d8378", "#5a4e46", "#5f5148", "#5a5048", "#3f3a36"),
        (("structure", 4), ("light", 3), ("rock", 6)),
        (("structure", 2), ("ruin", 2), ("rock", 4)),
        (("ruin", 2), ("rock", 2)),
        ("rock_cinder_01", "rock_cinder_02"),
        ("structure", "ruin"),
        "forge",
        ("Iron", "Ember", "Cinder", "Black", "Hammer", "Bell"),
        ("Road", "Yard", "Gate", "Chimney", "Trough", "Mile"),
        (
            ("structure", ("structure_forge_01", "structure_forge_02", "structure_forge_03")),
            ("light", ("light_forge_01", "light_forge_02", "light_forge_03")),
            ("rock", ("rock_cinder_01", "rock_cinder_02", "rock_cinder_03")),
            ("ruin", ("ruin_forge_01", "ruin_forge_02", "ruin_forge_03")),
        ),
        ("marker_forge_01", "marker_forge_02", "marker_forge_03"),
    ),
    Biome(
        7, "high_fell", ("core", "flexibility", "endurance"), 350, 6000, 0, None, "none",
        "sheep track",
        ("#c0cbd8", "#7d8896", "#6d7a6e", "#6f7d5e", "#7a7462"),
        (("rock", 10), ("tree", 4)),
        (("rock", 8), ("ruin", 1)),
        (("rock", 5), ("ruin", 1)),
        ("rock_fell_01", "tree_thorn_01"),
        ("ruin", "rock"),
        "fell",
        ("High", "Fell", "Wind", "Bare", "Thin", "Wide"),
        ("Top", "Saddle", "Tarn", "Edge", "Track", "Cairn"),
        (
            ("rock", ("rock_fell_01", "rock_fell_02", "rock_fell_03")),
            ("tree", ("tree_thorn_01", "tree_thorn_02", "tree_thorn_03")),
            ("ruin", ("ruin_fell_01", "ruin_fell_02", "ruin_fell_03")),
        ),
        ("marker_fell_01", "marker_fell_02", "marker_fell_03"),
    ),
)

# --------------------------------------------------------------------------
# §2.4 -- Weather states.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class WeatherState:
    ordinal: int
    id: str
    visibility_mm: int
    precipitation: str
    wind: str


WEATHER_STATES: tuple[WeatherState, ...] = (
    WeatherState(0, "clear", 300_000, "none", "still"),
    WeatherState(1, "overcast", 300_000, "none", "light"),
    WeatherState(2, "drizzle", 220_000, "light", "light"),
    WeatherState(3, "rain", 160_000, "heavy", "gusting"),
    WeatherState(4, "mist", 90_000, "none", "still"),
    WeatherState(5, "wind", 300_000, "none", "strong"),
)

# --------------------------------------------------------------------------
# §2.5 -- Light rigs.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class LightRig:
    ordinal: int
    id: str
    local_hours: str
    sun_elevation_deg: int
    key: str


LIGHT_RIGS: tuple[LightRig, ...] = (
    LightRig(0, "dawn", "[05, 08)", 8, "warm low, long shadows; `mist` visibility reads 60 000"),
    LightRig(1, "day", "[08, 17)", 45, "neutral"),
    LightRig(2, "dusk", "[17, 20)", 6, "warm low from the other side"),
    LightRig(3, "night", "[20, 05)", -20, "cool, aura at full effect"),
    LightRig(
        4, "storm",
        "replaces dawn, day and dusk when the weather is `rain`; never night",
        30, "flat, desaturated",
    ),
)

# --------------------------------------------------------------------------
# §2.6 -- Prop classes and bands.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class PropClass:
    ordinal: int
    id: str
    footprint_lo_mm: int | None
    footprint_hi_mm: int | None
    bands: tuple[str, ...]
    notes: str


PROP_CLASSES: tuple[PropClass, ...] = (
    PropClass(0, "tree", 400, 2000, ("near", "mid", "far"), "framing candidates"),
    PropClass(1, "rock", 300, 3000, ("near", "mid", "far"), ""),
    PropClass(2, "ruin", 1000, 6000, ("mid", "far"), "landmark candidates"),
    PropClass(3, "water", None, None, ("mid", "far"), "a plane at the biome's water height, never a prop mesh"),
    PropClass(4, "structure", 1000, 8000, ("near", "mid", "far"), "carts, stalls, gates, shrines"),
    PropClass(5, "marker", 100, 500, ("near",), "trail stones, cairns, signs"),
    PropClass(6, "light", 100, 1000, ("near", "mid"), "fires, lanterns; emissive"),
    PropClass(7, "creature", 200, 1500, ("mid", "far"), "wildlife; animated; never on the carriageway"),
    PropClass(8, "boss", 2000, 6000, ("stage",), "the boss mesh at `boss_mark`, authored facing +Z"),
)


@dataclass(frozen=True, slots=True)
class Band:
    id: str
    u_lo_mm: int | None
    u_hi_mm: int | None
    window_lo_mm: int | None
    window_hi_mm: int | None  # None means "+visibility" (far) or infinite (sky)
    purpose: str


BANDS: tuple[Band, ...] = (
    Band("near", 1_200, 8_000, -12_000, 15_000, "framing, markers, the stage"),
    Band("mid", 8_000, 40_000, -12_000, 60_000, "texture, the focal landmark"),
    Band("far", 40_000, 300_000, -12_000, None, "silhouettes, the horizon"),
    Band("sky", None, None, None, None, "light rig, weather"),
)

# Table-row prop budgets per band inside a vista window (§12 W-COMP-05).
BUDGETS: dict[str, int] = {"near": 16, "mid": 40, "far": 80}

# §11.3 class defaults used until a prop's own spec exists.
CLASS_DEFAULT_HEIGHT_MM: dict[str, int] = {
    "tree": 6000, "rock": 1500, "ruin": 5000, "structure": 3000,
    "marker": 800, "light": 1200, "creature": 1200, "boss": 4000,
}

# §2.6 footprint-radius lower bound per class (the class default footprint
# until a prop's own spec exists).
CLASS_MIN_FOOTPRINT_MM: dict[str, int] = {
    "tree": 400, "rock": 300, "ruin": 1000, "structure": 1000,
    "marker": 100, "light": 100, "creature": 200, "boss": 2000,
}

# --------------------------------------------------------------------------
# §2.7 -- NPC roles.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class NpcRole:
    ordinal: int
    id: str
    at_node_kind: str
    faces: str


NPC_ROLES: tuple[NpcRole, ...] = (
    NpcRole(0, "pedlar", "merchant", "the character mark"),
    NpcRole(1, "smith", "campfire (when upgrade is offered)", "the anvil"),
    NpcRole(2, "pilgrim", "event", "the road ahead"),
    NpcRole(3, "sentry", "boss (the gate keeper)", "the character mark"),
)

# --------------------------------------------------------------------------
# §2.8 -- Bosses.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Boss:
    ordinal: int
    id: str
    name: str
    tier: int
    lean: str
    weakness: str
    stage_radius_mm: int
    art: str


BOSSES: tuple[Boss, ...] = (
    Boss(0, "anvil", "The Anvil", 1, "max_hit", "crush", 8_000, "boss_anvil"),
    Boss(1, "warden", "The Drowned Warden", 1, "defence", "pierce", 8_000, "boss_warden"),
    Boss(2, "ash_king", "The Ash King", 2, "accuracy", "fire", 10_000, "boss_ash_king"),
    Boss(3, "cairn_wight", "The Cairn Wight", 2, "defence", "crush", 8_000, "boss_cairn_wight"),
    Boss(4, "reeve", "The Iron Reeve", 3, "max_hit", "slash", 10_000, "boss_reeve"),
    Boss(5, "pale_hart", "The Pale Hart", 3, "accuracy", "pierce", 12_000, "boss_pale_hart"),
    Boss(6, "moss_witch", "The Moss Witch", 1, "accuracy", "fire", 8_000, "boss_moss_witch"),
    Boss(7, "quarry_king", "The Quarry King", 2, "max_hit", "slash", 10_000, "boss_quarry_king"),
    Boss(8, "drowned_abbot", "The Drowned Abbot", 3, "defence", "crush", 10_000, "boss_drowned_abbot"),
)

# --------------------------------------------------------------------------
# §2.9 -- Traversal verbs (gates).
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class GateVerb:
    skills: tuple[str, ...]
    verb: str
    display: str
    glyph: str


GATE_VERBS: tuple[GateVerb, ...] = (
    GateVerb(("quads", "calves"), "climb", "Climb", "rock face"),
    GateVerb(("back", "biceps"), "haul", "Haul", "rope"),
    GateVerb(("chest", "triceps"), "force", "Force", "jammed door"),
    GateVerb(("shoulders",), "hoist", "Hoist", "portcullis"),
    GateVerb(("glutes", "hamstrings"), "leap", "Leap", "chasm"),
    GateVerb(("core",), "balance", "Balance", "beam"),
    GateVerb(("forearms",), "grip", "Grip", "chain"),
    GateVerb(("endurance",), "cross", "Cross", "moor"),
    GateVerb(("conditioning",), "sprint", "Dash", "timed gate"),
    GateVerb(("flexibility",), "squeeze", "Squeeze", "grate"),
    GateVerb(("prayer",), "walk_on_water", "Walk on water", "consecrated ford"),
)

# --------------------------------------------------------------------------
# §2.10 -- Node states and glyphs.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class NodeStateSpec:
    ordinal: int
    id: str
    meaning: str
    glyph: str


NODE_STATES: tuple[NodeStateSpec, ...] = (
    NodeStateSpec(0, "hidden", "beyond the reveal", "not drawn"),
    NodeStateSpec(1, "revealed", "visible, not yet reached", "outline"),
    NodeStateSpec(2, "reached", "the character has stood here", "filled"),
    NodeStateSpec(3, "spent", "its interaction is used up", "filled with a bar"),
)

# Boolean overlays drawn over the base glyph (§2.10).
OVERLAYS: tuple[str, ...] = ("respawn", "pile")

# --------------------------------------------------------------------------
# §2.11 -- Music sets.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class MusicSet:
    ordinal: int
    id: str
    driven_by: str


MUSIC_SETS: tuple[MusicSet, ...] = (
    MusicSet(0, "weight", "mean of the ten lifting skills (character contract §2.1 #0-#9)"),
    MusicSet(1, "drone", "prayer"),
    MusicSet(2, "tempo", "endurance, conditioning"),
    MusicSet(3, "air", "flexibility"),
)

# --------------------------------------------------------------------------
# Appendix A -- Generation parameters.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class GenParams:
    region_index: int = 0
    legs_min: int = 9
    legs_max: int = 15
    forks_max: int = 2
    shortcuts_max: int = 2
    leg_cost_min: int = 8
    leg_cost_max: int = 15
    metres_per_mp: int = 12
    largest_single_spend: int = 18
    reveal_legs: int = 4
    gate_ladder: tuple[int, ...] = (30, 40, 50, 60, 70, 80, 90)
    # One weight per skill, in character contract §2.1 order.
    gate_weights: tuple[int, ...] = (1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3, 1, 3, 3, 3)
    affinity_gain: int = 1000
    camp_gap_max: int = 5
    camp_first_max: int = 3


PARAMS_DEFAULT = GenParams()

# Appendix A's second table, from generator 1.1.0 (§4.10). They are kept out of
# `GenParams` because every field is written into the region document's
# `params`, so a new field there would change every 1.0.0 golden file.


@dataclass(frozen=True, slots=True)
class GenParams110(GenParams):
    boss_camp_gap_min: int = 3
    den_min: int = 1
    den_max: int = 2
    gather_min: int = 1
    gather_max: int = 2


PARAMS_DEFAULT_1_1_0 = GenParams110()

# The parameters each generator version reads and records.
PARAMS_BY_GENERATOR: dict[str, type[GenParams]] = {"1.0.0": GenParams, "1.1.0": GenParams110}


@dataclass(frozen=True, slots=True)
class BiomeRates:
    biome: str
    encounter_per_mille: int
    # Ids in the app's gather registry (game/sources/IronroadCore/GatherTables.swift),
    # in the order a gather node's draw indexes them.
    gather_tables: tuple[str, ...]


BIOME_RATES_1_1_0: tuple[BiomeRates, ...] = (
    BiomeRates("lowland_moor", 100, ("warren", "herb_patch")),
    BiomeRates("basalt_quarry", 100, ("spring",)),
    BiomeRates("pine_scarp", 150, ("herb_patch", "warren")),
    BiomeRates("flooded_causeway", 150, ("spring",)),
    BiomeRates("shingle_coast", 100, ("spring", "warren")),
    BiomeRates("still_grove", 150, ("orchard", "herb_patch", "spring")),
    BiomeRates("forge_road", 100, ("orchard", "spring")),
    BiomeRates("high_fell", 150, ("warren", "spring")),
)

# §9.2: a gather node takes the name of its own table, so a stop never promises
# what it does not hold. The app's names (game/sources/IronroadCore/GatherTables.swift).
GATHER_NAMES: dict[str, str] = {
    "orchard": "Orchard", "spring": "Spring", "herb_patch": "Herb Patch", "warren": "Warren",
}

# --------------------------------------------------------------------------
# The species registry (game/sources/IronroadCore/SpeciesRegistry.swift), as far as
# a den reads it (§4.10 step 14a): W-BOSS-04 holds the two together.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Species:
    id: str
    tier: int
    biomes: tuple[str, ...]
    boss: bool = False


SPECIES: tuple[Species, ...] = (
    Species("anvil", 1, (), True),
    Species("warden", 1, (), True),
    Species("ash_king", 2, (), True),
    Species("cairn_wight", 2, (), True),
    Species("reeve", 3, (), True),
    Species("pale_hart", 3, (), True),
    Species("moss_witch", 1, (), True),
    Species("quarry_king", 2, (), True),
    Species("drowned_abbot", 3, (), True),
    Species("moor_bandit", 1, ("lowland_moor", "shingle_coast")),
    Species("bog_zombie", 1, ("flooded_causeway", "shingle_coast")),
    Species("grove_sprite", 1, ("still_grove", "pine_scarp")),
    Species("quarry_ghoul", 2, ("basalt_quarry", "pine_scarp")),
    Species("dark_wizard", 2, ("forge_road", "high_fell", "still_grove")),
    Species("fell_wolf", 2, ("pine_scarp", "high_fell", "lowland_moor")),
    Species("iron_golem", 3, ("forge_road", "basalt_quarry")),
    Species("drowned_knight", 3, ("flooded_causeway", "shingle_coast")),
    Species("hart_stalker", 3, ("still_grove", "high_fell")),
)

# --------------------------------------------------------------------------
# §5 -- Node stage sockets, copied digit for digit. Grouping these into the
# per-stage `STAGES` mapping (and `stage_frame`/`sockets_world`) is
# `stages.py`'s job; this table is the raw contract data it builds on.
# --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class StageSocket:
    stage: str  # "all" applies to every stage
    socket: str
    x_mm: int
    y_mm: int
    z_mm: int
    yaw_deg: int
    what: str


STAGE_SOCKETS: tuple[StageSocket, ...] = (
    StageSocket("all", "character_mark", 0, 0, 0, 0, "the character stops here, facing +Z"),
    StageSocket("all", "pet_mark", 350, 0, -900, 0, "the active pet (= socket_pet)"),
    StageSocket("stage_waypoint", "marker", 900, 0, 600, 0, "a trail stone (marker)"),
    StageSocket("stage_campfire", "fire", 550, 0, 300, 0, "the fire (= socket_fire)"),
    StageSocket("stage_campfire", "bedroll", -600, 0, -100, 0, "the bedroll (= socket_bedroll)"),
    StageSocket("stage_campfire", "anvil", -1800, 0, 1200, 90, "the smith's anvil when upgrade is offered"),
    StageSocket("stage_campfire", "npc", -2300, 0, 1400, 90, "the smith, facing the anvil"),
    StageSocket("stage_merchant", "stall", -2200, 0, 1600, 90, "the cart or stall (structure, role stall)"),
    StageSocket("stage_merchant", "npc", -1600, 0, 1300, 129, "the pedlar, facing the character mark"),
    StageSocket("stage_treasure", "chest", 800, 0, 1000, 180, "the chest; opens on spent"),
    StageSocket("stage_event", "cairn", 0, 0, 1800, 0, "the cairn or sign"),
    StageSocket("stage_event", "npc", 1200, 0, 1600, 0, "the pilgrim, facing the road ahead"),
    StageSocket("stage_boss", "boss_mark", 0, 0, 6000, 180, "the boss, facing -Z (toward the character)"),
    StageSocket("stage_boss", "pile_mark", 1200, 0, 4000, 0, "the dropped pile after a death"),
    StageSocket("stage_boss", "sentry", -1500, 0, 2000, 143, "the gate keeper NPC, facing the character mark"),
    StageSocket(
        "stage_shortcut", "gate", 0, 0, 2000, 0,
        "the padlocked gate across the shortcut's start; open or locked per the gates input (§6)",
    ),
    StageSocket("stage_den", "monster_mark", 0, 0, 3000, 180, "the den's species, facing -Z (toward the character)"),
    StageSocket("stage_den", "pile_mark", 1200, 0, 2000, 0, "the dropped pile after a death at the den"),
    StageSocket(
        "stage_gather", "yield_mark", -600, 0, 800, 180,
        "the orchard, spring, herb patch or warren the character reaches for",
    ),
)

STAGE_RADIUS_DEFAULT = 4000

# §9.2: the tail vocabulary used for non-waypoint node kinds (a waypoint uses
# its band biome's own `tails`).
KIND_TAILS: dict[str, tuple[str, ...]] = {
    "campfire": ("Hearth", "Rest", "Stones"),
    "merchant": ("Pedlar", "Stall", "Cart"),
    "treasure": ("Cache", "Hoard"),
    "event": ("Cairn", "Sign"),
    # From generator 1.1.0. A gather node is named from GATHER_NAMES instead.
    "den": ("Den", "Lair", "Haunt"),
}

# --------------------------------------------------------------------------
# §5.1 -- NPC reaction schema. The registry is empty in generator 1.0
# (W-NPC-01); this dataclass is the closed-set schema a future entry must
# satisfy.
# --------------------------------------------------------------------------

VALENCES: tuple[str, str] = ("neutral", "admiring")


@dataclass(frozen=True, slots=True)
class NpcReaction:
    id: str
    clip: str
    line: str | None
    valence: str
    kill_count_min: int = 0

    def __post_init__(self) -> None:
        if self.valence not in VALENCES:
            raise ValueError(f"NpcReaction {self.id!r}: valence must be one of {VALENCES}, got {self.valence!r}")
        if self.kill_count_min < 0:
            raise ValueError(f"NpcReaction {self.id!r}: kill_count_min must be >= 0")


REACTIONS: tuple[NpcReaction, ...] = ()

# --------------------------------------------------------------------------
# §9.4 -- The banned vocabulary.
# --------------------------------------------------------------------------

# The character contract's fifteen skill ids (§2.1 there), hardcoded so the
# world package never imports the character package at runtime (only a test
# does, by path, per the plan).
SKILL_IDS: tuple[str, ...] = (
    "chest", "back", "shoulders", "biceps", "triceps", "forearms",
    "quads", "hamstrings", "glutes", "calves",
    "core", "endurance", "conditioning", "flexibility", "prayer",
)

BANNED_EXTRA_WORDS: tuple[str, ...] = (
    "muscle", "cardio", "lift", "lifting", "run", "running", "train", "training",
    "workout", "session", "set", "rep", "reps", "gym", "exercise", "stretch",
    "meditate", "meditation", "rest day",
)

# Appendix D. Hevy muscle-group names banned in display strings ("other" is
# an ordinary word and is explicitly not banned).
MUSCLE_GROUPS_APPENDIX_D: tuple[str, ...] = (
    "abdominals", "abductors", "adductors", "biceps", "calves", "cardio", "chest",
    "forearms", "full body", "glutes", "hamstrings", "lats", "lower back", "neck",
    "quadriceps", "shoulders", "traps", "triceps", "upper back",
)

BANNED: frozenset[str] = frozenset(
    word.lower() for word in (*SKILL_IDS, *BANNED_EXTRA_WORDS, *MUSCLE_GROUPS_APPENDIX_D)
)

# --------------------------------------------------------------------------
# Lookups.
# --------------------------------------------------------------------------


def node_kind_by_id(id: str) -> NodeKind:
    for kind in NODE_KINDS:
        if kind.id == id:
            return kind
    raise KeyError(id)


def biome_by_id(id: str) -> Biome:
    for biome in BIOMES:
        if biome.id == id:
            return biome
    raise KeyError(id)


def biome_assets(biome: Biome, cls: str) -> tuple[str, ...]:
    """`assets(B, class)` (§6.1, §6.2 step 3): the asset id list of `cls` in
    `biome.assets`. Raises `KeyError` if `biome` has no row for `cls`.
    """
    for row_cls, ids in biome.assets:
        if row_cls == cls:
            return ids
    raise KeyError(cls)


def kind_tails(generator: str) -> dict[str, tuple[str, ...]]:
    """The rows of `KIND_TAILS` a generator version names a node from."""
    placed = {k.id for k in NODE_KINDS[: GENERATOR_PREFIXES[generator]["node_kinds"]]}
    return {kind: tails for kind, tails in KIND_TAILS.items() if kind in placed}


def eligible_species(biome: str, tier: int, generator: str) -> tuple[Species, ...]:
    """§4.10: the lesser species that live in `biome` at `tier` or below, in
    registry order, from the prefix `generator` shipped with."""
    prefix = SPECIES[: GENERATOR_PREFIXES[generator]["species"]]
    return tuple(s for s in prefix if not s.boss and biome in s.biomes and s.tier <= tier)


def gather_tables(biome: str) -> tuple[str, ...]:
    """§4.10 step 14b: the gather tables a biome's draw indexes."""
    for rates in BIOME_RATES_1_1_0:
        if rates.biome == biome:
            return rates.gather_tables
    raise KeyError(biome)


def boss_by_id(id: str) -> Boss:
    for boss in BOSSES:
        if boss.id == id:
            return boss
    raise KeyError(id)


# --------------------------------------------------------------------------
# Markdown parser (for W-REG-01's drift check against the contract text).
# --------------------------------------------------------------------------

_HEADING_RE = re.compile(r"^(#{2,3})\s+(.*)$")
_SECTION_NUMBER_RE = re.compile(r"^(\d+(?:\.\d+)?)\.?\s")
_APPENDIX_RE = re.compile(r"^Appendix ([A-Z])\.")
_CODE_SPAN_RE = re.compile(r"`([^`]+)`")


def _section_key(heading_text: str) -> str:
    m = _SECTION_NUMBER_RE.match(heading_text)
    if m:
        return m.group(1)
    m = _APPENDIX_RE.match(heading_text)
    if m:
        return f"Appendix {m.group(1)}"
    return heading_text.strip()


def _protect_code_span_pipes(match: re.Match) -> str:
    # A cell can itself read "`|u|`" (an absolute-value bar): hide the pipes
    # inside a backtick span before splitting on "|", then let `_clean_cell`
    # see them restored.
    return match.group(0).replace("|", "\x00")


def _split_table_row(line: str) -> list[str]:
    line = line.strip()
    protected = re.sub(r"`[^`]*`", _protect_code_span_pipes, line)
    if protected.startswith("|"):
        protected = protected[1:]
    if protected.endswith("|"):
        protected = protected[:-1]
    return [_clean_cell(cell.replace("\x00", "|")) for cell in protected.split("|")]


def _clean_cell(cell: str) -> str:
    cell = cell.strip().replace("−", "-")
    return re.sub(r"\s+", " ", cell)


def _parse_markdown_table(table_lines: list[str]) -> list[dict[str, str]]:
    header = _split_table_row(table_lines[0])
    rows = []
    # table_lines[1] is the "|---|---|...|" separator row.
    for line in table_lines[2:]:
        cells = _split_table_row(line)
        if len(cells) != len(header):
            continue
        rows.append(dict(zip(header, cells)))
    return rows


def _parse_all_tables(section_lines: list[str]) -> list[list[dict[str, str]]]:
    tables = []
    i = 0
    n = len(section_lines)
    while i < n:
        if section_lines[i].strip().startswith("|"):
            block = []
            while i < n and section_lines[i].strip().startswith("|"):
                block.append(section_lines[i])
                i += 1
            if len(block) >= 2:
                tables.append(_parse_markdown_table(block))
        else:
            i += 1
    return tables


def _extract_code_terms(text: str) -> tuple[str, ...]:
    seen: list[str] = []
    for m in _CODE_SPAN_RE.finditer(text):
        term = m.group(1)
        if term not in seen:
            seen.append(term)
    return tuple(seen)


def registries_from_markdown(path) -> dict[str, dict[str, object]]:
    """Parse every `##`/`###` section of the contract at `path` keyed by its
    section number (e.g. `"2.1"`, `"5"`) or `"Appendix X"`.

    Each section maps to `{"tables": [...], "code_terms": (...), "text": str}`:
    `tables` is every markdown table found in the section (each a list of
    `{header: cell}` row dicts, in document order); `code_terms` is every
    backtick-quoted span in the section's text, de-duplicated in first-seen
    order (Appendix D's banned list is prose, not a table); `text` is the raw
    section body, for anything neither form covers (e.g. §9.4's inline list).

    Cell text is stripped, internal whitespace collapsed to one space, and
    the minus sign U+2212 ("−") normalised to ASCII "-". This covers
    every §2.n registry table, §5's stage table, and Appendix A/E's tables.
    """
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    sections: dict[str, dict[str, object]] = {}
    current_key: str | None = None
    current_lines: list[str] = []

    def flush() -> None:
        if current_key is None:
            return
        text = "\n".join(current_lines)
        sections[current_key] = {
            "tables": _parse_all_tables(current_lines),
            "code_terms": _extract_code_terms(text),
            "text": text,
        }

    for line in lines:
        heading = _HEADING_RE.match(line)
        if heading:
            flush()
            current_key = _section_key(heading.group(2))
            current_lines = []
        elif current_key is not None:
            current_lines.append(line)
    flush()
    return sections
