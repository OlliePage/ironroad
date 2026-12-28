"""Task 1 conformance: `contract.py`'s registries against the contract text
(W-REG-01), the closed-vocabulary checks that need no generator
(W-BIO-01, W-BOSS-01, W-BOSS-03, W-COPY-02, W-NPC-01), and the primitives
every other module builds on: `rng.py` (SplitMix64, FNV-1a 64, `Streams`,
`rnd`/`mm`), `noise.py` (`noise2`) and `document.py` (canonical/committed
JSON).

`registries_from_markdown` reads `docs/world/world-contract.md` itself, so a
change to the contract's tables that is not mirrored in `contract.py` fails
`test_W_REG_01_*` here -- that is the whole point of W-REG-01.
"""

from __future__ import annotations

import json
import math
import re
from pathlib import Path

import pytest

from ironroad_world import contract, document, noise, rng

CONTRACT_PATH = Path(__file__).resolve().parents[3] / "docs" / "world" / "world-contract.md"


@pytest.fixture(scope="module")
def sections():
    assert CONTRACT_PATH.is_file(), f"world contract not found at {CONTRACT_PATH}"
    return contract.registries_from_markdown(CONTRACT_PATH)


def _ints(text: str) -> list[int]:
    return [int(v) for v in re.findall(r"-?\d+", text)]


def _ints_thousands(text: str) -> list[int]:
    """Like `_ints`, but first collapses the contract's space thousands
    separator ("6 000" -> "6000") so a multi-digit-group number isn't split.
    """
    return _ints(re.sub(r"(?<=\d) (?=\d)", "", text))


def _dash_split(text: str) -> list[str]:
    """Split a "lo–hi" range cell (en dash) into its two sides."""
    return [p.strip() for p in text.split("–")]


# --------------------------------------------------------------------------
# W-REG-01 -- every §2 registry, Appendix A/D/E and §5 against the contract.
# --------------------------------------------------------------------------


def test_W_REG_01_node_kinds(sections):
    rows = sections["2.1"]["tables"][0]
    assert len(rows) == len(contract.NODE_KINDS)
    for row, kind in zip(rows, contract.NODE_KINDS):
        assert int(row["#"]) == kind.ordinal
        assert row["id"] == kind.id
        assert row["what happens there"] == kind.description
        assert row["stage (§5)"] == f"`{kind.stage}`"


def test_W_REG_01_leg_kinds(sections):
    rows = sections["2.2"]["tables"][0]
    assert len(rows) == len(contract.LEG_KINDS)
    for row, kind in zip(rows, contract.LEG_KINDS):
        assert int(row["#"]) == kind.ordinal
        assert row["id"] == kind.id
        assert row["shows as"] == kind.shows_as


def test_W_REG_01_biomes_main_table(sections):
    rows = sections["2.3"]["tables"][0]
    assert len(rows) == len(contract.BIOMES) == contract.GENERATOR_PREFIXES["1.0.0"]["biomes"]
    for row, biome in zip(rows, contract.BIOMES):
        assert int(row["#"]) == biome.ordinal
        assert row["id"] == biome.id
        affinity = () if row["affinity (skills)"] == "—" else tuple(
            s.strip() for s in row["affinity (skills)"].split(",")
        )
        assert affinity == biome.affinity
        assert int(row["floor (‰)"]) == biome.floor_permille
        assert int(row["amplitude (mm)"]) == biome.amplitude_mm
        assert int(row["base (mm)"]) == biome.base_mm
        water = None if row["water (mm)"] == "—" else int(row["water (mm)"])
        assert water == biome.water_mm
        assert row["water side"] == biome.water_side
        assert row["road style"] == biome.road_style


def _parse_prop_cell(text: str) -> tuple[tuple[str, int], ...]:
    if not text:
        return ()
    parts = [p.strip() for p in text.split(",")]
    result = []
    for part in parts:
        cls, count = part.rsplit(" ", 1)
        result.append((cls.strip(), int(count)))
    return tuple(result)


_ASSET_ID_RE = re.compile(r"^(tree|rock|ruin|structure|marker|light|creature)_[a-z]+_0[1-3]$")


