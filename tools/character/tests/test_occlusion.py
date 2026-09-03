"""T-OCC-01..04: the occlusion resolver's test vectors (§5).

- T-OCC-01: the union of every worn item's hidden vertices.
- T-OCC-02: the halo hidden by any head item, or by a cape item that
  declares it.
- T-OCC-03: the halo's aura-tier gate (visible only at tier 4).
- T-OCC-04: the worn pack (`pack_worn`) hidden under a cape.

Plus the coverage report and the weapon/shield camp-state rule from §5,
which the resolver also implements.
"""

from __future__ import annotations

from ironroad_character import occlusion
from ironroad_character.occlusion import WornItem


def _item(id, slot, hidden_vertices=(), occludes=(), coverage=None):
    return WornItem(
        id=id,
        slot=slot,
        hidden_vertices=tuple(hidden_vertices),
        occludes=tuple(occludes),
        coverage=coverage or {},
    )


# --------------------------------------------------------------------------
# T-OCC-01: union of hidden vertices
# --------------------------------------------------------------------------


def test_T_OCC_01_hidden_vertices_is_the_union_across_worn_items():
    tunic = _item("tunic_linen", "body", hidden_vertices=(1, 2, 3))
    trousers = _item("wool_trousers", "legs", hidden_vertices=(3, 4, 5))
    worn = {"body": tunic, "legs": trousers}
    result = occlusion.resolve(worn, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset({1, 2, 3, 4, 5})


def test_T_OCC_01_hidden_vertices_empty_when_nothing_worn():
    result = occlusion.resolve({}, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset()


def test_T_OCC_01_hidden_vertices_ignores_none_slots():
    tunic = _item("tunic_linen", "body", hidden_vertices=(10, 11))
    worn = {"body": tunic, "legs": None, "head": None}
    result = occlusion.resolve(worn, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset({10, 11})


def test_T_OCC_01_hidden_vertices_single_item_returned_verbatim_as_a_set():
    only = _item("boots", "feet", hidden_vertices=(7, 8, 9, 9))  # a duplicate on purpose
    result = occlusion.resolve({"feet": only}, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset({7, 8, 9})


# --------------------------------------------------------------------------
# T-OCC-02: halo hidden by a head item, or by a cape declaring it
# --------------------------------------------------------------------------


def test_T_OCC_02_halo_hidden_by_any_head_item_regardless_of_occludes():
    helm = _item("iron_helm", "head", occludes=())  # does not declare halo, still hides it
    result = occlusion.resolve({"head": helm}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


def test_T_OCC_02_halo_hidden_by_a_cape_that_declares_it():
    hood = _item("hooded_cloak", "cape", occludes=("halo",))
    result = occlusion.resolve({"cape": hood}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


def test_T_OCC_02_halo_not_hidden_by_a_cape_that_does_not_declare_it():
    plain_cape = _item("plain_cape", "cape", occludes=())
    result = occlusion.resolve({"cape": plain_cape}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is True


def test_T_OCC_02_halo_not_hidden_by_an_item_in_an_unrelated_slot():
    boots = _item("boots", "feet", occludes=())
    result = occlusion.resolve({"feet": boots}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is True


# --------------------------------------------------------------------------
# T-OCC-03: halo aura-tier gate
# --------------------------------------------------------------------------


def test_T_OCC_03_halo_visible_only_at_tier_4():
    for tier in range(5):
        result = occlusion.resolve({}, aura_tier=tier, camp_state="standing")
        assert result["halo_visible"] == (tier == 4), tier


def test_T_OCC_03_halo_hidden_at_tier_4_when_head_slot_occupied():
    helm = _item("iron_helm", "head")
    result = occlusion.resolve({"head": helm}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


# --------------------------------------------------------------------------
# T-OCC-04: worn pack hidden under a cape
# --------------------------------------------------------------------------


def test_T_OCC_04_pack_worn_hidden_when_cape_occupied():
    plain_cape = _item("plain_cape", "cape")
    result = occlusion.resolve({"cape": plain_cape}, aura_tier=0, camp_state="standing")
    assert "pack_worn" in result["hidden_props"]


def test_hidden_props_is_a_sorted_tuple_not_an_unordered_set():
    # A frozenset's iteration order depends on the process's (per-run) string
    # hash seed, so returning one here would violate the "no set/dict
    # iteration order affecting output" ground rule even though the set is
    # always built by inserting elements in the same sorted order (§5 step
    # 6). `hidden_props` must be an ordered container whose order is fixed
    # by content -- assert both the concrete type and the exact sequence.
    plain_cape = _item("plain_cape", "cape")
    result = occlusion.resolve({"cape": plain_cape}, aura_tier=0, camp_state="camped")
    assert type(result["hidden_props"]) is tuple
    assert result["hidden_props"] == tuple(sorted(result["hidden_props"]))
    assert result["hidden_props"] == ("pack_worn", "shield", "weapon")


def test_T_OCC_04_pack_worn_shown_when_cape_slot_empty():
    result = occlusion.resolve({}, aura_tier=0, camp_state="standing")
    assert "pack_worn" not in result["hidden_props"]


def test_T_OCC_04_pack_worn_shown_when_cape_slot_absent_from_worn_dict():
    tunic = _item("tunic_linen", "body")
    result = occlusion.resolve({"body": tunic}, aura_tier=0, camp_state="standing")
    assert "pack_worn" not in result["hidden_props"]


# --------------------------------------------------------------------------
# §5 step 3, second sentence: weapon and shield hidden from "seated" onward
# --------------------------------------------------------------------------


def test_weapon_and_shield_visible_before_seated():
    for state in ("standing", "restless"):
        result = occlusion.resolve({}, aura_tier=0, camp_state=state)
        assert "weapon" not in result["hidden_props"], state
        assert "shield" not in result["hidden_props"], state


def test_weapon_and_shield_hidden_from_seated_onward():
    for state in ("seated", "unpacked", "fire", "camped"):
        result = occlusion.resolve({}, aura_tier=0, camp_state=state)
        assert "weapon" in result["hidden_props"], state
        assert "shield" in result["hidden_props"], state


# --------------------------------------------------------------------------
# Step 4: coverage report -- the maximum grade declared by any item, per region
# --------------------------------------------------------------------------


def test_coverage_reports_the_maximum_grade_across_items():
    # Ids chosen so that the WEAKER grade is folded first ("aa_" sorts before
    # "zz_"): a first-wins fold would report "partial" and fail here, so this
    # pins §5.4's "the maximum grade declared by any worn item" rather than
    # restating whatever the fold order happens to produce.
    weak = _item("aa_tunic", "body", coverage={"torso_upper": "partial", "torso_lower": "full"})
    strong = _item("zz_cuirass", "legs", coverage={"torso_upper": "full", "torso_lower": "partial"})
    worn = {"body": weak, "legs": strong}
    result = occlusion.resolve(worn, aura_tier=0, camp_state="standing")
    assert result["coverage"]["torso_upper"] == "full"
    assert result["coverage"]["torso_lower"] == "full"
    # And the mirror image: the stronger grade folded first must survive too.
    result2 = occlusion.resolve({"body": strong, "legs": weak}, aura_tier=0, camp_state="standing")
    assert result2["coverage"] == result["coverage"]


def test_coverage_undeclared_region_is_absent_ie_none():
    tunic = _item("tunic_linen", "body", coverage={"torso_upper": "full"})
    result = occlusion.resolve({"body": tunic}, aura_tier=0, camp_state="standing")
    assert "hand_L" not in result["coverage"]


def test_coverage_empty_when_nothing_worn():
    result = occlusion.resolve({}, aura_tier=0, camp_state="standing")
    assert result["coverage"] == {}


# --------------------------------------------------------------------------
# Order independence (§5 step 6: "order among slots is not needed")
# --------------------------------------------------------------------------


def test_resolver_result_independent_of_worn_dict_insertion_order():
    tunic = _item("tunic_linen", "body", hidden_vertices=(1, 2))
    cape = _item("plain_cape", "cape", occludes=("halo",))
    a = occlusion.resolve({"body": tunic, "cape": cape}, aura_tier=4, camp_state="standing")
    b = occlusion.resolve({"cape": cape, "body": tunic}, aura_tier=4, camp_state="standing")
    assert a == b
    # `==` on dicts/frozensets is order-insensitive, so it cannot see a
    # ground-rule violation where the same content iterates differently.
    # Compare the actual iteration order too.
    assert list(a["coverage"].items()) == list(b["coverage"].items())
    assert list(a["hidden_vertices"]) == list(b["hidden_vertices"])
    assert list(a["hidden_props"]) == list(b["hidden_props"])


def test_coverage_key_order_is_the_fixed_region_registry_order_not_encounter_order():
    # §5.4: coverage is a report destined for the app and the compendium --
    # its key order must be a function of its content, not of which worn
    # item happened to declare a region first.
    # Declaration order deliberately CONTRADICTS §2.7 registry order (thigh_L
    # is #11, pelvis #4, torso_upper #2), and the item that declares them sorts
    # first, so an encounter-order emission would come out reversed.
    reversed_declaration = _item(
        "aa_wrap", "body", coverage={"thigh_L": "partial", "pelvis": "partial"}
    )
    upper = _item("zz_shirt", "legs", coverage={"torso_upper": "partial"})

    order1 = occlusion.resolve({"body": reversed_declaration, "legs": upper}, aura_tier=0, camp_state="standing")
    order2 = occlusion.resolve({"legs": upper, "body": reversed_declaration}, aura_tier=0, camp_state="standing")

    expected_order = ["torso_upper", "pelvis", "thigh_L"]  # §2.7 registry order
    assert list(order1["coverage"].keys()) == expected_order
    assert list(order2["coverage"].keys()) == expected_order
