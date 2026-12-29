"""Task 5 conformance: `validate.py`, `manifest.py` and the golden files under
`design/assets/world/`.

Every W-* id of §12 gets exactly one `test_W_<CAT>_<nn>` function across
`tools/world/tests/` (a suffix after the id is fine, and several ids already
have one from Tasks 1-4 -- see this module's own coverage test at the
bottom, which parses §12 straight from the contract text and asserts every
id is covered by at least one test function somewhere in this directory).
This file adds the ids no earlier task's file covers: W-DET-01, W-DET-02,
W-DET-04, W-COPY-01, W-MAP-02, W-NOISE-01, W-PROP-01, W-MAN-01.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest

from ironroad_world import contract, document, manifest, validate
from ironroad_world.bosses import pick as bosses_pick
from ironroad_world.generate import generate
from ironroad_world.graph import (
    Leg,
    Node,
    Region,
    boss_id,
    entrance_id,
    incoming_legs,
    outgoing_legs,
)

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS_WORLD = REPO_ROOT / "design" / "assets" / "world"
REGIONS_DIR = ASSETS_WORLD / "regions" / "1.0.0"
VISTAS_DIR = ASSETS_WORLD / "vistas" / "1.0.0"
SPECS_DIR = ASSETS_WORLD / "specs" / "regions"

LEVELS = (12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30)
_FIXED_SEED = 124


def _fixed_region() -> Region:
    return generate(_FIXED_SEED, LEVELS, contract.PARAMS_DEFAULT)


def _golden_region_paths() -> list[Path]:
    paths = sorted(REGIONS_DIR.glob("*.region.json"))
    assert paths, f"no golden region files under {REGIONS_DIR}"
    return paths


def _golden_vista_paths() -> list[Path]:
    paths = sorted(VISTAS_DIR.glob("*.vista.json"))
    assert paths, f"no golden vista files under {VISTAS_DIR}"
    return paths


# --------------------------------------------------------------------------
# region_to_dict / region_from_dict round trip (the Task 1 gap this module
# fills -- see validate.py's own module docstring).
# --------------------------------------------------------------------------


def test_region_to_dict_from_dict_round_trip_preserves_geometry():
    region = _fixed_region()
    doc = validate.region_to_dict(region)
    region_again = validate.region_from_dict(doc)
    assert [n.id for n in region_again.nodes] == [n.id for n in region.nodes]
    assert [n.road for n in region_again.nodes] == [n.road for n in region.nodes]
    assert [(l.id, l.control_mm, l.arc_mm) for l in region_again.legs] == [
        (l.id, l.control_mm, l.arc_mm) for l in region.legs
    ]
    # Recomputed samples/arc_table must match the originals exactly -- this
    # is what lets W-ROAD-01/03/04 run on a document read back from disk.
    for a, b in zip(region.legs, region_again.legs):
        assert a.samples == b.samples
        assert a.arc_table == b.arc_table
    doc_again = validate.region_to_dict(region_again)
    assert document.canonical_json(doc) == document.canonical_json(doc_again)


# --------------------------------------------------------------------------
# W-ROAD-01..04, W-GRAPH-01..05, W-BIO-02, W-BOSS-02: each already runs on
# every one of 200 seeds via `test_generate.py`'s `test_W_GEN_01_...` and
# (W-GRAPH-06 only) has its own named test there, but none of the others has
# a function literally named `test_W_<id>` anywhere -- added here, each a
# thin assertion on the one `Finding` `validate.validate_region`/
# `validate_registries` already computes for it (not a second
# implementation: see validate.py's module docstring on reusing
# `generate._validate`).
# --------------------------------------------------------------------------


def _findings_by_id(findings, wanted_id):
    return [f for f in findings if f.id == wanted_id]


@pytest.mark.parametrize("region_path", _golden_region_paths(), ids=lambda p: p.stem)
@pytest.mark.parametrize(
    "wanted_id",
    ["W-ROAD-01", "W-ROAD-02", "W-ROAD-03", "W-ROAD-04",
     "W-GRAPH-01", "W-GRAPH-02", "W-GRAPH-03", "W-GRAPH-04", "W-GRAPH-05",
     "W-BIO-02"],
)
def test_W_ROAD_W_GRAPH_W_BIO_02_hold_on_every_golden_region(wanted_id, region_path):
    doc = json.loads(region_path.read_text(encoding="utf-8"))
    region = validate.region_from_dict(doc)
    # `doc=doc` matters here: it is what lets W-ROAD-02's stored-vs-recomputed
    # `arc_mm` sub-check run against the document actually on disk, rather
    # than the vacuous self-comparison a bare `Region` gives (see
    # `validate._road_02_stored_arc_mm`'s docstring and the review that
    # flagged the gap).
    findings = validate.validate_region(region, doc=doc)
    matches = _findings_by_id(findings, wanted_id)
    assert matches, f"{wanted_id} produced no Finding for {region_path}"
    assert all(f.ok for f in matches), (region_path, matches)


# Individually-named wrappers (the coverage audit at the bottom of this file
# looks for a function literally named `test_W_<id>...`; the parametrized
# test above is what actually runs the check across every golden region).


def test_W_ROAD_01_grade_within_threshold():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-ROAD-01")
    assert findings and all(f.ok for f in findings)


def test_W_ROAD_02_control_points_arc_mm_and_length_tolerance():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-ROAD-02")
    assert findings and all(f.ok for f in findings)


def test_W_ROAD_02_a_tampered_stored_arc_mm_is_caught():
    # Regression for the review that found `region_from_dict` silently
    # discarding a document's stored `arc_mm` (recomputing it from
    # `control_mm` instead), making this clause of W-ROAD-02 unfalsifiable
    # for any region document, hand-authored ones included: tamper the
    # first leg's stored `arc_mm` and confirm `validate.run` (the pipeline's
    # real gate, via `_road_02_stored_arc_mm`) rejects it.
    doc = json.loads(_golden_region_paths()[0].read_text(encoding="utf-8"))
    tampered = json.loads(json.dumps(doc))
    tampered["legs"][0]["arc_mm"] += 1000
    findings = _findings_by_id(validate.run(tampered), "W-ROAD-02")
    assert findings and not all(f.ok for f in findings)

    # A conforming document is unaffected.
    findings_ok = _findings_by_id(validate.run(doc), "W-ROAD-02")
    assert findings_ok and all(f.ok for f in findings_ok)


def test_W_ROAD_03_consecutive_samples_spaced_at_least_100mm():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-ROAD-03")
    assert findings and all(f.ok for f in findings)


def test_W_ROAD_04_road_separation_or_shared_node_exemption():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-ROAD-04")
    assert findings and all(f.ok for f in findings)


def _straight_leg(ordinal, id_, from_id, to_id, p0, p1, cost_mp=10, length_m=20):
    from ironroad_world import road as road_mod

    control = (tuple(p0), tuple(p1))
    samples = road_mod.samples(control)
    arc = road_mod.arc_table(samples)
    return Leg(
        ordinal=ordinal, id=id_, from_id=from_id, to_id=to_id, kind="road",
        cost_mp=cost_mp, length_m=length_m, control_mm=control,
        samples=tuple(tuple(int(c) for c in row) for row in samples.tolist()),
        arc_table=tuple(int(v) for v in arc.tolist()),
    )


def test_W_ROAD_04_shared_node_exemption_covers_only_the_near_half():
    # Regression for the review that found the delegated check
    # (`generate._road_04_min_dist`) exempting a whole shared-node leg pair
    # rather than only the half of each leg nearest the shared node (§13.14
    # explicitly rejects the whole-leg exemption -- see `validate._road_04`'s
    # docstring). `leg_ab` and `leg_bc` share node `b`; `leg_bc` doubles back
    # so its far-from-b half (near `c`) passes within ~100mm of `leg_ab`'s
    # far-from-b half (near `a`) -- a violation the old, whole-leg exemption
    # would have hidden entirely.
    leg_ab = _straight_leg(0, "ab", "a", "b", (0, 0, 0), (0, 0, 20000))
    leg_bc = _straight_leg(1, "bc", "b", "c", (0, 0, 20000), (100, 0, 0))
    region = Region(
        contract="1.0.0", generator="hand", id="road04_test", name="Road04 Test",
        seed="0000000000000000", levels=None, params=None, biome_bands=[],
        nodes=[
            Node(0, "a", "waypoint", 0, 0, "A", (0, 0, 0)),
            Node(1, "b", "waypoint", 1, 0, "B", (0, 0, 20000)),
            Node(2, "c", "waypoint", 2, 0, "C", (100, 0, 0)),
        ],
        legs=[leg_ab, leg_bc],
    )
    findings = _findings_by_id(validate._road_04(region), "W-ROAD-04")
    assert findings and not all(f.ok for f in findings), findings

    # And near `b` itself, where both legs share it, no violation is
    # reported -- the exemption still applies where the contract means it to.
    leg_ab_only = _straight_leg(0, "ab", "a", "b", (0, 0, 0), (0, 0, 20000))
    leg_bd = _straight_leg(1, "bd", "b", "d", (0, 0, 20000), (0, 0, 40000))
    region_near = Region(
        contract="1.0.0", generator="hand", id="road04_near_test", name="Road04 Near Test",
        seed="0000000000000000", levels=None, params=None, biome_bands=[],
        nodes=[
            Node(0, "a", "waypoint", 0, 0, "A", (0, 0, 0)),
            Node(1, "b", "waypoint", 1, 0, "B", (0, 0, 20000)),
            Node(2, "d", "waypoint", 2, 0, "D", (0, 0, 40000)),
        ],
        legs=[leg_ab_only, leg_bd],
    )
    findings_near = _findings_by_id(validate._road_04(region_near), "W-ROAD-04")
    assert findings_near and all(f.ok for f in findings_near), findings_near


def test_W_GRAPH_01_one_entrance_one_boss_sink_connected_acyclic():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-GRAPH-01")
    assert findings and all(f.ok for f in findings)


def test_W_GRAPH_02_boss_has_the_greatest_depth():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-GRAPH-02")
    assert findings and all(f.ok for f in findings)


def test_W_GRAPH_03_at_most_two_forks_with_nonwaypoint_interiors():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-GRAPH-03")
    assert findings and all(f.ok for f in findings)


def test_W_GRAPH_04_campfire_spacing_and_kind_counts():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-GRAPH-04")
    assert findings and all(f.ok for f in findings)


def test_W_GRAPH_05_shortcut_interiors_never_end_at_boss_and_cost_less():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-GRAPH-05")
    assert findings and all(f.ok for f in findings)


def test_W_BIO_02_bands_partition_with_minimum_length_no_adjacent_repeat():
    region = _fixed_region()
    findings = _findings_by_id(validate.validate_region(region), "W-BIO-02")
    assert findings and all(f.ok for f in findings)


def test_W_BOSS_02_three_consecutive_region_index_give_distinct_leans():
    findings = _findings_by_id(validate.validate_registries(), "W-BOSS-02")
    assert findings and all(f.ok for f in findings)
    # And directly, independent of validate.py's own aggregation:
    for start in range(0, 10):
        leans = {bosses_pick(start + k).lean for k in range(3)}
        assert len(leans) == 3


# --------------------------------------------------------------------------
# W-DET-01 -- every number an integer; committed form re-serialises
# byte-identically.
# --------------------------------------------------------------------------


def test_W_DET_01_every_number_is_an_int_and_committed_form_round_trips():
    region = _fixed_region()
    doc = validate.region_to_dict(region)
    findings = validate.check_det_01(doc)
    assert validate.all_ok(findings), findings


def test_W_DET_01_a_float_is_caught():
    doc = {"a": 1, "b": [1, 2, 3.5]}
    findings = validate.check_det_01(doc)
    assert not validate.all_ok(findings)


def test_W_DET_01_without_committed_text_the_reserialisation_clause_is_not_checked():
    # Regression for the review that found this clause unfalsifiable: an
    # earlier version recomputed "committed_text" from `doc` itself and
    # compared it to itself, which can never fail. Omitting `committed_text`
    # now reports that sub-check as explicitly "not checked" rather than a
    # vacuous pass that looks like a real one.
    doc = {"a": 1}
    findings = validate.check_det_01(doc)
    reserialise = findings[1]
    assert reserialise.ok and reserialise.threshold == "not checked"


def test_W_DET_01_committed_text_not_in_canonical_form_is_caught():
    # This clause checks `committed_text` against *itself*, re-parsed and
    # re-emitted through `document.committed_json` -- i.e. whether the raw
    # file bytes are already in canonical committed form (sorted keys,
    # `indent=2`, trailing newline), independent of `doc` (which only feeds
    # the "every number is an int" clause). Un-sorted, unindented text is a
    # real, catchable mismatch.
    doc = {"a": 1, "b": 2}
    not_canonical_text = json.dumps({"b": 2, "a": 1})  # unsorted keys, no indent
    findings = validate.check_det_01(doc, committed_text=not_canonical_text)
    assert not findings[1].ok


@pytest.mark.parametrize("path", _golden_region_paths(), ids=lambda p: p.stem)
def test_W_DET_01_every_golden_region_is_all_integers(path):
    text = path.read_text(encoding="utf-8")
    doc = json.loads(text)
    findings = validate.check_det_01(doc, committed_text=text)
    assert validate.all_ok(findings), (path, findings)


@pytest.mark.parametrize("path", _golden_vista_paths(), ids=lambda p: p.stem)
def test_W_DET_01_every_golden_vista_is_all_integers(path):
    text = path.read_text(encoding="utf-8")
    doc = json.loads(text)
    findings = validate.check_det_01(doc, committed_text=text)
    assert validate.all_ok(findings), (path, findings)


# --------------------------------------------------------------------------
# W-DET-02 -- golden files reproduce byte for byte: regenerate every golden
# region and vista from its spec and compare canonical bytes.
# --------------------------------------------------------------------------


def _spec_for(region_path: Path) -> dict:
    spec_path = SPECS_DIR / f"{region_path.stem.removesuffix('.region')}.spec.json"
    assert spec_path.is_file(), f"no spec for golden region {region_path}"
    return json.loads(spec_path.read_text(encoding="utf-8"))


@pytest.mark.parametrize("region_path", _golden_region_paths(), ids=lambda p: p.stem)
def test_W_DET_02_every_golden_region_regenerates_byte_identical(region_path):
    spec = _spec_for(region_path)
    seed_int = int(spec["seed"], 16)
    params = contract.GenParams(**spec.get("params", {}))
    region = generate(seed_int, spec["levels"], params)
    regenerated = validate.region_to_dict(region)
    golden = json.loads(region_path.read_text(encoding="utf-8"))
    finding = validate.regenerate_and_compare(golden, regenerated)
    assert finding.ok, (region_path, finding)


def test_W_DET_02_every_golden_vista_regenerates_byte_identical():
    for region_path in _golden_region_paths():
        golden_doc = json.loads(region_path.read_text(encoding="utf-8"))
        region = validate.region_from_dict(golden_doc)
        stem = region_path.stem.removesuffix(".region")
        for tag, pick_leg in (
            ("entrance", lambda r: outgoing_legs(r, entrance_id(r), kind="road")[0]),
            ("boss", lambda r: incoming_legs(r, boss_id(r))[0]),
        ):
            vista_path = VISTAS_DIR / f"{stem}_{tag}.vista.json"
            assert vista_path.is_file(), vista_path
            golden_vista = json.loads(vista_path.read_text(encoding="utf-8"))
            leg = pick_leg(region)
            from ironroad_world.composer import compose

            node_state = golden_vista.get("node_state")
            regenerated = compose(region, leg.id, 0, golden_vista["weather"], golden_vista["light"], node_state, golden_vista.get("gates", {}))
            finding = validate.regenerate_and_compare(golden_vista, regenerated)
            assert finding.ok, (vista_path, finding)


def test_W_DET_02_two_genuinely_different_documents_are_caught():
    # Regression for the review that found `regenerate_and_compare` never
    # exercised with a real mismatch: forcing it to return `ok=True`
    # unconditionally left the whole suite green.
    finding = validate.regenerate_and_compare({"a": 1}, {"a": 2})
    assert not finding.ok


# --------------------------------------------------------------------------
# W-DET-04 -- the position fold; regenerating a recorded input reproduces
# the recorded canonical hash, a different version or hash is rejected.
# --------------------------------------------------------------------------


def test_W_DET_04_position_fold_partial_leg_and_full_traversal_and_death():
    region = _fixed_region()
    entrance = entrance_id(region)
    leg0 = outgoing_legs(region, entrance, kind="road")[0]

    partial = validate.fold_position(region, [{"leg": leg0.id, "amount": leg0.cost_mp - 1}])
    assert partial == {"leg": leg0.id, "s_mm": (leg0.arc_mm * (leg0.cost_mp - 1)) // leg0.cost_mp}

    full = validate.fold_position(region, [{"leg": leg0.id, "amount": leg0.cost_mp}])
    assert full == {"node": leg0.to_id}

    after_death = validate.fold_position(
        region,
        [{"leg": leg0.id, "amount": leg0.cost_mp}, {"death": True}],
        respawn_node=entrance,
    )
    assert after_death == {"node": entrance}

    at_rest_default_respawn = validate.fold_position(region, [{"death": True}])
    assert at_rest_default_respawn == {"node": entrance}


def test_W_DET_04_replay_reproduces_recorded_hash_and_rejects_mismatch():
    region = _fixed_region()
    doc = validate.region_to_dict(region)
    recorded = {
        "generator_version": "1.0.0",
        "seed": _FIXED_SEED,
        "levels": list(LEVELS),
        "params": {
            "region_index": 0, "legs_min": 9, "legs_max": 15, "forks_max": 2, "shortcuts_max": 2,
            "leg_cost_min": 8, "leg_cost_max": 15, "metres_per_mp": 12, "largest_single_spend": 18,
            "reveal_legs": 4, "gate_ladder": [30, 40, 50, 60, 70, 80, 90],
            "gate_weights": [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3, 1, 3, 3, 3],
            "affinity_gain": 1000, "camp_gap_max": 5, "camp_first_max": 3,
        },
        "canonical_sha256": document.sha256_canonical(doc),
    }
    ok_finding = validate.verify_replay(region, recorded)
    assert ok_finding.ok, ok_finding

    bad_hash = dict(recorded, canonical_sha256="0" * 64)
    bad_finding = validate.verify_replay(region, bad_hash)
    assert not bad_finding.ok

    bad_version = dict(recorded, generator_version="9.9.9")
    version_finding = validate.verify_replay(region, bad_version)
    assert not version_finding.ok
    assert version_finding.measured == "9.9.9"


# --------------------------------------------------------------------------
# W-COPY-01 -- no banned word in any display string of any golden file.
# --------------------------------------------------------------------------


def test_W_COPY_01_banned_word_is_caught_in_a_synthetic_document():
    finding = validate.check_copy({"name": "The Chest Hollow"})[0]
    assert not finding.ok


def test_W_COPY_01_word_boundary_does_not_false_positive():
    # "core" is banned as a whole word; "scorecard" must not trip it.
    finding = validate.check_copy({"name": "Scorecard Hollow"})[0]
    assert finding.ok


@pytest.mark.parametrize("path", _golden_region_paths(), ids=lambda p: p.stem)
def test_W_COPY_01_every_golden_region_is_clear(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    finding = validate.check_copy(doc)[0]
    assert finding.ok, (path, finding)


@pytest.mark.parametrize("path", _golden_vista_paths(), ids=lambda p: p.stem)
def test_W_COPY_01_every_golden_vista_is_clear(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    finding = validate.check_copy(doc)[0]
    assert finding.ok, (path, finding)


# --------------------------------------------------------------------------
# W-COMP-01..05 -- `validate.validate_vista`, the runtime gate `cli.py`'s
# `compose` command actually calls and whose verdicts every vista manifest's
# `conformance` block records. `test_composer.py`'s own `test_W_COMP_01..05`
# functions exercise `compose`'s *output* against independently written
# predicates -- they never call `validate_vista` itself (see the review that
# flagged this gap: deleting `validate_vista`'s W-COMP-02/05 bodies outright
# left the whole suite green). These pin its actual behaviour: every golden
# vista passes, and one hand-mutated copy per id fails.
# --------------------------------------------------------------------------


def _golden_vista(suffix: str = "boss") -> dict:
    # `Path.stem` only strips the final suffix, so "..._boss.vista.json"
    # stems to "..._boss.vista" -- match on the full filename instead.
    for path in _golden_vista_paths():
        if path.name.endswith(f"_{suffix}.vista.json"):
            return json.loads(path.read_text(encoding="utf-8"))
    raise AssertionError(f"no golden vista with a name ending _{suffix}.vista.json")


@pytest.mark.parametrize("path", _golden_vista_paths(), ids=lambda p: p.stem)
def test_W_COMP_01_02_03_04_05_every_golden_vista_passes_validate_vista(path):
    vista = json.loads(path.read_text(encoding="utf-8"))
    findings = validate.validate_vista(vista)
    assert validate.all_ok(findings), (path, [f for f in findings if not f.ok])


def test_W_COMP_01_framing_prop_moved_onto_the_road_ahead_is_caught():
    vista = _golden_vista()
    idx = vista["framing"]["left"]
    # Index 10 of the 2000mm-step road array is (10*2000 - 12000) = 8000mm
    # ahead of s -- inside the 15000mm "ahead" window §6.1/W-COMP-01 checks.
    road_sample = vista["road"][10]
    vista["props"][idx]["x_mm"] = road_sample["x_mm"]
    vista["props"][idx]["z_mm"] = road_sample["z_mm"]
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-01")
    assert findings and not all(f.ok for f in findings)


def test_forward_ahead_points_handles_a_fork_inside_the_window():
    # Regression for the review that found the old `i * 2000 - 12000` index
    # formula undercounts "ahead" points once a fork's second branch
    # interleaves extra entries into the road array: a hand-built array with
    # a fork 2000mm ahead of the character (both branches present at every
    # subsequent 2000mm step) must still assign every entry its correct
    # continuation-path distance, on both branches.
    def entry(leg, s_mm, x):
        return {"leg": leg, "s_mm": s_mm, "x_mm": x, "y_mm": 0, "z_mm": 0, "tx_e6": 0, "tz_e6": 1_000_000}

    road = [
        entry("main", 0, 0),    # character, d=0
        entry("a", 0, 100),     # fork children start here, d=2000
        entry("b", 0, 200),     # sibling, same d=2000
        entry("a", 2000, 100),  # d=4000
        entry("b", 2000, 200),  # d=4000
        entry("a", 4000, 100),  # d=6000
        entry("b", 4000, 200),  # d=6000
    ]
    vista = {"leg": "main", "s_mm": 0, "road": road}
    ahead = validate._forward_ahead_points(vista, max_ahead_mm=6000)
    assert sorted(p[0] for p in ahead) == [100, 100, 100, 200, 200, 200]


def test_W_COMP_01_framing_prop_moved_onto_a_branch_within_the_window_is_caught():
    # A generated, forked region, composed just short of the fork so the
    # window spans both branches: a framing prop placed exactly on the
    # camera-to-road-sample sightline of a reconstructed "ahead" point (from
    # either branch) must be caught -- reachable only once forked road-array
    # entries are attributed to their correct branch and distance (see the
    # fork-array regression above and `_forward_ahead_points`'s docstring).
    from ironroad_world.composer import compose
    from ironroad_world.graph import forks as graph_forks, incoming_legs, outgoing_legs

    region = generate(124, LEVELS, contract.PARAMS_DEFAULT)
    forked_nodes = list(graph_forks(region))
    assert forked_nodes, "fixture region has no fork -- pick a seed/levels that does"
    fork = forked_nodes[0]
    entry_leg = incoming_legs(region, fork, kind="road")[0]
    branches = outgoing_legs(region, fork, kind="road")
    assert len(branches) >= 2, "fixture fork has fewer than two road branches"
    s_mm = max(0, entry_leg.arc_mm - 5000)  # the fork is <= 5000mm ahead

    vista = compose(region, entry_leg.id, s_mm, "overcast", "day", None, {})
    ahead = validate._forward_ahead_points(vista)
    assert any(r["leg"] in {b.id for b in branches} for r in vista["road"]), (
        "expected the window to reach both branches past the fork"
    )
    assert ahead, "expected at least one ahead point past the fork"

    props = vista.get("props", [])
    if not props:
        pytest.skip("fixture vista has no props to move onto the sightline")
    x_mm, y_mm, z_mm = ahead[0]
    props[0]["x_mm"], props[0]["y_mm"], props[0]["z_mm"] = x_mm, y_mm, z_mm
    props[0]["footprint_mm"] = 3000
    vista["framing"] = {"left": 0, "right": None}
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-01")
    assert findings and not all(f.ok for f in findings)


def test_W_COMP_02_prop_moved_onto_the_carriageway_is_caught():
    vista = _golden_vista()
    vista["props"][0]["u_mm"] = 0
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-02")
    assert findings and not all(f.ok for f in findings)


def test_W_COMP_02_footprint_is_a_radius_not_a_diameter():
    # Regression for the review that found `footprint_mm` treated as a
    # diameter (halved): |u| - footprint_mm = 900 is a genuine 300mm
    # intrusion on the 1200mm carriageway half-width, which a halved bound
    # (900 < 600? no) would wrongly pass. The existing u_mm=0 mutation above
    # doesn't pin this: a halved bound still catches that one.
    vista = _golden_vista()
    prop = vista["props"][0]
    prop["footprint_mm"] = 600
    prop["u_mm"] = 1500  # |u| - footprint = 900 < 1200: a real intrusion
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-02")
    assert findings and not all(f.ok for f in findings)


def test_W_COMP_03_prop_moved_onto_the_stage_frame_is_caught():
    vista = _golden_vista()
    frame = vista["stage"]["frame"]
    vista["props"][0]["x_mm"] = frame["x_mm"]
    vista["props"][0]["z_mm"] = frame["z_mm"]
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-03")
    assert findings and not all(f.ok for f in findings)


def test_W_COMP_03_boss_stage_uses_its_own_larger_radius_when_region_is_given():
    # Regression for the review that found this check always using
    # STAGE_RADIUS_DEFAULT (4000mm) even for a boss stage, whose real §2.8
    # radius is always >= that -- under-reporting any violation between the
    # default and the boss's real radius. Pick a boss with a radius clearly
    # above the default (quarry_seed_7's is 10000mm+; assert that directly
    # rather than assume it).
    region_path = REGIONS_DIR / "quarry_seed_7.region.json"
    region = validate.region_from_dict(json.loads(region_path.read_text(encoding="utf-8")))
    boss = contract.boss_by_id(region.boss["id"])
    assert boss.stage_radius_mm > contract.STAGE_RADIUS_DEFAULT, "fixture assumption: pick a region whose boss radius exceeds the default"

    vista = _golden_vista("boss")
    # Force this vista's stage to look like the boss's own stage (Appendix C
    # never names which boss it is; validate_vista needs `region` for that).
    vista["stage"] = dict(vista["stage"], kind="boss")
    frame = vista["stage"]["frame"]
    prop = dict(vista["props"][0])
    # Between the default radius and the boss's real, larger one: a real
    # violation only the boss-specific radius catches.
    mid = (contract.STAGE_RADIUS_DEFAULT + boss.stage_radius_mm) // 2
    prop["x_mm"], prop["y_mm"], prop["z_mm"] = frame["x_mm"] + mid, frame["y_mm"], frame["z_mm"]
    vista["props"] = [prop]
    vista["framing"] = {"left": None, "right": None}  # indices into the truncated props list above

    without_region = _findings_by_id(validate.validate_vista(vista), "W-COMP-03")
    assert any(f.ok and f.threshold == "not checked" and "boss" in str(f.measured) for f in without_region), without_region

    with_region = _findings_by_id(validate.validate_vista(vista, region=region), "W-COMP-03")
    assert any(not f.ok for f in with_region), with_region


@pytest.mark.parametrize("bad_focal", [None, "[wrapped-in-a-list]"])
def test_W_COMP_04_a_non_dict_focal_is_caught(bad_focal):
    vista = _golden_vista()
    vista["focal"] = [vista["focal"]] if bad_focal == "[wrapped-in-a-list]" else bad_focal
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-04")
    assert findings and not all(f.ok for f in findings)


def test_W_COMP_05_row_props_over_budget_are_caught():
    vista = _golden_vista()
    band = vista["props"][0]["band"]
    extra = dict(vista["props"][0], kind="row", band=band)
    vista["props"].extend(dict(extra) for _ in range(contract.BUDGETS[band] + 1))
    findings = _findings_by_id(validate.validate_vista(vista), "W-COMP-05")
    assert findings and not all(f.ok for f in findings)


# --------------------------------------------------------------------------
# W-MAP-02 -- generated: rows by depth, lanes, inside content_size;
# hand-authored: y decreasing with depth, inside content_size.
# --------------------------------------------------------------------------


def test_W_MAP_02_generated_region_matches_recomputed_chart():
    region = _fixed_region()
    findings = validate._road_map_02(region)
    assert validate.all_ok(findings), findings


def _hand_region() -> Region:
    """A minimal hand-authored linear region (`generator == "hand"`):
    entrance -> campfire -> boss, `y` decreasing with depth per §7 step 1's
    bottom-to-top convention, everything inside `content_size`.
    """
    control_a = ((0, 0, 0), (0, 0, 30000), (0, 0, 60000), (0, 0, 96000))
    control_b = ((0, 0, 96000), (0, 0, 130000), (0, 0, 165000), (0, 0, 200000))
    from ironroad_world import road as road_mod

    def _leg(ordinal, id_, from_id, to_id, control):
        samples = road_mod.samples(control)
        arc = road_mod.arc_table(samples)
        return Leg(
            ordinal=ordinal, id=id_, from_id=from_id, to_id=to_id, kind="road",
            cost_mp=10, length_m=96, control_mm=control,
            samples=tuple(tuple(int(c) for c in row) for row in samples.tolist()),
            arc_table=tuple(int(v) for v in arc.tolist()),
        )

    nodes = [
        Node(0, "entrance", "waypoint", 0, 0, "The Gate", (0, 0, 0), position=(512, 225)),
        Node(1, "camp", "campfire", 1, 0, "The Hearth", (0, 0, 96000), position=(512, 95)),
        Node(2, "boss", "boss", 2, 0, "The Anvil", (0, 0, 200000), position=(512, 95)),
    ]
    # Overwrite the boss's y to be strictly less than the campfire's, and the
    # campfire's strictly less than the entrance's, matching "decreasing
    # with depth" without both landing on the same row.
    nodes[1] = Node(1, "camp", "campfire", 1, 0, "The Hearth", (0, 0, 96000), position=(512, 160))
    nodes[2] = Node(2, "boss", "boss", 2, 0, "The Anvil", (0, 0, 200000), position=(512, 95))
    legs = [
        _leg(0, "entrance_camp", "entrance", "camp", control_a),
        _leg(1, "camp_boss", "camp", "boss", control_b),
    ]
    return Region(
        contract="1.0.0", generator="hand", id="hand_test", name="The Test",
        seed="0000000000000000", levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 2, "biome": "lowland_moor"}],
        nodes=nodes, legs=legs,
        boss={"id": "anvil", "node": "boss"}, content_size={"width": 1024, "height": 450},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )


def test_W_MAP_02_hand_authored_region_y_decreases_with_depth():
    region = _hand_region()
    findings = validate._road_map_02(region)
    assert validate.all_ok(findings), findings


def _by_message(findings, needle):
    return [f for f in findings if needle in f.message]


def test_W_MAP_02_hand_authored_out_of_bounds_position_fails():
    # Regression for the review that found this mutation not isolating the
    # clause it names: the original mutation, `(2000, 0)`, also broke
    # "y decreases with depth" (y=0 sorts before the campfire's 160), so a
    # neutered `decreasing` clause still failed this test via y-order, not
    # via `in_bounds`. Move only x out of bounds, keep y=225 (still the
    # largest, entrance-first, y-order valid).
    region = _hand_region()
    region.nodes[0].position = (2000, 225)  # x outside content_size.width = 1024
    findings = validate._road_map_02(region)
    assert not validate.all_ok(findings)
    in_bounds = _by_message(findings, "inside content_size")
    assert in_bounds and not in_bounds[0].ok
    decreasing = _by_message(findings, "y decreases with depth")
    assert decreasing and decreasing[0].ok


def test_W_MAP_02_hand_authored_y_order_broken_but_in_bounds_fails():
    # The sibling case the mutation above missed entirely: break only the
    # y-decreasing-with-depth clause, with every position still inside
    # content_size.
    region = _hand_region()
    region.nodes[0].position = (512, 50)  # in bounds, but 50 < the campfire's 160
    findings = validate._road_map_02(region)
    assert not validate.all_ok(findings)
    in_bounds = _by_message(findings, "inside content_size")
    assert in_bounds and in_bounds[0].ok
    decreasing = _by_message(findings, "y decreases with depth")
    assert decreasing and not decreasing[0].ok


# --------------------------------------------------------------------------
# W-NOISE-01 -- golden lattice and interpolated values match exactly.
# --------------------------------------------------------------------------

NOISE_GOLDEN_PATH = ASSETS_WORLD / "noise" / "1.0.0.json"


def test_W_NOISE_01_golden_values_match_exactly():
    assert NOISE_GOLDEN_PATH.is_file(), NOISE_GOLDEN_PATH
    findings = validate.check_noise_golden(NOISE_GOLDEN_PATH)
    assert validate.all_ok(findings), findings


def test_W_NOISE_01_a_tampered_golden_value_is_caught(tmp_path):
    golden = json.loads(NOISE_GOLDEN_PATH.read_text(encoding="utf-8"))
    golden["lattice"][0]["v"] = 0.5
    tampered = tmp_path / "tampered.json"
    tampered.write_text(json.dumps(golden), encoding="utf-8")
    findings = validate.check_noise_golden(tampered)
    assert not validate.all_ok(findings)


def test_W_NOISE_01_a_tampered_sample_value_is_caught(tmp_path):
    # Regression: the lattice mutation above never exercises the `samples`
    # clause (`check_noise_golden`'s second Finding) at all -- removing its
    # `samples_ok = False` line outright left the suite green.
    golden = json.loads(NOISE_GOLDEN_PATH.read_text(encoding="utf-8"))
    golden["samples"][0]["value"] = round(golden["samples"][0]["value"] + 0.5, 6) % 1.0
    tampered = tmp_path / "tampered_samples.json"
    tampered.write_text(json.dumps(golden), encoding="utf-8")
    findings = validate.check_noise_golden(tampered)
    assert not validate.all_ok(findings)


# --------------------------------------------------------------------------
# W-PROP-01 -- prop spec budget, anchor and fields.
# --------------------------------------------------------------------------


def test_W_PROP_01_a_conforming_spec_passes():
    spec = {
        "class": "tree", "role": "none", "footprint_mm": 1000, "height_mm": 6000,
        "silhouette": "mass", "bands": ["near", "mid"], "biomes": [], "triangles": 1200,
    }
    findings = validate.validate_prop_spec(spec)
    assert validate.all_ok(findings), findings


@pytest.mark.parametrize(
    "field,value",
    [("class", "not_a_class"), ("role", "not_a_role"), ("silhouette", "not_a_silhouette"), ("footprint_mm", -1), ("triangles", 99999)],
)
def test_W_PROP_01_a_bad_field_is_caught(field, value):
    spec = {
        "class": "tree", "role": "none", "footprint_mm": 1000, "height_mm": 6000,
        "silhouette": "mass", "triangles": 1200,
    }
    spec[field] = value
    findings = validate.validate_prop_spec(spec)
    assert not validate.all_ok(findings)


def test_W_PROP_01_class_default_dimensions_are_registered_for_every_class():
    # §11.3's class defaults (height_mm, footprint_mm floor) exist for
    # every class the composer ever draws.
    for pc in contract.PROP_CLASSES:
        if pc.id == "water":
            continue  # "never a prop mesh" (§2.6) -- has no default footprint/height.
        assert pc.id in contract.CLASS_DEFAULT_HEIGHT_MM
        assert pc.id in contract.CLASS_MIN_FOOTPRINT_MM


# --------------------------------------------------------------------------
# W-MAN-01 -- manifests recompute; toolchain pinned.
# --------------------------------------------------------------------------


def test_W_MAN_01_every_golden_manifest_recomputes():
    findings = manifest.verify_all(ASSETS_WORLD)
    assert findings, "expected at least one manifest under design/assets/world"
    assert validate.all_ok(findings), [f for f in findings if not f.ok]


def test_W_MAN_01_tampered_output_is_caught(tmp_path):
    region_path = _golden_region_paths()[0]
    man_path = region_path.with_suffix("").with_suffix(".manifest.json")
    man = json.loads(man_path.read_text(encoding="utf-8"))

    # Corrupt the recorded hash of the manifest's own first input in place --
    # `verify_manifest` recomputes every hash from disk, so a wrong recorded
    # value must be caught regardless of where the file itself lives.
    tampered = json.loads(json.dumps(man))
    tampered["inputs"][0]["sha256"] = "0" * 64
    tampered_path = tmp_path / "tampered.manifest.json"
    tampered_path.write_text(json.dumps(tampered), encoding="utf-8")
    findings = manifest.verify_manifest(tampered_path)
    assert not validate.all_ok(findings)

    # A tampered fingerprint (inputs untouched) is caught independently.
    tampered_fp = json.loads(json.dumps(man))
    tampered_fp["fingerprint"] = "0" * 64
    tampered_fp_path = tmp_path / "tampered_fp.manifest.json"
    tampered_fp_path.write_text(json.dumps(tampered_fp), encoding="utf-8")
    findings_fp = manifest.verify_manifest(tampered_fp_path)
    assert not validate.all_ok(findings_fp)


def test_W_MAN_01_output_file_edited_without_rebuilding_is_caught(repo_tmp_dir):
    # Regression for the review that found this loop's per-file hash check
    # (over `manifest["spec"], *inputs, *outputs`) never exercised against a
    # real file on disk: forcing every comparison to `True` left the whole
    # suite green, because the tamper test above only edits the manifest's
    # *recorded* fields (`inputs[0]["sha256"]`, `fingerprint`), never a
    # golden OUTPUT file's actual bytes -- exactly the README's "a golden
    # file edited without rebuilding" scenario. Uses `repo_tmp_dir` (not a
    # real golden asset) since manifest paths are always repository-relative.
    spec_path = repo_tmp_dir / "spec.json"
    spec_path.write_text(json.dumps({"id": "man_test"}), encoding="utf-8")
    output_path = repo_tmp_dir / "output.json"
    output_path.write_text(json.dumps({"value": 1}), encoding="utf-8")

    man = manifest.build_manifest(kind="region", contract_version="1.0.0", spec_path=spec_path, output_paths=[output_path])
    man_path = repo_tmp_dir / "man.manifest.json"
    manifest.write_manifest(man, man_path)
    assert validate.all_ok(manifest.verify_manifest(man_path))

    # Edit the output file's own bytes on disk without touching the
    # manifest at all.
    output_path.write_text(json.dumps({"value": 2}), encoding="utf-8")
    assert not validate.all_ok(manifest.verify_manifest(man_path))


def test_import_graph_report_is_closed_over_numpy_and_stdlib():
    ok, offenders = manifest.import_graph_report()
    assert ok, offenders


# --------------------------------------------------------------------------
# A light end-to-end check of the CLI's own commands (build/validate/verify/
# compose), on top of the golden files already exercised above.
# --------------------------------------------------------------------------


def test_cli_validate_accepts_a_golden_region_document():
    from ironroad_world.cli import cmd_validate

    class Args:
        region = str(_golden_region_paths()[0])

    assert cmd_validate(Args()) == 0


def test_cli_verify_passes_over_assets_world():
    from ironroad_world.cli import cmd_verify

    class Args:
        root = str(ASSETS_WORLD)

    assert cmd_verify(Args()) == 0


@pytest.fixture()
def repo_tmp_dir():
    """A temp directory *inside* the repository: `manifest.py`'s paths are
    always repository-relative (§11.4/§11.5), so a CLI smoke test that
    writes outputs must write them under `REPO_ROOT`, not pytest's own
    (out-of-repo) `tmp_path`. Removed after the test.
    """
    import shutil
    import uuid

    d = REPO_ROOT / "tools" / "world" / "tests" / f"_cli_smoke_{uuid.uuid4().hex}"
    d.mkdir(parents=True, exist_ok=False)
    try:
        yield d
    finally:
        shutil.rmtree(d, ignore_errors=True)


def test_cli_build_end_to_end(repo_tmp_dir):
    from ironroad_world.cli import cmd_build

    spec = {
        "contract": "1.0.0", "kind": "region", "id": "cli_smoke_test",
        "seed": "0000000000000001", "levels": [50] * 15, "params": {"region_index": 0},
        "outputs": {
            "region": str(repo_tmp_dir / "cli_smoke.region.json"),
            "manifest": str(repo_tmp_dir / "cli_smoke.manifest.json"),
            "preview": str(repo_tmp_dir / "cli_smoke.png"),
        },
    }
    spec_path = repo_tmp_dir / "cli_smoke.spec.json"
    spec_path.write_text(json.dumps(spec), encoding="utf-8")

    class Args:
        spec = str(spec_path)
        quiet = True
        no_preview = False

    assert cmd_build(Args()) == 0
    assert (repo_tmp_dir / "cli_smoke.region.json").is_file()
    assert (repo_tmp_dir / "cli_smoke.manifest.json").is_file()
    assert (repo_tmp_dir / "cli_smoke.png").is_file()


def test_cli_compose_end_to_end(repo_tmp_dir):
    from ironroad_world.cli import cmd_compose

    region_path = _golden_region_paths()[0]
    doc = json.loads(region_path.read_text(encoding="utf-8"))
    region = validate.region_from_dict(doc)
    leg = outgoing_legs(region, entrance_id(region), kind="road")[0]

    class Args:
        region = str(region_path)
        leg_id = leg.id
        s_mm = 0
        weather = "overcast"
        light = "day"
        node_state = None
        gates = None
        out = str(repo_tmp_dir / "out.vista.json")
        manifest = str(repo_tmp_dir / "out.manifest.json")
        preview = str(repo_tmp_dir / "out.png")
        quiet = True

    assert cmd_compose(Args()) == 0
    assert (repo_tmp_dir / "out.vista.json").is_file()
    assert (repo_tmp_dir / "out.manifest.json").is_file()
    assert (repo_tmp_dir / "out.png").is_file()


# --------------------------------------------------------------------------
# Coverage audit: every §12 id has at least one `test_W_<id>...` function
# somewhere under tools/world/tests/ (parsed straight from the contract
# text, so a future §12 addition without a test fails loudly here).
# --------------------------------------------------------------------------

_CONTRACT_PATH = REPO_ROOT / "docs" / "world" / "world-contract.md"


def _every_contract_id() -> list[str]:
    sections = contract.registries_from_markdown(_CONTRACT_PATH)
    rows = sections["12"]["tables"][0]
    ids = []
    for row in rows:
        cell = row["id"].strip("`")
        # A couple of rows name a range ("T-OCC-01..04" style is the
        # character contract's; this one's only such row, if any, would be
        # "id..id") -- none exist in §12 today, but split defensively.
        ids.append(cell)
    return ids


def test_every_W_id_has_at_least_one_test_function():
    test_dir = Path(__file__).resolve().parent
    all_test_text = "\n".join(p.read_text(encoding="utf-8") for p in test_dir.glob("test_*.py"))
    found_prefixes = set(re.findall(r"def (test_W_[A-Za-z]+_\d+)", all_test_text))

    missing = []
    for contract_id in _every_contract_id():
        prefix = "test_" + contract_id.replace("-", "_")
        if not any(name == prefix or name.startswith(prefix + "_") for name in found_prefixes):
            missing.append(contract_id)
    assert not missing, f"§12 ids with no test_W_<id> function anywhere in tools/world/tests: {missing}"