def test_W_REG_01_biomes_appendix_e(sections):
    rows = sections["Appendix E"]["tables"][0]
    assert len(rows) == len(contract.BIOMES)
    for row, biome in zip(rows, contract.BIOMES):
        assert row["biome"] == biome.id
        assert tuple(row["palette (sky, far, mid, ground, road)"].split(" ")) == biome.palette
        assert _parse_prop_cell(row["props near"]) == biome.props_near
        assert _parse_prop_cell(row["props mid"]) == biome.props_mid
        assert _parse_prop_cell(row["props far"]) == biome.props_far
        assert tuple(s.strip() for s in row["framing"].split(",")) == biome.framing
        assert tuple(s.strip() for s in row["focal"].split(",")) == biome.focal
        assert row["sound"] == biome.sound
        assert tuple(s.strip() for s in row["heads"].split(",")) == biome.heads
        assert tuple(s.strip() for s in row["tails"].split(",")) == biome.tails

        # Appendix E's closing paragraph: assets live in contract.py as
        # `<class>_<biome-word>_01..03` per class, plus a `marker` list.
        # `biome.assets` must cover every class the near/mid/far tables and
        # `focal` actually use, every id must match the id grammar, and the
        # ids `framing` already commits to (§6.2 step 2 only ever draws
        # `tree`/`rock` framing candidates from this same list) must be a
        # subset of that class's asset list.
        classes_needed = {c for c, _ in (*biome.props_near, *biome.props_mid, *biome.props_far)}
        classes_needed |= set(biome.focal)
        asset_classes = {cls for cls, _ in biome.assets}
        assert classes_needed <= asset_classes, (biome.id, classes_needed - asset_classes)

        seen_classes = set()
        for cls, ids in biome.assets:
            assert cls not in seen_classes, f"{biome.id}: duplicate assets row for class {cls!r}"
            seen_classes.add(cls)
            assert len(ids) == 3
            for asset_id in ids:
                assert _ASSET_ID_RE.match(asset_id), f"{biome.id}: bad asset id {asset_id!r}"
                assert asset_id.startswith(cls + "_"), f"{biome.id}: {asset_id!r} not in class {cls!r}"

        framing_by_class: dict[str, list[str]] = {}
        for asset_id in biome.framing:
            framing_by_class.setdefault(asset_id.split("_", 1)[0], []).append(asset_id)
        for cls, framing_ids in framing_by_class.items():
            assert set(framing_ids) <= set(contract.biome_assets(biome, cls)), (
                biome.id, cls, framing_ids,
            )

        assert len(biome.marker_assets) == 3
        for asset_id in biome.marker_assets:
            assert _ASSET_ID_RE.match(asset_id)
            assert asset_id == f"marker_{biome.sound}_{asset_id[-2:]}"


def test_W_REG_01_weather_states(sections):
    rows = sections["2.4"]["tables"][0]
    assert len(rows) == len(contract.WEATHER_STATES) == contract.GENERATOR_PREFIXES["1.0.0"]["weather"]
    for row, state in zip(rows, contract.WEATHER_STATES):
        assert int(row["#"]) == state.ordinal
        assert row["id"] == state.id
        assert int(row["visibility (mm)"].replace(" ", "")) == state.visibility_mm
        assert row["precipitation"] == state.precipitation
        assert row["wind"] == state.wind


def test_W_REG_01_light_rigs(sections):
    rows = sections["2.5"]["tables"][0]
    assert len(rows) == len(contract.LIGHT_RIGS)
    for row, rig in zip(rows, contract.LIGHT_RIGS):
        assert int(row["#"]) == rig.ordinal
        assert row["id"] == rig.id
        assert row["local hours (half-open)"] == rig.local_hours
        assert int(row["sun elevation (°)"]) == rig.sun_elevation_deg
        assert row["key"] == rig.key


def test_W_REG_01_prop_classes_and_bands(sections):
    tables = sections["2.6"]["tables"]
    class_rows, band_rows = tables[0], tables[1]
    assert len(class_rows) == len(contract.PROP_CLASSES)
    for row, cls in zip(class_rows, contract.PROP_CLASSES):
        assert int(row["#"]) == cls.ordinal
        assert row["class"] == cls.id
        if row["footprint radius (mm)"] == "—":
            assert cls.footprint_lo_mm is None and cls.footprint_hi_mm is None
        else:
            lo, hi = _dash_split(row["footprint radius (mm)"])
            assert int(lo) == cls.footprint_lo_mm and int(hi) == cls.footprint_hi_mm
        bands_cell = row["bands allowed"]
        expected_bands = ("stage",) if bands_cell == "stage only" else tuple(
            s.strip() for s in bands_cell.split(",")
        )
        assert expected_bands == cls.bands
        assert row["notes"].replace("`", "") == cls.notes.replace("`", "")

    assert len(band_rows) == len(contract.BANDS)
    window_col = "vista window along `s` (mm from the character)"
    for row, band in zip(band_rows, contract.BANDS):
        assert row["band"] == band.id
        u_cell = row["`|u|` (mm)"]
        if u_cell == "—":
            assert band.u_lo_mm is None and band.u_hi_mm is None
        else:
            lo, hi = _dash_split(u_cell.replace(" ", ""))
            assert int(lo) == band.u_lo_mm and int(hi) == band.u_hi_mm
        assert row["purpose"] == band.purpose

        window_cell = row[window_col].replace(" ", "")
        if window_cell in ("—", "∞"):
            assert band.window_lo_mm is None and band.window_hi_mm is None
        elif "visibility" in window_cell:
            # far: "[-12000,+visibility]" -- open-ended upper bound.
            lo = _ints(window_cell.split(",")[0])[0]
            assert lo == band.window_lo_mm
            assert band.window_hi_mm is None
        else:
            lo, hi = _ints(window_cell)
            assert lo == band.window_lo_mm and hi == band.window_hi_mm


