"""Unit tests for ironroad_character.occlusion: the §5 resolver, T-OCC-01..04.

T-OCC-01: hidden vertices are the union across every worn item.
T-OCC-02: the halo is hidden by any item in the head slot, or by a cape item
that declares `halo` in `occludes`.
T-OCC-03: the halo is gated to aura tier 4 regardless of the worn set.
T-OCC-04: a worn pack (`pack_worn`) is hidden while the cape slot is
occupied; the weapon and shield are hidden from camp state `seated` onward.
"""

from __future__ import annotations

import pytest

from ironroad_character import contract, occlusion

CAMP_STATE_IDS = [s.id for s in contract.CAMP_STATES]  # standing .. camped, in order


def _item(id, slot, hidden_vertices=(), occludes=(), coverage=None):
    return occlusion.WornItem(
        id=id, slot=slot, hidden_vertices=tuple(hidden_vertices),
        occludes=tuple(occludes), coverage=coverage or {},
    )


# --------------------------------------------------------------------------
# T-OCC-01: hidden vertices are the union of every worn item's set
# --------------------------------------------------------------------------


def test_T_OCC_01_hidden_vertices_is_the_union_of_worn_items():
    tunic = _item("tunic_linen", "body", hidden_vertices=(1, 2, 3))
    boots = _item("boots", "feet", hidden_vertices=(3, 4, 5))
    result = occlusion.resolve({"body": tunic, "feet": boots}, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset({1, 2, 3, 4, 5})


def test_T_OCC_01_empty_worn_set_hides_nothing():
    result = occlusion.resolve({}, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset()


def test_T_OCC_01_none_valued_slots_contribute_nothing():
    tunic = _item("tunic_linen", "body", hidden_vertices=(1, 2))
    result = occlusion.resolve({"body": tunic, "head": None, "feet": None}, aura_tier=0, camp_state="standing")
    assert result["hidden_vertices"] == frozenset({1, 2})


def test_T_OCC_01_hidden_vertices_is_a_frozenset():
    tunic = _item("tunic_linen", "body", hidden_vertices=(7,))
    result = occlusion.resolve({"body": tunic}, aura_tier=0, camp_state="standing")
    assert isinstance(result["hidden_vertices"], frozenset)


def test_T_OCC_01_result_independent_of_worn_dict_insertion_order():
    tunic = _item("tunic_linen", "body", hidden_vertices=(1, 2, 3))
    boots = _item("boots", "feet", hidden_vertices=(3, 4, 5))
    gloves = _item("gloves", "hands", hidden_vertices=(9,))
    a = occlusion.resolve({"body": tunic, "feet": boots, "hands": gloves}, aura_tier=0, camp_state="standing")
    b = occlusion.resolve({"hands": gloves, "body": tunic, "feet": boots}, aura_tier=0, camp_state="standing")
    assert a["hidden_vertices"] == b["hidden_vertices"]
    assert a == b


# --------------------------------------------------------------------------
# T-OCC-02: halo hidden by any head item, or a cape item that declares it
# --------------------------------------------------------------------------


def test_T_OCC_02_halo_hidden_by_any_head_item_regardless_of_occludes():
    helm = _item("helm_iron", "head", occludes=())  # does not even declare halo
    result = occlusion.resolve({"head": helm}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


def test_T_OCC_02_halo_hidden_by_cape_that_declares_it():
    cape = _item("cape_wool", "cape", occludes=("halo",))
    result = occlusion.resolve({"cape": cape}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


def test_T_OCC_02_halo_visible_with_cape_that_does_not_declare_it():
    cape = _item("cape_wool", "cape", occludes=())
    result = occlusion.resolve({"cape": cape}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is True


def test_T_OCC_02_halo_visible_with_nothing_worn_at_tier_4():
    result = occlusion.resolve({}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is True


def test_T_OCC_02_halo_hidden_by_head_even_if_a_visible_cape_is_also_worn():
    helm = _item("helm_iron", "head")
    cape = _item("cape_wool", "cape", occludes=())
    result = occlusion.resolve({"head": helm, "cape": cape}, aura_tier=4, camp_state="standing")
    assert result["halo_visible"] is False


# --------------------------------------------------------------------------
# T-OCC-03: the halo is gated to aura tier 4 regardless of the worn set
# --------------------------------------------------------------------------


@pytest.mark.parametrize("tier", [0, 1, 2, 3])
def test_T_OCC_03_halo_hidden_below_tier_4_with_nothing_worn(tier):
    result = occlusion.resolve({}, aura_tier=tier, camp_state="standing")
    assert result["halo_visible"] is False


def test_T_OCC_03_halo_visible_only_exactly_at_tier_4():
    visibility = {
        tier: occlusion.resolve({}, aura_tier=tier, camp_state="standing")["halo_visible"]
        for tier in range(5)
    }
    assert visibility == {0: False, 1: False, 2: False, 3: False, 4: True}


def test_T_OCC_03_tier_4_gate_is_independent_of_camp_state():
    for state_id in CAMP_STATE_IDS:
        result = occlusion.resolve({}, aura_tier=4, camp_state=state_id)
        assert result["halo_visible"] is True, state_id


# --------------------------------------------------------------------------
# T-OCC-04: worn pack hidden under a cape; weapon/shield hidden from seated on
# --------------------------------------------------------------------------


def test_T_OCC_04_pack_worn_hidden_while_cape_is_occupied():
    cape = _item("cape_wool", "cape")
    result = occlusion.resolve({"cape": cape}, aura_tier=0, camp_state="standing")
    assert "pack_worn" in result["hidden_props"]


def test_T_OCC_04_pack_worn_visible_with_no_cape():
    result = occlusion.resolve({}, aura_tier=0, camp_state="standing")
    assert "pack_worn" not in result["hidden_props"]


@pytest.mark.parametrize("state_id", ["standing", "restless"])
def test_T_OCC_04_weapon_and_shield_visible_before_seated(state_id):
    result = occlusion.resolve({}, aura_tier=0, camp_state=state_id)
    assert "weapon" not in result["hidden_props"]
    assert "shield" not in result["hidden_props"]


@pytest.mark.parametrize("state_id", ["seated", "unpacked", "fire", "camped"])
def test_T_OCC_04_weapon_and_shield_hidden_from_seated_onward(state_id):
    result = occlusion.resolve({}, aura_tier=0, camp_state=state_id)
    assert "weapon" in result["hidden_props"]
    assert "shield" in result["hidden_props"]


def test_T_OCC_04_pack_worn_and_weapon_shield_combine_when_both_conditions_hold():
    cape = _item("cape_wool", "cape")
    result = occlusion.resolve({"cape": cape}, aura_tier=0, camp_state="camped")
    assert result["hidden_props"] == ("pack_worn", "shield", "weapon")


def test_T_OCC_04_hidden_props_is_a_sorted_tuple():
    cape = _item("cape_wool", "cape")
    result = occlusion.resolve({"cape": cape}, aura_tier=0, camp_state="camped")
    assert isinstance(result["hidden_props"], tuple)
    assert result["hidden_props"] == tuple(sorted(result["hidden_props"]))


# --------------------------------------------------------------------------
# Coverage report (§5.4): the maximum grade declared by any item, per region,
# in fixed §2.7 order -- exercised here because resolve()'s output includes
# it, though it is informational and not one of T-OCC-01..04's four vectors.
# --------------------------------------------------------------------------


def test_coverage_report_takes_the_maximum_grade_per_region():
    a = _item("a", "body", coverage={"torso_upper": "partial"})
    b = _item("b", "cape", coverage={"torso_upper": "full", "pelvis": "partial"})
    result = occlusion.resolve({"body": a, "cape": b}, aura_tier=0, camp_state="standing")
    assert result["coverage"]["torso_upper"] == "full"
    assert result["coverage"]["pelvis"] == "partial"


def test_coverage_report_omits_undeclared_regions():
    a = _item("a", "body", coverage={"torso_upper": "full"})
    result = occlusion.resolve({"body": a}, aura_tier=0, camp_state="standing")
    assert "head" not in result["coverage"]
    assert set(result["coverage"]) == {"torso_upper"}


def test_coverage_report_is_in_fixed_region_registry_order():
    # Declare regions in reverse registry order; the result must still come
    # back in §2.7 order, not item-encounter order.
    a = _item("a", "feet", coverage={"foot_L": "full", "foot_R": "full"})
    b = _item("b", "head", coverage={"head": "full"})
    result = occlusion.resolve({"feet": a, "head": b}, aura_tier=0, camp_state="standing")
    region_order = [r.id for r in contract.REGIONS]
    got_order = [r for r in region_order if r in result["coverage"]]
    assert list(result["coverage"].keys()) == got_order
    assert list(result["coverage"].keys()) == ["head", "foot_L", "foot_R"]


def test_resolve_returns_no_hidden_vertices_props_or_coverage_for_empty_worn_set():
    result = occlusion.resolve({}, aura_tier=2, camp_state="unpacked")
    assert result["hidden_vertices"] == frozenset()
    assert result["coverage"] == {}
    # unpacked >= seated, so weapon/shield are still hidden even with nothing worn.
    assert result["hidden_props"] == ("shield", "weapon")