def test_W_REG_01_budgets_and_class_defaults(sections):
    # §6.5 W-COMP-05: "near <= 16, mid <= 40, far <= 80".
    budgets_text = sections["6.5"]["text"]
    near_budget, mid_budget, far_budget = _ints(
        re.search(r"near\s*.\s*(\d+),\s*mid\s*.\s*(\d+),\s*far\s*.\s*(\d+)", budgets_text).group(0)
    )
    assert contract.BUDGETS == {"near": near_budget, "mid": mid_budget, "far": far_budget}
    assert contract.BUDGETS == {"near": 16, "mid": 40, "far": 80}

    # §11.3: class default heights, in the same class order as PROP_CLASSES
    # (skipping `water`, which never has a height).
    heights_text = sections["11.3"]["text"]
    height_order = [c.id for c in contract.PROP_CLASSES if c.id != "water"]
    heights_sentence = re.search(r"`height_mm`:\s*([^.]+)\.", heights_text).group(1)
    height_values = _ints_thousands(heights_sentence)
    assert len(height_values) == len(height_order)
    expected_heights = dict(zip(height_order, height_values))
    assert contract.CLASS_DEFAULT_HEIGHT_MM == expected_heights

    # §11.3: "footprint_mm = the §2.6 minimum" until a prop's own spec exists,
    # i.e. the class default footprint is exactly each class's §2.6 lower
    # bound (water has none and is excluded).
    assert "the §2.6 minimum" in heights_text
    for cls in contract.PROP_CLASSES:
        if cls.id == "water":
            assert cls.id not in contract.CLASS_MIN_FOOTPRINT_MM
        else:
            assert contract.CLASS_MIN_FOOTPRINT_MM[cls.id] == cls.footprint_lo_mm


def test_W_REG_01_npc_roles(sections):
    rows = sections["2.7"]["tables"][0]
    assert len(rows) == len(contract.NPC_ROLES)
    for row, role in zip(rows, contract.NPC_ROLES):
        assert int(row["#"]) == role.ordinal
        assert row["id"] == role.id
        assert row["at node kind"] == role.at_node_kind
        assert row["faces"] == role.faces


def test_W_REG_01_bosses(sections):
    rows = sections["2.8"]["tables"][0]
    assert len(rows) == len(contract.BOSSES) == contract.GENERATOR_PREFIXES["1.0.0"]["bosses"]
    for row, boss in zip(rows, contract.BOSSES):
        assert int(row["#"]) == boss.ordinal
        assert row["id"] == boss.id
        assert row["name"] == boss.name
        assert int(row["tier"]) == boss.tier
        assert row["lean"] == boss.lean
        assert row["weakness"] == boss.weakness
        assert int(row["stage radius (mm)"].replace(" ", "")) == boss.stage_radius_mm
        assert row["art"] == boss.art


def test_W_REG_01_gate_verbs(sections):
    rows = sections["2.9"]["tables"][0]
    assert len(rows) == len(contract.GATE_VERBS)
    for row, verb in zip(rows, contract.GATE_VERBS):
        assert tuple(s.strip() for s in row["skill"].split(",")) == verb.skills
        assert row["verb"] == verb.verb
        assert row["display"] == verb.display
        assert row["gate glyph"] == verb.glyph


def test_W_REG_01_node_states(sections):
    rows = sections["2.10"]["tables"][0]
    assert len(rows) == len(contract.NODE_STATES)
    for row, spec in zip(rows, contract.NODE_STATES):
        assert int(row["#"]) == spec.ordinal
        assert row["state"] == spec.id
        assert row["meaning"] == spec.meaning
        assert row["glyph"] == spec.glyph


def test_W_REG_01_music_sets(sections):
    rows = sections["2.11"]["tables"][0]
    assert len(rows) == len(contract.MUSIC_SETS)
    for row, ms in zip(rows, contract.MUSIC_SETS):
        assert int(row["#"]) == ms.ordinal
        assert row["id"] == ms.id
        assert row["driven by (integer per-mille gain, §4.7)"].replace("–", "-") == ms.driven_by.replace("–", "-")


def test_W_REG_01_appendix_a_params(sections):
    rows = sections["Appendix A"]["tables"][0]
    by_name = {row["name"]: row for row in rows}
    p = contract.PARAMS_DEFAULT

    assert _ints(by_name["legs_min, legs_max"]["default"]) == [p.legs_min, p.legs_max]
    assert int(by_name["forks_max"]["default"]) == p.forks_max
    assert int(by_name["shortcuts_max"]["default"]) == p.shortcuts_max
    assert _ints(by_name["leg_cost_min, leg_cost_max"]["default"]) == [p.leg_cost_min, p.leg_cost_max]
    assert int(by_name["metres_per_mp"]["default"]) == p.metres_per_mp
    assert int(by_name["largest_single_spend"]["default"]) == p.largest_single_spend
    assert int(by_name["reveal_legs"]["default"]) == p.reveal_legs
    assert tuple(_ints(by_name["gate_ladder"]["default"])) == p.gate_ladder
    assert tuple(_ints(by_name["gate_weights"]["default"])) == p.gate_weights
    assert int(by_name["affinity_gain"]["default"]) == p.affinity_gain
    assert int(by_name["camp_gap_max"]["default"]) == p.camp_gap_max
    assert int(by_name["camp_first_max"]["default"]) == p.camp_first_max
    assert int(by_name["region_index"]["default"]) == p.region_index


def test_W_REG_01_stage_sockets(sections):
    rows = sections["5"]["tables"][0]
    assert len(rows) == len(contract.STAGE_SOCKETS)
    for row, socket in zip(rows, contract.STAGE_SOCKETS):
        assert row["stage"] == socket.stage
        assert row["socket"].strip("`") == socket.socket
        x, y, z = _ints(row["position (x, y, z) mm"])
        assert (x, y, z) == (socket.x_mm, socket.y_mm, socket.z_mm)
        assert int(row["yaw (°)"]) == socket.yaw_deg


def test_W_REG_01_banned_vocabulary(sections):
    appendix_d_terms = set(sections["Appendix D"]["code_terms"]) - {"other"}
    assert appendix_d_terms == set(contract.MUSCLE_GROUPS_APPENDIX_D)

    section_9_4_terms = set(sections["9.4"]["code_terms"])
    structural = {"name", "heads", "tails", "kind", "biome", "gate.skill", "boss.id", "ironroad_world.copy.BANNED"}
    extra_words_in_doc = section_9_4_terms - structural
    assert extra_words_in_doc == set(contract.BANNED_EXTRA_WORDS)

    # Every character-contract skill id is named as banned by §9.4's prose.
    assert "any skill id of the character contract" in sections["9.4"]["text"]

    assert contract.BANNED == frozenset(
        w.lower() for w in (*contract.SKILL_IDS, *contract.BANNED_EXTRA_WORDS, *contract.MUSCLE_GROUPS_APPENDIX_D)
    )


def test_W_REG_01_generator_prefixes_match_registry_lengths():
    for prefixes in contract.GENERATOR_PREFIXES.values():
        assert prefixes["biomes"] == len(contract.BIOMES)
        assert prefixes["weather"] == len(contract.WEATHER_STATES)
        assert prefixes["bosses"] == len(contract.BOSSES)
    newest = contract.GENERATOR_PREFIXES["1.1.0"]
    assert newest["node_kinds"] == len(contract.NODE_KINDS)
    assert newest["species"] == len(contract.SPECIES)


def test_W_REG_01_trig_tables_match_recomputation():
    """§4.4 step 16: `SIN_E9`/`COS_E9` are `round(sin/cos(theta deg) * 1e9)`
    for `theta` in `[-60, 60]`, `round` being `rnd` (half away from zero).
    Recomputed here with `math.sin`/`math.cos` -- the only place in the test
    suite that calls them for this purpose, so `contract.py` need not.
    """
    for theta in range(-60, 61):
        radians = math.radians(theta)
        assert contract.SIN_E9[theta] == rng.rnd(math.sin(radians) * 1_000_000_000)
        assert contract.COS_E9[theta] == rng.rnd(math.cos(radians) * 1_000_000_000)


def test_W_REG_01_trig_tables_indexed_literally_by_theta_including_negative():
    """The contract writes the lookup literally as `SIN_E9[theta]` for `theta`
    in `[-60, 60]` (§4.4 step 16). `SIN_E9`/`COS_E9` must therefore be
    indexable by a *negative* `theta` directly (not `theta + 60`), and a
    `theta` outside `[-60, 60]` must fail loudly rather than Python's tuple
    negative-index wraparound silently returning the wrong entry.
    """
    assert contract.SIN_E9[-25] == -422618262
    assert contract.SIN_E9[0] == 0
    assert contract.SIN_E9[25] == 422618262
    assert contract.COS_E9[-60] == 500_000_000
    assert contract.COS_E9[60] == 500_000_000
    assert contract.COS_E9[0] == 1_000_000_000

    for bad_theta in (-61, 61, -1000, 1000):
        with pytest.raises(KeyError):
            contract.SIN_E9[bad_theta]
        with pytest.raises(KeyError):
            contract.COS_E9[bad_theta]


def test_W_REG_01_leans_order_and_kind_tails():
    assert contract.LEANS == ("max_hit", "accuracy", "defence")
    first = {
        "campfire": ("Hearth", "Rest", "Stones"),
        "merchant": ("Pedlar", "Stall", "Cart"),
        "treasure": ("Cache", "Hoard"),
        "event": ("Cairn", "Sign"),
    }
    assert contract.kind_tails("1.0.0") == first
    assert contract.kind_tails("1.1.0") == contract.KIND_TAILS == {**first, "den": ("Den", "Lair", "Haunt")}
    # A gather is named for its own table.
    assert set(contract.GATHER_NAMES) == {t for r in contract.BIOME_RATES_1_1_0 for t in r.gather_tables}
    assert contract.STAGE_RADIUS_DEFAULT == 4000


def test_W_REG_01_params_1_1_0(sections):
    rows = sections["Appendix A"]["tables"][1]
    by_name = {row["name"]: row for row in rows}
    p = contract.PARAMS_DEFAULT_1_1_0

    assert set(by_name) == {"boss_camp_gap_min", "den_min, den_max", "gather_min, gather_max"}
    assert int(by_name["boss_camp_gap_min"]["default"]) == p.boss_camp_gap_min
    assert _ints(by_name["den_min, den_max"]["default"]) == [p.den_min, p.den_max]
    assert _ints(by_name["gather_min, gather_max"]["default"]) == [p.gather_min, p.gather_max]


def test_W_REG_01_biome_rates_1_1_0(sections):
    rows = sections["Appendix A"]["tables"][2]
    assert [row["biome"] for row in rows] == [r.biome for r in contract.BIOME_RATES_1_1_0]
    for row, rates in zip(rows, contract.BIOME_RATES_1_1_0):
        assert int(row["encounter ‰"]) == rates.encounter_per_mille
        assert tuple(t.strip() for t in row["gather tables"].split(",")) == rates.gather_tables


# --------------------------------------------------------------------------
# W-GEN-03 (contract half) -- generator 1.1.0's own values are ones its §4.10
# rules can satisfy. The generation half is in test_generate.py.
# --------------------------------------------------------------------------


def test_W_GEN_03_1_1_0_values_are_satisfiable():
    pending = params = contract.PARAMS_DEFAULT_1_1_0
    # §4.10's step 5' moves the last campfire back to depth
    # n_legs - boss_camp_gap_min. At camp_gap_max or more the walk would reach
    # the boss owing another campfire and place it inside the gap again, and
    # the first campfire must still fit in front of the moved one.
    assert 1 <= pending.boss_camp_gap_min < params.camp_gap_max
    assert params.camp_first_max + pending.boss_camp_gap_min <= params.legs_min
    assert 0 <= pending.den_min <= pending.den_max
    assert 0 <= pending.gather_min <= pending.gather_max

    assert [r.biome for r in contract.BIOME_RATES_1_1_0] == [b.id for b in contract.BIOMES]
    for rates in contract.BIOME_RATES_1_1_0:
        assert 0 <= rates.encounter_per_mille <= 1000, rates.biome
        assert rates.gather_tables, f"{rates.biome} has no gather table for its gather nodes to draw"
        assert len(set(rates.gather_tables)) == len(rates.gather_tables), rates.biome


# --------------------------------------------------------------------------
# W-BIO-01 -- every biome's floor > 0; every weight > 0 from any skill
# vector; a fully trained affinity adds exactly `affinity_gain`.
# --------------------------------------------------------------------------


def _u(level: int) -> int:
    return ((level - 1) * 1000) // 98


def _biome_weight(biome: contract.Biome, levels: dict[str, int], affinity_gain: int) -> int:
    if not biome.affinity:
        return biome.floor_permille
    total = sum(_u(levels[skill]) for skill in biome.affinity)
    return biome.floor_permille + (affinity_gain * total) // (1000 * len(biome.affinity))


@pytest.mark.parametrize(
    "levels",
    [
        {s: 1 for s in contract.SKILL_IDS},
        {s: 99 for s in contract.SKILL_IDS},
        {s: (i % 99) + 1 for i, s in enumerate(contract.SKILL_IDS)},
    ],
)
def test_W_BIO_01_every_floor_positive_and_every_weight_positive(levels):
    for biome in contract.BIOMES:
        assert biome.floor_permille > 0
        assert _biome_weight(biome, levels, contract.PARAMS_DEFAULT.affinity_gain) > 0


def test_W_BIO_01_full_affinity_adds_exactly_affinity_gain():
    for biome in contract.BIOMES:
        if not biome.affinity:
            continue
        levels = {s: 1 for s in contract.SKILL_IDS}
        for s in biome.affinity:
            levels[s] = 99
        weight = _biome_weight(biome, levels, contract.PARAMS_DEFAULT.affinity_gain)
        assert weight - biome.floor_permille == contract.PARAMS_DEFAULT.affinity_gain


# --------------------------------------------------------------------------
# W-BOSS-01 / W-BOSS-03
# --------------------------------------------------------------------------


def test_W_BOSS_01_leans_and_weaknesses_are_closed_and_not_fitness_terms():
    for boss in contract.BOSSES:
        assert boss.lean in contract.LEANS
        assert boss.weakness in contract.WEAKNESSES
    for term in (*contract.LEANS, *contract.WEAKNESSES):
        assert term.lower() not in contract.BANNED


def test_W_BOSS_03_every_tier_has_all_three_leans():
    tiers = {boss.tier for boss in contract.BOSSES}
    for tier in tiers:
        leans_at_tier = {boss.lean for boss in contract.BOSSES if boss.tier == tier}
        assert leans_at_tier == set(contract.LEANS)


# --------------------------------------------------------------------------
# W-COPY-02 -- every §2.9 display form is clear of the banned list.
# --------------------------------------------------------------------------


def _contains_banned(text: str) -> str | None:
    lowered = text.lower()
    for word in contract.BANNED:
        if re.search(r"\b" + re.escape(word) + r"\b", lowered):
            return word
    return None


def test_W_COPY_02_gate_verb_display_forms_are_clear():
    for verb in contract.GATE_VERBS:
        hit = _contains_banned(verb.display)
        assert hit is None, f"{verb.display!r} contains banned word {hit!r}"


# --------------------------------------------------------------------------
# W-NPC-01 -- the reaction registry is empty in 1.0; the schema is closed.
# --------------------------------------------------------------------------


def test_W_NPC_01_reactions_empty_and_schema_closed():
    assert contract.REACTIONS == ()
    assert contract.VALENCES == ("neutral", "admiring")

    ok = contract.NpcReaction(id="x", clip="wave", line=None, valence="admiring")
    assert ok.valence == "admiring"

    with pytest.raises(ValueError):
        contract.NpcReaction(id="bad", clip="wave", line=None, valence="disappointed")

    with pytest.raises(ValueError):
        contract.NpcReaction(id="bad", clip="wave", line=None, valence="neutral", kill_count_min=-1)


# --------------------------------------------------------------------------
# rng.py -- SplitMix64 / FNV-1a 64 reference values.
# --------------------------------------------------------------------------


def test_splitmix64_reference_values():
    state1, out1 = rng.splitmix64_next(0)
    assert out1 == 0xE220A8397B1DCDAF
    _, out2 = rng.splitmix64_next(state1)
    assert out2 == 0x6E789E6AA1B965F4


def test_fnv1a64_reference_value():
    assert rng.fnv1a64(b"") == 0xCBF29CE484222325


def test_fnv1a64_known_nonempty_value():
    # Independently computed FNV-1a 64 of b"a": a second fixed point besides
    # the empty-string reference value.
    h = 0xCBF29CE484222325
    h = ((h ^ ord("a")) * 0x00000100000001B3) & rng.MASK
    assert rng.fnv1a64(b"a") == h


def test_stream_key_bytes_signed_ordinal_encoding():
    key = rng.stream_key_bytes(0, "n", (-1,))
    # seed (8 bytes of 0) + name "n" (1 byte) + ordinal -1 as 8 BE two's-complement bytes.
    assert key == (0).to_bytes(8, "big") + b"n" + b"\xff" * 8
    key_pos = rng.stream_key_bytes(1, "n", (1,))
    assert key_pos == (1).to_bytes(8, "big") + b"n" + (1).to_bytes(8, "big")


# --------------------------------------------------------------------------
# rng.py -- Streams: memoisation, draw/draw_weighted, errors.
# --------------------------------------------------------------------------


def test_streams_memoisation_advances_and_fresh_streams_reproduce():
    s = rng.Streams(seed=42)
    a = s.draw("x", 0, 1_000_000, 0)
    b = s.draw("x", 0, 1_000_000, 0)  # same key: a redraw, advances the state again
    # A redraw on the same stream key must not repeat the same value: the
    # state genuinely advanced between the two draws (§4.0: "persists for the
    # rest of the generate call ... every draw on it advances it exactly
    # once"). With a wide range (0..1_000_000) a collision is astronomically
    # unlikely, so this pins advancement, not just distinctness by luck.
    assert a != b
    # The state after two draws is not the freshly-seeded state: it advanced.
    assert s._states[("x", (0,))] != rng.fnv1a64(rng.stream_key_bytes(42, "x", (0,)))
    # Pin the exact post-draw state: one SplitMix64 step from the seed state,
    # taken twice (one per draw), not the seed state itself.
    seed_state = rng.fnv1a64(rng.stream_key_bytes(42, "x", (0,)))
    state_after_1, _ = rng.splitmix64_next(seed_state)
    state_after_2, _ = rng.splitmix64_next(state_after_1)
    assert s._states[("x", (0,))] == state_after_2

    s2 = rng.Streams(seed=42)
    a2 = s2.draw("x", 0, 1_000_000, 0)
    b2 = s2.draw("x", 0, 1_000_000, 0)
    assert (a, b) == (a2, b2)

    # A different ordinal is a different stream: independent of ("x", (0,)).
    c = s.draw("x", 0, 1_000_000, 1)
    s3 = rng.Streams(seed=42)
    c3 = s3.draw("x", 0, 1_000_000, 1)
    assert c == c3


def test_draw_is_lo_plus_next_mod_span_golden_values():
    """§8.1: `draw` returns exactly `lo + (next() mod (hi - lo + 1))`, and each
    draw on a stream key advances that stream's state (§4.0). Golden values
    derived independently from `splitmix64_next`/`fnv1a64`/`stream_key_bytes`
    directly (not by calling `Streams.draw`), so this fails if `draw`'s
    formula, its `%`, or its persistence across calls regresses.
    """
    seed_state = rng.fnv1a64(rng.stream_key_bytes(9, "length", ()))
    state1, output1 = rng.splitmix64_next(seed_state)
    state2, output2 = rng.splitmix64_next(state1)
    expected_first = 9 + (output1 % 7)
    expected_second = 9 + (output2 % 7)

    s = rng.Streams(seed=9)
    first = s.draw("length", 9, 15)
    second = s.draw("length", 9, 15)
    assert first == expected_first
    assert second == expected_second
    # A fresh Streams with the same seed reproduces the first draw exactly.
    assert rng.Streams(seed=9).draw("length", 9, 15) == expected_first


def test_draw_bounds_and_lo_gt_hi_is_error():
    s = rng.Streams(seed=7)
    for _ in range(200):
        v = s.draw("bounded", 5, 9)
        assert 5 <= v <= 9
    with pytest.raises(ValueError):
        s.draw("bad", 5, 4)


def test_draw_single_value_range_is_constant():
    s = rng.Streams(seed=7)
    for i in range(20):
        assert s.draw("single", 3, 3, i) == 3


def test_draw_weighted_distribution_and_zero_sum_is_error():
    s = rng.Streams(seed=99)
    counts = [0, 0, 0]
    for i in range(3000):
        idx = s.draw_weighted("w", [1, 0, 3], i)
        counts[idx] += 1
    assert counts[1] == 0  # zero-weight index never chosen
    assert counts[0] > 0 and counts[2] > 0
    assert counts[2] > counts[0]  # weight 3 chosen roughly 3x as often as weight 1

    with pytest.raises(ValueError):
        s.draw_weighted("zero", [0, 0, 0])


def test_draw_weighted_boundaries_exact():
    # `draw_weighted("boundary", [2, 1], i)` for a fresh ordinal `i` is an
    # independent stream keyed only by `("boundary", (i,))`; compute the same
    # raw SplitMix64 output on an unrelated fresh `Streams` and check the
    # returned index matches the boundary formula exactly (`i < 2` -> index 0
    # of `sum(weights[:0]) <= r < sum(weights[:1])`, else index 1).
    s = rng.Streams(seed=123)
    for i in range(500):
        raw_output = rng.Streams(seed=123)._advance("boundary", (i,))
        expected_idx = 0 if (raw_output % 3) < 2 else 1

        idx = s.draw_weighted("boundary", [2, 1], i)
        assert idx == expected_idx
        assert idx in (0, 1)


# --------------------------------------------------------------------------
# rng.py -- rnd/mm ties (half away from zero).
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "x,expected",
    [
        (0.5, 1),
        (-0.5, -1),
        (1.5, 2),
        (-1.5, -2),
        (2.5, 3),
        (-2.5, -3),
        (0.4999999, 0),
        (-0.4999999, 0),
        (0.0, 0),
        (-0.0, 0),
        (3.0, 3),
        (-3.0, -3),
    ],
)
def test_rnd_half_away_from_zero_ties(x, expected):
    assert rng.rnd(x) == expected


def test_mm_matches_rnd():
    for x in (0.5, -0.5, 1234.5, -1234.5, 100.1, -100.9):
        assert rng.mm(x) == rng.rnd(x)


# --------------------------------------------------------------------------
# noise.py -- noise2 properties.
# --------------------------------------------------------------------------


def test_noise2_in_unit_interval_and_reproducible():
    s = rng.Streams(seed=1234)
    for x, y in [(0.0, 0.0), (0.37, 12.9), (-5.5, 3.25), (100.001, -100.001)]:
        v = noise.noise2(s, x, y)
        assert 0.0 <= v <= 1.0
        # Same instance, same point: cached lattice, identical value, no
        # extra draws (memoisation).
        before = dict(s.noise_lattice)
        v_again = noise.noise2(s, x, y)
        assert v_again == v
        assert s.noise_lattice == before

    s2 = rng.Streams(seed=1234)
    for x, y in [(0.0, 0.0), (0.37, 12.9), (-5.5, 3.25), (100.001, -100.001)]:
        assert noise.noise2(s2, x, y) == noise.noise2(rng.Streams(seed=1234), x, y)


def test_noise2_lattice_corner_drawn_once_across_calls():
    s = rng.Streams(seed=5)
    noise.noise2(s, 0.25, 0.25)
    calls_after_first = len(s._states)
    noise.noise2(s, 0.75, 0.75)  # shares all four corners (0,0),(1,0),(0,1),(1,1)
    calls_after_second = len(s._states)
    assert calls_after_second == calls_after_first


def test_noise2_exact_value_at_integer_lattice_point():
    # At an exact lattice point (fx = fy = 0) noise2(i, j) must equal the
    # lattice draw itself, since q(0) = 0 collapses every interpolation.
    s = rng.Streams(seed=77)
    v = noise.noise2(s, 3.0, -2.0)
    expected = rng.Streams(seed=77).draw("noise", 0, 65535, 3, -2) / 65535
    assert v == expected


def test_noise2_interpolated_golden_value_pins_fade_and_axis_order():
    # An asymmetric fractional point (fx != fy) computed independently from
    # the four raw lattice draws, §8.2's fade polynomial and its lerp nesting
    # -- not by calling noise2 or _fade/_lerp -- so this fails if the fade
    # constants (10, 6, 15), the lerp axis order (x first, then y), or the
    # interpolation formula itself drift from the contract text.
    x, y = 4.25, -1.25  # i=4, j=-2, fx=0.25, fy=0.75
    v00 = rng.Streams(seed=2024).draw("noise", 0, 65535, 4, -2) / 65535
    v10 = rng.Streams(seed=2024).draw("noise", 0, 65535, 5, -2) / 65535
    v01 = rng.Streams(seed=2024).draw("noise", 0, 65535, 4, -1) / 65535
    v11 = rng.Streams(seed=2024).draw("noise", 0, 65535, 5, -1) / 65535

    def q(t):
        return t * t * t * (t * (t * 6 - 15) + 10)

    def lerp(a, b, w):
        return a + (b - a) * w

    expected = lerp(lerp(v00, v10, q(0.25)), lerp(v01, v11, q(0.25)), q(0.75))
    assert noise.noise2(rng.Streams(seed=2024), x, y) == expected


# --------------------------------------------------------------------------
# document.py -- canonical / committed JSON round trip.
# --------------------------------------------------------------------------


def test_canonical_json_sorts_keys_and_has_no_whitespace():
    got = document.canonical_json({"b": 1, "a": [1, 2, 3]})
    assert got == b'{"a":[1,2,3],"b":1}'


def test_canonical_json_rejects_float():
    with pytest.raises(ValueError):
        document.canonical_json({"a": 1.5})


def test_canonical_json_rejects_nested_float():
    with pytest.raises(ValueError):
        document.canonical_json({"a": [1, {"b": 2.0}]})


def test_canonical_json_ascii_escapes_are_lowercase():
    got = document.canonical_json({"name": "Möor"})
    assert b"\\u00f6" in got
    assert b"\\u00F6" not in got


def test_canonical_json_accepts_bool_none_and_returns_bytes():
    got = document.canonical_json({"a": True, "b": None, "c": 3})
    assert isinstance(got, bytes)
    assert json.loads(got.decode("utf-8")) == {"a": True, "b": None, "c": 3}


def test_canonical_json_rejects_non_string_keys():
    with pytest.raises(ValueError):
        document.canonical_json({1: "a"})


def test_committed_json_is_pretty_and_newline_terminated_and_round_trips():
    doc = {"contract": "1.0.0", "levels": [1, 2, 3], "nested": {"z": 1, "a": 2}}
    committed = document.committed_json(doc)
    assert committed.endswith("\n")
    assert committed == json.dumps(doc, sort_keys=True, indent=2, ensure_ascii=True) + "\n"
    assert json.loads(committed) == doc


def test_sha256_canonical_matches_manual_hash():
    import hashlib

    doc = {"a": 1, "b": [1, 2]}
    assert document.sha256_canonical(doc) == hashlib.sha256(document.canonical_json(doc)).hexdigest()


def test_canonical_and_committed_agree_on_the_same_document():
    doc = {"contract": "1.0.0", "seed": "000000000000002a", "levels": [1, 2, 3], "flag": True, "empty": None}
    canonical = document.canonical_json(doc)
    committed = document.committed_json(doc)
    assert json.loads(canonical) == json.loads(committed) == doc
