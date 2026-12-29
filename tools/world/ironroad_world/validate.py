"""Conformance validation (world contract §12): `Finding` and one function per
family of checks, returning a list of `Finding` -- one per applicable §12 row
it can run from the context it was given.

Like the character package's `validate.py`, this module is the **pipeline's
own gate** (`cli.py`'s `build` always ends by running it and fails the build
if the asset does not conform), not an attempt at literal, exhaustive parity
with every nuance of every row -- that is `tests/`'s job, one pytest function
per id. Where a row needs context nobody supplied, this reports a passing,
explicitly "not checked" `Finding` rather than silently omitting it.

**A gap this module fills that is not its own.** The plan assigns
`document.py` (Task 1) a region ⇄ dict converter ("region ⇄ dict, vista ⇄
dict"); it was not implemented there (see `tests/test_composer.py`'s own
note, which built a throwaway, schema-partial version scoped to that test
file for the same reason). `compose()` already returns the full Appendix C
vista dict directly, so only the *region* side of that gap is real. This
module cannot edit `document.py` (another task's file), and `cli.py`'s
`build`/`validate` commands need a real, complete conversion to read and
write golden region files at all, so `region_to_dict`/`region_from_dict`
live here instead -- documented as a deviation from the plan's file
assignment, not a silent workaround.

**Two `generate.py` defects a prior review of this module found, now fixed
there.** A prior review found `generate.py`'s branch offset (§4.4 step 18)
using `12_000` mm where the contract says `20_000`, its shortcut interior
offset (§4.5 step 19) using `20_000` mm where the contract says `36_000`,
and its uniform per-leg control-point pass applying step 17's `wiggle` draw
to branch legs too, though step 18 says a branch leg's control points carry
"no wiggle". All three are corrected in `generate.py` now (branch and
shortcut offsets; `_leg_geometry` skips the `wiggle` draw entirely for a
branch leg rather than merely discarding it). The review also found the
W-ROAD-04 check `generate._validate` used internally
(`generate._road_04_min_dist`, via `_check_road_separation`) exempting a
whole shared-node leg pair, not just the near half of each leg the
contract's §13.14 revision specifies; `generate._check_road_separation` now
delegates to `_road_04` below (the literal row) instead, so there is
exactly one implementation of this id, used both as the pipeline's §12 gate
(via `validate_region`, below) and as the MUST `generate()` itself raises
on. `_road_04_min_dist` remains, used only by `_shortcut_clears_road_04`'s
deliberately-conservative early reject during shortcut-acceptance search
(see its docstring in `generate.py`) -- not as a second implementation of
the gate.
"""

from __future__ import annotations

import dataclasses
import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from . import bosses as bosses_mod
from . import contract
from . import copy as copy_mod
from . import document
from . import generate as generate_mod
from . import road as road_mod
from .composer import _segment_hits_cylinder
from .graph import Leg, Node, Region, entrance_id, leg_by_id
from .layout import chart as chart_layout
from .noise import noise2
from .rng import Streams

__all__ = [
    "Finding",
    "all_ok",
    "region_to_dict",
    "region_from_dict",
    "validate_region",
    "validate_registries",
    "validate_vista",
    "validate_prop_spec",
    "check_copy",
    "check_noise_golden",
    "fold_position",
    "verify_replay",
    "regenerate_and_compare",
    "run",
]


@dataclass(frozen=True)
class Finding:
    """One §12 conformance row: `id` is the contract's test id (e.g. `"W-ROAD-01"`)."""

    id: str
    ok: bool
    measured: object
    threshold: object
    message: str


def _f(id: str, ok, measured, threshold, message: str) -> Finding:
    return Finding(id, bool(ok), measured, threshold, message)


def all_ok(findings: list[Finding]) -> bool:
    return all(finding.ok for finding in findings)


# --------------------------------------------------------------------------
# region <-> dict (Appendix B). See module docstring: fills a Task 1 gap.
# --------------------------------------------------------------------------


def region_to_dict(region: Region) -> dict:
    """`region` (a `graph.Region`) as an Appendix B document. Key order does
    not matter -- `document.canonical_json`/`committed_json` both sort keys.
    """
    doc: dict = {
        "contract": region.contract,
        "generator": region.generator,
        "id": region.id,
        "name": region.name,
        "seed": region.seed,
    }
    if region.generator != "hand":
        doc["levels"] = list(region.levels) if region.levels is not None else None
        doc["params"] = dataclasses.asdict(region.params) if region.params is not None else None
    doc["biome_bands"] = [dict(b) for b in region.biome_bands]
    doc["nodes"] = [
        {
            **({"species": n.species} if n.species is not None else {}),
            **({"gather_table": n.gather_table} if n.gather_table is not None else {}),
            "id": n.id,
            "kind": n.kind,
            "depth": n.depth,
            "lane": n.lane,
            "position": {"x": n.position[0], "y": n.position[1]} if n.position is not None else None,
            "name": n.name,
            "road": {"x_mm": n.road[0], "y_mm": n.road[1], "z_mm": n.road[2]},
        }
        for n in region.nodes
    ]
    legs_out = []
    for l in region.legs:
        entry = {
            "id": l.id,
            "from": l.from_id,
            "to": l.to_id,
            "kind": l.kind,
            "cost_mp": l.cost_mp,
            "length_m": l.length_m,
            "arc_mm": l.arc_mm,
            "control_mm": [list(p) for p in l.control_mm],
        }
        if l.gate is not None:
            entry["gate"] = {"skill": l.gate[0], "level": l.gate[1]}
        legs_out.append(entry)
    doc["legs"] = legs_out
    doc["boss"] = region.boss
    doc["content_size"] = region.content_size
    doc["music"] = region.music
    return doc


def region_from_dict(doc: dict) -> Region:
    """The inverse of `region_to_dict`, for any Appendix B document
    (generated or hand-authored). `Leg.samples`/`arc_table` are recomputed
    from `control_mm` via `road.samples`/`road.arc_table` (§1.3) -- Appendix
    B stores `arc_mm` and `control_mm` only, not the sampled polyline -- so
    every check that needs a leg's road samples (W-ROAD-01/03/04) works on a
    document read back from disk exactly as it does on a freshly generated
    `Region`.
    """
    levels = tuple(doc["levels"]) if doc.get("levels") is not None else None
    params = None
    if doc.get("params") is not None:
        p = dict(doc["params"])
        if "gate_ladder" in p:
            p["gate_ladder"] = tuple(p["gate_ladder"])
        if "gate_weights" in p:
            p["gate_weights"] = tuple(p["gate_weights"])
        params = contract.PARAMS_BY_GENERATOR.get(doc["generator"], contract.GenParams)(**p)

    nodes: list[Node] = []
    for i, n in enumerate(doc["nodes"]):
        road_pt = n["road"]
        pos = n.get("position")
        nodes.append(
            Node(
                ordinal=i,
                id=n["id"],
                kind=n["kind"],
                depth=n["depth"],
                lane=n["lane"],
                name=n["name"],
                road=(int(road_pt["x_mm"]), int(road_pt["y_mm"]), int(road_pt["z_mm"])),
                position=(int(pos["x"]), int(pos["y"])) if pos is not None else None,
                species=n.get("species"),
                gather_table=n.get("gather_table"),
            )
        )

    legs: list[Leg] = []
    for i, l in enumerate(doc["legs"]):
        control_mm = tuple(tuple(int(c) for c in p) for p in l["control_mm"])
        samples_arr = road_mod.samples(control_mm)
        arc_arr = road_mod.arc_table(samples_arr)
        gate = (l["gate"]["skill"], l["gate"]["level"]) if l.get("gate") else None
        legs.append(
            Leg(
                ordinal=i,
                id=l["id"],
                from_id=l["from"],
                to_id=l["to"],
                kind=l["kind"],
                cost_mp=l["cost_mp"],
                length_m=l["length_m"],
                control_mm=control_mm,
                gate=gate,
                samples=tuple(tuple(int(c) for c in row) for row in samples_arr.tolist()),
                arc_table=tuple(int(v) for v in arc_arr.tolist()),
            )
        )

    return Region(
        contract=doc["contract"],
        generator=doc["generator"],
        id=doc["id"],
        name=doc["name"],
        seed=doc["seed"],
        levels=levels,
        params=params,
        biome_bands=[dict(b) for b in doc.get("biome_bands", [])],
        nodes=nodes,
        legs=legs,
        boss=doc.get("boss"),
        content_size=doc.get("content_size"),
        music=doc.get("music"),
    )


# --------------------------------------------------------------------------
# W-DET-01 -- every number an integer; committed form re-serialises
# byte-identically.
# --------------------------------------------------------------------------


def _all_numbers_are_int(value, path: str = "$") -> list[str]:
    bad: list[str] = []
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return bad
    if isinstance(value, int):
        return bad
    if isinstance(value, float):
        bad.append(f"{path}: float {value!r}")
        return bad
    if isinstance(value, dict):
        for k, v in value.items():
            bad.extend(_all_numbers_are_int(v, f"{path}.{k}"))
        return bad
    if isinstance(value, (list, tuple)):
        for i, v in enumerate(value):
            bad.extend(_all_numbers_are_int(v, f"{path}[{i}]"))
        return bad
    return bad


def check_det_01(doc: dict, committed_text: str | None = None) -> list[Finding]:
    """W-DET-01: every number in `doc` is an `int` (never a `float`), and
    "the committed [**file**] re-serialises byte-identically (parse ->
    re-emit == original committed bytes)" (§: Appendix B) -- i.e. the file's
    own bytes on disk are already exactly what `document.committed_json`
    would write, not merely self-consistent with themselves. `committed_text`
    is that file's own raw text (e.g. `path.read_text()`); when a caller has
    it, this parses it and compares `document.committed_json` of the result
    against `committed_text` itself. Without it (`doc` built in memory, never
    round-tripped through a file -- `validate_region`'s own call, notably),
    this clause reports an explicit "not checked" Finding: recomputing
    `committed_text` from `doc` itself, as an earlier version of this
    function did, only ever compares a value it just computed to itself, and
    can never observe a real file's bytes actually diverging from canonical
    committed form (a hand edit that reorders keys or reformats whitespace,
    say) -- see the review that flagged this.
    """
    findings = []
    bad = _all_numbers_are_int(doc)
    findings.append(_f("W-DET-01", not bad, bad or "all ints", "no floats", "every number is an int"))
    if committed_text is None:
        findings.append(
            _f(
                "W-DET-01", True, "no file bytes given", "not checked",
                "committed-form re-serialisation needs the file's own text (pass committed_text=...)",
            )
        )
    else:
        reparsed = json.loads(committed_text)
        re_emitted = document.committed_json(reparsed)
        findings.append(
            _f(
                "W-DET-01", re_emitted == committed_text, "re-emitted", "identical to the file's own committed bytes",
                "committed form re-serialises byte-identically",
            )
        )
    return findings


# --------------------------------------------------------------------------
# Region-document-level checks: W-ROAD-01..03, W-GRAPH-01..06, W-BIO-02 are
# `generate.py`'s own `_validate` (its module docstring: "When `validate.py`
# exists ... this module should call it" -- reused here rather than
# reimplemented, so there is exactly one implementation of each). W-ROAD-04
# is this module's own (`_road_04`, below); `generate._validate`'s delegate
# (`generate._check_road_separation`) calls this same function too, so the
# two can never disagree -- see `_road_04`'s own docstring. W-MAP-02,
# W-APP-01 and the stored-vs-recomputed half of W-ROAD-02
# (`_road_02_stored_arc_mm`) are also this
# module's own.
# --------------------------------------------------------------------------


def _road_map_02(region: Region) -> list[Finding]:
    """W-MAP-02: generated regions -- rows by depth, three lanes, inside
    `content_size`; hand-authored regions -- `y` decreasing with depth
    (bottom-to-top, §7 step 1), inside `content_size`.
    """
    findings: list[Finding] = []
    content_size = region.content_size or {}
    width, height = content_size.get("width"), content_size.get("height")
    if width is None or height is None:
        findings.append(_f("W-MAP-02", False, content_size, "{width, height}", "region has no content_size"))
        return findings

    in_bounds = all(
        n.position is not None and 0 <= n.position[0] <= width and 0 <= n.position[1] <= height
        for n in region.nodes
    )
    findings.append(_f("W-MAP-02", in_bounds, "positions", f"inside {content_size!r}", "every node position is inside content_size"))

    if region.generator == "hand":
        by_depth: dict[int, int] = {}
        for n in region.nodes:
            if n.position is not None:
                by_depth.setdefault(n.depth, n.position[1])
        depths_sorted = sorted(by_depth)
        ys = [by_depth[d] for d in depths_sorted]
        decreasing = all(a >= b for a, b in zip(ys, ys[1:]))
        findings.append(
            _f("W-MAP-02", decreasing, ys, "non-increasing as depth increases", "hand-authored: y decreases with depth")
        )
    else:
        if region.levels is None or region.params is None or not region.seed:
            findings.append(
                _f("W-MAP-02", True, "no seed/levels", "not checked", "generated region missing seed/params for recompute")
            )
        else:
            seed_int = int(region.seed, 16)
            positions, recomputed_size = chart_layout(region, Streams(seed_int))
            matches = recomputed_size == content_size and all(
                n.position is not None and tuple(n.position) == (positions[n.id]["x"], positions[n.id]["y"])
                for n in region.nodes
            )
            findings.append(
                _f("W-MAP-02", matches, "recomputed chart", "matches stored positions", "generated: rows by depth, lanes, recompute matches")
            )
    return findings


def _road_02_stored_arc_mm(doc: dict) -> list[Finding]:
    """W-ROAD-02's "`arc_mm` equals the recomputed arc" clause, checked
    against the *document's own stored value* -- not against `Region.legs`,
    whose `arc_table` `region_from_dict` always recomputes fresh from
    `control_mm` (see this module's docstring and `region_from_dict`'s own
    docstring), so a `Region` alone can never disagree with itself here. A
    hand-authored or otherwise tampered `arc_mm` is only ever caught by
    reading it from `doc` directly, which is what this function does.
    """
    findings: list[Finding] = []
    for leg in doc.get("legs", []):
        control_mm = tuple(tuple(int(c) for c in p) for p in leg["control_mm"])
        recomputed = int(road_mod.arc_table(road_mod.samples(control_mm))[-1])
        stored = leg["arc_mm"]
        findings.append(
            _f(
                "W-ROAD-02", stored == recomputed, stored, recomputed,
                f"leg {leg['id']!r} stored arc_mm equals the arc recomputed from control_mm",
            )
        )
    return findings


def _road_04(region: Region) -> list[Finding]:
    """W-ROAD-04 (§4.4 step 18, revised by §13.14): road samples of two
    different legs are >= 4000mm apart in XZ, except a pair of samples that
    *both* lie within the half of their own leg (by arc) nearest a node the
    two legs share -- not the whole leg over its entire length. This is the
    one implementation of the row: `generate.py`'s own
    `_check_road_separation` (part of the delegated `generate_mod._validate`
    result `validate_region` reuses for every other W-ROAD/W-GRAPH/W-BIO-02
    id below) calls this same function rather than reimplementing it, so
    `generate()`'s own MUST check and this module's §12 gate can never
    disagree. (`generate._road_04_min_dist` still exists, but only as a
    deliberately stricter, whole-leg-exempt pre-filter `generate.py` uses to
    reject shortcut candidates early during generation search -- see its
    docstring there; it is not a second implementation of this check.)
    """
    failures: list[str] = []
    legs = region.legs
    for i in range(len(legs)):
        for j in range(i + 1, len(legs)):
            leg_a, leg_b = legs[i], legs[j]
            shared = {leg_a.from_id, leg_a.to_id} & {leg_b.from_id, leg_b.to_id}
            s1 = np.asarray(leg_a.samples, dtype=np.float64)
            s2 = np.asarray(leg_b.samples, dtype=np.float64)
            dx = s1[:, None, 0] - s2[None, :, 0]
            dz = s1[:, None, 2] - s2[None, :, 2]
            dist = np.sqrt(dx * dx + dz * dz)
            if shared:
                arc_a = np.asarray(leg_a.arc_table, dtype=np.float64)
                arc_b = np.asarray(leg_b.arc_table, dtype=np.float64)
                half_a = leg_a.arc_mm / 2
                half_b = leg_b.arc_mm / 2
                near_a = np.zeros(len(arc_a), dtype=bool)
                if leg_a.from_id in shared:
                    near_a |= arc_a <= half_a
                if leg_a.to_id in shared:
                    near_a |= arc_a >= half_a
                near_b = np.zeros(len(arc_b), dtype=bool)
                if leg_b.from_id in shared:
                    near_b |= arc_b <= half_b
                if leg_b.to_id in shared:
                    near_b |= arc_b >= half_b
                exempt = near_a[:, None] & near_b[None, :]
                dist = np.where(exempt, np.inf, dist)
            min_dist = float(dist.min()) if dist.size else float("inf")
            if min_dist < 4000.0:
                failures.append(
                    f"W-ROAD-04: legs {leg_a.id!r}/{leg_b.id!r} only {min_dist:.1f}mm apart in XZ "
                    "outside the shared-node near-half exemption"
                )
    return [_f("W-ROAD-04", not failures, failures or "none", "[]", "W-ROAD-04 (near-half shared-node exemption, this module's own implementation)")]


def _road_app_01(region: Region, doc: dict) -> list[Finding]:
    """W-APP-01: the current app validator's rules on a linear region, the
    revised rules on any region (forked included). A region generated with
    `forks_max: 0, shortcuts_max: 0` is linear by construction and both
    apply to it; a forked region only satisfies the revised rules.
    """
    from . import app_model

    findings: list[Finding] = []
    graph_failures = app_model.validate_graph(doc)
    findings.append(_f("W-APP-01", not graph_failures, graph_failures or "none", "[]", "revised app validator"))

    is_linear = region.params is not None and region.params.forks_max == 0 and region.params.shortcuts_max == 0
    if is_linear:
        linear_failures = app_model.validate_linear(doc)
        findings.append(_f("W-APP-01", not linear_failures, linear_failures or "none", "[]", "current app validator (linear region)"))
    return findings


def validate_region(region: Region, doc: dict | None = None) -> list[Finding]:
    """Every §12 row whose subject is a single region document: W-ROAD-
    01..03, W-GRAPH-01..06, W-BIO-02 (delegated to `generate._validate`,
    which implements them -- see module docstring), W-DET-01, W-MAP-02,
    W-APP-01, plus this module's own, non-delegated implementations of
    W-ROAD-04 (`_road_04`; `generate._validate` calls this same function --
    see its docstring -- so `validate_region` and `generate()`'s own MUST
    check can never disagree) and, when `doc` is given, the stored-vs-
    recomputed half of W-ROAD-02 (`_road_02_stored_arc_mm`,
    checkable only against the original document -- a `Region` alone always
    agrees with itself, since `region_from_dict` recomputes `arc_table` from
    `control_mm`). `doc` is the original document as loaded/generated, e.g.
    `run`'s `region_doc`; omitted (the common case for a `Region` built by
    hand or by `generate()` with no document round trip) that stored-vs-
    recomputed sub-check reports a passing "not checked" Finding instead of
    the vacuous self-comparison `generate._validate` would otherwise give.
    """
    findings: list[Finding] = []
    params = region.params if region.params is not None else contract.PARAMS_DEFAULT
    failures = generate_mod._validate(region, params)
    by_code: dict[str, list[str]] = {}
    for line in failures:
        code = line.split(":", 1)[0]
        by_code.setdefault(code, []).append(line)
    for code in ("W-ROAD-01", "W-ROAD-02", "W-ROAD-03",
                 "W-GRAPH-01", "W-GRAPH-02", "W-GRAPH-03", "W-GRAPH-04", "W-GRAPH-05", "W-GRAPH-06",
                 "W-BIO-02"):
        lines = by_code.get(code, [])
        findings.append(_f(code, not lines, lines or "none", "[]", f"{code} (via generate._validate)"))

    findings.extend(_road_04(region))
    if doc is not None:
        findings.extend(_road_02_stored_arc_mm(doc))
    else:
        findings.append(
            _f(
                "W-ROAD-02", True, "no source document given", "not checked",
                "stored arc_mm vs recomputed needs the original document (pass doc=...)",
            )
        )

    region_doc = region_to_dict(region)
    findings.extend(check_det_01(region_doc))
    findings.extend(_road_map_02(region))
    findings.extend(_road_app_01(region, region_doc))
    return findings


# --------------------------------------------------------------------------
# Registry/contract-level checks: W-REG-01, W-BIO-01, W-BOSS-01..03,
# W-STAGE-01 (light form -- the full cross-package coincidence check is
# `tests/test_geometry_data.py`'s job), W-NPC-01, W-COPY-02.
# --------------------------------------------------------------------------

_WORLD_CONTRACT_PATH = Path(__file__).resolve().parents[3] / "docs" / "world" / "world-contract.md"


def validate_registries() -> list[Finding]:
    findings: list[Finding] = []

    try:
        sections = contract.registries_from_markdown(_WORLD_CONTRACT_PATH)
        parse_ok = True
        parse_err: object = f"{len(sections)} sections"
    except Exception as exc:  # pragma: no cover - defensive
        sections, parse_ok, parse_err = {}, False, repr(exc)
    findings.append(_f("W-REG-01", parse_ok, parse_err, "parses", "docs/world/world-contract.md parses"))

    if parse_ok:
        node_rows = sections.get("2.1", {}).get("tables", [[]])[0]
        node_ids = [row.get("id", "").strip("`") for row in node_rows]
        findings.append(
            _f("W-REG-01", node_ids == [k.id for k in contract.NODE_KINDS], node_ids, [k.id for k in contract.NODE_KINDS], "§2.1 node kind ids")
        )

        weather_rows = sections.get("2.4", {}).get("tables", [[]])[0]
        weather_ids = [row.get("id", "").strip("`") for row in weather_rows]
        findings.append(
            _f("W-REG-01", weather_ids == [w.id for w in contract.WEATHER_STATES], weather_ids,
               [w.id for w in contract.WEATHER_STATES], "§2.4 weather ids")
        )

        gen_prefix_text = sections.get("10", {}).get("text", "")
        prefixes_ok = all(
            f"{name} #0–#{count - 1}" in gen_prefix_text
            for prefixes in contract.GENERATOR_PREFIXES.values()
            for name, count in prefixes.items()
        )
        findings.append(_f("W-REG-01", prefixes_ok, contract.GENERATOR_PREFIXES, "mentioned in §10 as '<name> #0-#(count-1)'", "§10 generator prefixes"))

        banned_text = sections.get("9.4", {}).get("text", "")
        banned_ok = all(word in banned_text for word in contract.BANNED_EXTRA_WORDS)
        findings.append(_f("W-REG-01", banned_ok, "extra words", "present in §9.4", "§9.4 banned extra words present"))

    # W-BIO-01: every biome floor > 0; from any skill vector every weight >
    # 0; a full affinity adds exactly affinity_gain.
    from . import biomes as biomes_mod

    floors_ok = all(b.floor_permille > 0 for b in contract.BIOMES)
    findings.append(_f("W-BIO-01", floors_ok, [b.floor_permille for b in contract.BIOMES], "> 0", "every biome floor > 0"))

    zero_levels = [1] * len(contract.SKILL_IDS)
    zero_weights = biomes_mod.weights(zero_levels, contract.PARAMS_DEFAULT)
    positive_ok = all(w > 0 for w in zero_weights)
    findings.append(_f("W-BIO-01", positive_ok, zero_weights, "> 0", "every biome weight > 0 at the lowest skill vector"))

    max_levels = [99] * len(contract.SKILL_IDS)
    max_weights = biomes_mod.weights(max_levels, contract.PARAMS_DEFAULT)
    gains_ok = True
    for i, biome in enumerate(contract.BIOMES):
        if not biome.affinity:
            continue
        if max_weights[i] != biome.floor_permille + contract.PARAMS_DEFAULT.affinity_gain:
            gains_ok = False
    findings.append(_f("W-BIO-01", gains_ok, max_weights, "floor + affinity_gain", "a full affinity adds exactly affinity_gain"))

    # W-BOSS-01: leans and weaknesses from the closed vocabularies.
    leans_ok = all(b.lean in contract.LEANS for b in contract.BOSSES)
    weaknesses_ok = all(b.weakness in contract.WEAKNESSES for b in contract.BOSSES)
    findings.append(_f("W-BOSS-01", leans_ok and weaknesses_ok, [(b.lean, b.weakness) for b in contract.BOSSES],
                       (contract.LEANS, contract.WEAKNESSES), "boss leans/weaknesses are closed vocabularies"))

    # W-BOSS-02: any three consecutive region_index values yield three
    # distinct leans.
    boss_02_ok = True
    for start in range(0, 30):
        leans = {bosses_mod.pick(start + k).lean for k in range(3)}
        if len(leans) != 3:
            boss_02_ok = False
            break
    findings.append(_f("W-BOSS-02", boss_02_ok, "leans over 30 windows", "3 distinct", "any 3 consecutive region_index give 3 distinct leans"))

    # W-BOSS-03: every tier has all three leans.
    tiers = {b.tier for b in contract.BOSSES}
    boss_03_ok = all({b.lean for b in contract.BOSSES if b.tier == t} == set(contract.LEANS) for t in tiers)
    findings.append(_f("W-BOSS-03", boss_03_ok, tiers, "each tier has all 3 leans", "every tier has all three leans"))

    # W-STAGE-01 (light form): the campfire fire/bedroll and every stage's
    # pet_mark sockets are present and internally consistent; the actual
    # cross-package coincidence with the character contract's sockets is
    # `tests/test_geometry_data.py`'s `test_W_STAGE_01_...` (imports the
    # character package by path -- not duplicated at runtime here).
    stage_socket_ids = {(s.stage, s.socket) for s in contract.STAGE_SOCKETS}
    needed = {("all", "character_mark"), ("all", "pet_mark"), ("stage_campfire", "fire"), ("stage_campfire", "bedroll")}
    stage_ok = needed <= stage_socket_ids
    findings.append(_f("W-STAGE-01", stage_ok, sorted(stage_socket_ids), sorted(needed), "required stage sockets present (full coincidence: see tests/)"))

    # W-NPC-01: the reaction registry is empty in 1.0; every entry (none
    # yet) satisfies the closed valence/schema (contract.NpcReaction's own
    # __post_init__ already enforces this at construction).
    npc_ok = len(contract.REACTIONS) == 0
    findings.append(_f("W-NPC-01", npc_ok, len(contract.REACTIONS), 0, "reaction registry is empty in generator 1.0"))

    # W-COPY-02: every §2.9 display form is clear of the banned list.
    copy_findings = check_copy([v.display for v in contract.GATE_VERBS])
    for cf in copy_findings:
        findings.append(dataclasses.replace(cf, id="W-COPY-02", message="§2.9 gate verb display forms are clear of BANNED"))

    return findings


# --------------------------------------------------------------------------
# W-COPY-01/02 -- the banned-vocabulary scan.
# --------------------------------------------------------------------------


def check_copy(strings_or_doc) -> list[Finding]:
    """Scan `strings_or_doc` -- either a document/registry record (passed
    through `copy.scan`) or an already-flat list of display strings -- for
    any whole-word, case-insensitive occurrence of a banned word (§9.4 ∪
    Appendix D, `contract.BANNED`). Returns one `Finding` (id left as
    `"W-COPY-01"`; `validate_registries` relabels it `"W-COPY-02"` for the
    gate-verb check).
    """
    import re

    if isinstance(strings_or_doc, list) and all(isinstance(s, str) for s in strings_or_doc):
        strings = strings_or_doc
    else:
        strings = copy_mod.scan(strings_or_doc)

    offenders: list[str] = []
    for s in strings:
        for word in contract.BANNED:
            if re.search(rf"(?<![A-Za-z0-9]){re.escape(word)}(?![A-Za-z0-9])", s, re.IGNORECASE):
                offenders.append(f"{s!r} contains banned word {word!r}")
    return [_f("W-COPY-01", not offenders, offenders or "clear", "no banned word", "banned-vocabulary scan")]


# --------------------------------------------------------------------------
# Vista-document-level checks: W-COMP-01..05, checkable from the document
# alone (props carry kind, s_mm, u_mm, footprint_mm, height_mm, band).
# --------------------------------------------------------------------------

_CARRIAGEWAY_HALF_MM = 1200


def _forward_ahead_points(vista: dict, max_ahead_mm: int = 15000) -> list[tuple[int, int, int]]:
    """The `road` array's own entries with `0 < s' - s <= max_ahead_mm`,
    reconstructed from the document alone -- no region access, matching
    `validate_vista`'s "checkable from the document alone" contract.

    §6.1's `road` array is built at fixed 2 000 mm steps of continuation-
    path distance, ascending, a fork's lower-`leg_ordinal` branch first
    (`composer._build_road_array`); past a fork it carries *two* entries at
    the same distance (one per branch), so an entry's distance cannot be
    read off its array index alone (`i * 2000 - 12000`, this function's
    predecessor) once a fork falls inside the window. Reconstructing it
    instead:

    - the character's own leg/`s_mm` (the vista's `"leg"`/`"s_mm"`) is
      distance 0; every other entry of that *same* leg is exactly
      `s_mm - vista["s_mm"]` ahead (or behind) of it -- one leg, one
      distance mapping, by construction;
    - more generally, two entries of the *same* leg id are always exactly
      2 000 mm apart in distance, however many other legs' entries (fork
      siblings) are interleaved between them in the array, since a leg
      contributes at most one entry per distance step and none are skipped
      while it remains within the window;
    - a leg's *first* appearance in the array follows immediately after the
      thread it continues: if that immediately-preceding entry's own leg
      has no further entries later in the array (its thread just ended --
      a node crossing, forking or not), the new leg starts 2 000 mm beyond
      it; if that leg *does* reappear later (it is still active), the new
      leg is a fork sibling joining it at the very same distance.
    """
    road = vista.get("road", [])
    leg0, s0 = vista.get("leg"), vista.get("s_mm")
    start_idx = next(
        (i for i, r in enumerate(road) if r["leg"] == leg0 and r["s_mm"] == s0), None
    )
    if start_idx is None:
        return []

    last_occurrence: dict[str, int] = {}
    for i, r in enumerate(road):
        last_occurrence[r["leg"]] = i

    dist_by_index: dict[int, int] = {start_idx: 0}
    last_d_for_leg: dict[str, int] = {leg0: 0}
    for i in range(start_idx + 1, len(road)):
        leg = road[i]["leg"]
        if leg in last_d_for_leg:
            d = last_d_for_leg[leg] + 2000
        else:
            prev_leg = road[i - 1]["leg"]
            prev_d = dist_by_index[i - 1]
            d = prev_d + 2000 if last_occurrence[prev_leg] == i - 1 else prev_d
        last_d_for_leg[leg] = d
        dist_by_index[i] = d

    return [
        (road[i]["x_mm"], road[i]["y_mm"], road[i]["z_mm"])
        for i in range(start_idx + 1, len(road))
        if 0 < dist_by_index[i] <= max_ahead_mm
    ]


def _camera_from_vista(vista: dict, road: list[dict]):
    """§1.4's camera position, reconstructed from the `road` array's own
    entry at the character's position (`(u, h, Δs) = (0, 3500, -5000)` in
    the road frame there) -- the document carries that frame's origin and
    tangent (`x_mm`/`y_mm`/`z_mm`, `tx_e6`/`tz_e6`) directly, so this needs
    no region access either. `None` if the character's own entry cannot be
    found (a document not shaped like `compose`'s output).
    """
    leg0, s0 = vista.get("leg"), vista.get("s_mm")
    entry = next((r for r in road if r["leg"] == leg0 and r["s_mm"] == s0), None)
    if entry is None:
        return None
    zx, zz = entry["tx_e6"] / 1_000_000, entry["tz_e6"] / 1_000_000
    return (entry["x_mm"] - 5000 * zx, entry["y_mm"] + 3500, entry["z_mm"] - 5000 * zz)


def validate_vista(vista: dict, *, region: Region | None = None) -> list[Finding]:
    """`region` is optional context this check can use when a caller has it
    (e.g. `cli.py`'s `compose` command, which just built `vista` from one):
    every row is checkable from `vista` alone, but W-COMP-03's boss-radius
    sub-check reports an explicit "not checked" Finding instead of guessing
    without it -- see that check, below.
    """
    findings: list[Finding] = []

    # W-COMP-01: framing never occludes the road within 15 000 mm ahead.
    road = vista.get("road", [])
    ahead_points = _forward_ahead_points(vista)
    camera = _camera_from_vista(vista, road)
    framing = vista.get("framing") or {}
    props = vista.get("props", [])
    occludes = False
    if camera is not None:
        for side in ("left", "right"):
            idx = framing.get(side)
            if idx is None:
                continue
            prop = props[idx]
            for target in ahead_points:
                if _segment_hits_cylinder(
                    camera, target, prop["x_mm"], prop["z_mm"], prop["footprint_mm"], prop["y_mm"], prop["height_mm"]
                ):
                    occludes = True
        findings.append(_f("W-COMP-01", not occludes, occludes, False, "framing does not occlude the road within 15 000 mm ahead"))
    else:
        findings.append(
            _f("W-COMP-01", True, "no leg/s_mm entry found in road", "not checked", "occlusion check needs the character's own road-array entry")
        )

    # W-COMP-02: no non-stage footprint on the carriageway (footprint_mm is
    # a *radius* everywhere else in this contract -- composer.py's own
    # placement rejection and test_composer.py's assertions both use it
    # un-halved; §2.6: "|u| - r >= 1200").
    on_carriageway = [
        p for p in props
        if abs(p["u_mm"]) - p["footprint_mm"] < _CARRIAGEWAY_HALF_MM
    ]
    findings.append(_f("W-COMP-02", not on_carriageway, on_carriageway or "none", "clear", "no prop footprint obstructs the carriageway"))

    # W-COMP-03: no composer prop inside a stage radius or an apron.
    # Document-only: checked against the vista's own "stage"/"shortcut_stages"
    # frames (the only node positions the document carries). A non-boss
    # stage's radius is exactly STAGE_RADIUS_DEFAULT (§5: "4 000 mm for
    # every kind except boss"); a boss's is its own, larger §2.8 value,
    # which this vista document does not name (Appendix C's "stage" carries
    # only the node id and kind, never a boss id) -- so a boss-kind stage's
    # radius sub-check needs `region` (`region.boss["id"]` ->
    # `contract.boss_by_id(...).stage_radius_mm`); without it this reports
    # an explicit "not checked" Finding for that one stage rather than
    # silently using the smaller default, which would under-report (a prop
    # legitimately excluded only by the smaller default radius would pass
    # here despite standing inside the boss's real, larger one).
    stage = vista.get("stage")
    frames_and_radii: list[tuple[dict, int]] = []
    boss_stage_unchecked = False
    if stage is not None:
        if stage["kind"] == "boss":
            if region is not None and region.boss is not None:
                frames_and_radii.append((stage["frame"], contract.boss_by_id(region.boss["id"]).stage_radius_mm))
            else:
                boss_stage_unchecked = True
        else:
            frames_and_radii.append((stage["frame"], contract.STAGE_RADIUS_DEFAULT))
    for sc in vista.get("shortcut_stages", []):
        frames_and_radii.append((sc["frame"], contract.STAGE_RADIUS_DEFAULT))

    inside_radius = []
    for p in props:
        for frame, radius in frames_and_radii:
            dist = ((p["x_mm"] - frame["x_mm"]) ** 2 + (p["z_mm"] - frame["z_mm"]) ** 2) ** 0.5
            if dist < radius:
                inside_radius.append(p)
                break
    findings.append(_f("W-COMP-03", not inside_radius, len(inside_radius), 0, "no prop inside the stage radius of a stage this vista names"))
    if stage is None and not vista.get("shortcut_stages"):
        findings.append(_f("W-COMP-03", True, "no stage in this vista", "not checked", "stage-radius check needs a stage; none present"))
    if boss_stage_unchecked:
        findings.append(
            _f(
                "W-COMP-03", True, "boss stage_radius_mm unknown without region", "not checked",
                "this vista's stage is a boss's; pass validate_vista(vista, region=...) for its real (larger) radius",
            )
        )
    # The apron half of this row (§6.2: "0 < Δs <= 12 000 along the end
    # tangent and |u| <= 8 000") needs the entrance/boss node's own end
    # tangent -- region-graph geometry no vista document carries -- so it
    # is never silently skipped: an explicit "not checked" Finding, always.
    findings.append(
        _f(
            "W-COMP-03", True, "apron", "not checked",
            "apron test needs the region's entrance/boss end tangent, not carried in a vista document",
        )
    )

    # W-COMP-04: exactly one focal -- the schema itself is a single dict,
    # either a prop station (carries "station"/"asset") or a stage fallback
    # (carries only "stage"), never both and never a list.
    focal = vista.get("focal")
    is_station = isinstance(focal, dict) and "station" in focal and "asset" in focal and "stage" not in focal
    is_stage = isinstance(focal, dict) and "stage" in focal and "station" not in focal
    focal_shape_ok = is_station or is_stage
    findings.append(_f("W-COMP-04", focal_shape_ok, focal, "exactly one focal (prop station xor stage)", "exactly one focal"))

    # W-COMP-05: table-row props per band within budget.
    row_counts: dict[str, int] = {}
    for p in props:
        if p.get("kind") == "row":
            row_counts[p["band"]] = row_counts.get(p["band"], 0) + 1
    over_budget = {band: n for band, n in row_counts.items() if n > contract.BUDGETS.get(band, 0)}
    findings.append(_f("W-COMP-05", not over_budget, row_counts, contract.BUDGETS, "table-row props stay within the per-band budget"))

    return findings


# --------------------------------------------------------------------------
# W-PROP-01 -- prop spec budget, anchor and fields.
# --------------------------------------------------------------------------

_TRIANGLE_BUDGET: dict[str, int] = {
    "tree": 1500, "rock": 800, "ruin": 4000, "structure": 3000,
    "marker": 200, "light": 300, "creature": 1200, "boss": 6000,
}
_ROLES = ("trail_stone", "fire", "bedroll", "anvil", "stall", "chest", "cairn", "sign", "gate", "none")
_SILHOUETTES = ("spire", "mass", "spread", "low")


def validate_prop_spec(spec: dict) -> list[Finding]:
    """W-PROP-01 (§11.3): `class` is a known `PropClass`; `role` is one of
    the closed vocabulary; `footprint_mm`/`height_mm` are positive integers;
    `silhouette` is one of the closed vocabulary; the spec's own declared
    triangle count (if given) is within its class's budget.
    """
    findings: list[Finding] = []
    cls = spec.get("class")
    class_ids = {c.id for c in contract.PROP_CLASSES}
    findings.append(_f("W-PROP-01", cls in class_ids, cls, sorted(class_ids), "prop class is registered"))

    role = spec.get("role")
    findings.append(_f("W-PROP-01", role in _ROLES, role, _ROLES, "prop role is in the closed vocabulary"))

    silhouette = spec.get("silhouette")
    findings.append(_f("W-PROP-01", silhouette in _SILHOUETTES, silhouette, _SILHOUETTES, "prop silhouette is in the closed vocabulary"))

    footprint_mm = spec.get("footprint_mm")
    height_mm = spec.get("height_mm")
    dims_ok = isinstance(footprint_mm, int) and footprint_mm > 0 and isinstance(height_mm, int) and height_mm > 0
    findings.append(_f("W-PROP-01", dims_ok, (footprint_mm, height_mm), "positive ints", "footprint_mm/height_mm are positive integers"))

    if cls in class_ids:
        budget = _TRIANGLE_BUDGET[cls]
        triangles = spec.get("triangles")
        if triangles is None:
            findings.append(_f("W-PROP-01", True, "no triangle count declared", "not checked", "spec does not declare a triangle count"))
        else:
            findings.append(_f("W-PROP-01", triangles <= budget, triangles, budget, f"triangle budget for class {cls!r}"))

    return findings


# --------------------------------------------------------------------------
# W-NOISE-01 -- golden lattice and interpolated noise values.
# --------------------------------------------------------------------------


def check_noise_golden(golden_path) -> list[Finding]:
    """W-NOISE-01: recompute every entry of the noise golden file at
    `golden_path` (`{"seed": int, "lattice": [{"i","j","v"}...], "samples":
    [{"x","y","value"}...]}`) and compare exactly.
    """
    findings: list[Finding] = []
    golden = json.loads(Path(golden_path).read_text(encoding="utf-8"))

    lattice_ok = True
    for entry in golden["lattice"]:
        i, j, expected = entry["i"], entry["j"], entry["v"]
        # A fresh `Streams` per lattice point: `noise.py`'s per-instance
        # memoisation is what prevents a *second* draw at the same (i, j)
        # within one `Streams` (a real generate/compose call only ever
        # queries a lattice point once per instance anyway, via `noise2`'s
        # cache) -- checking each point against its own fresh stream means
        # the golden file's own entry order cannot matter.
        got = Streams(golden["seed"]).draw("noise", 0, 65535, i, j) / 65535
        if got != expected:
            lattice_ok = False
    findings.append(_f("W-NOISE-01", lattice_ok, "lattice", "matches golden", "golden lattice values match exactly"))

    samples_ok = True
    for entry in golden["samples"]:
        s = Streams(golden["seed"])
        got = noise2(s, entry["x"], entry["y"])
        if got != entry["value"]:
            samples_ok = False
    findings.append(_f("W-NOISE-01", samples_ok, "samples", "matches golden", "golden interpolated values match exactly"))

    return findings


# --------------------------------------------------------------------------
# W-DET-04 -- the position fold and replay verification (§8.3).
# --------------------------------------------------------------------------


def fold_position(region: Region, spend_log, respawn_node: str | None = None):
    """§8.3's position fold: a left fold over `spend_log` entries, each
    either `{"leg": leg_id, "amount": int}` (a spend) or `{"death": true}` (a
    death, moving the player to `respawn_node`, defaulting to the entrance --
    the respawn node itself is the app's own record, §13.10, not derivable
    from the region alone, so it is a parameter here). Returns `{"node":
    id}` if the fold ends at rest, or `{"leg": id, "s_mm": int}` if it ends
    mid-leg with `spent` spend still on the current leg.
    """
    node = entrance_id(region)
    current_leg: Leg | None = None
    spent = 0
    respawn = respawn_node if respawn_node is not None else entrance_id(region)

    for entry in spend_log:
        if entry.get("death"):
            node = respawn
            current_leg = None
            spent = 0
            continue
        leg = leg_by_id(region, entry["leg"])
        amount = int(entry["amount"])
        if current_leg is not None and current_leg.id != leg.id:
            # A spend on a different leg than the one in progress starts
            # fresh on it (the app would only ever spend on the leg the
            # player is currently on; this fold accepts the literal input).
            spent = 0
        current_leg = leg
        spent += amount
        if spent >= leg.cost_mp:
            node = leg.to_id
            current_leg = None
            spent = 0

    if current_leg is None:
        return {"node": node}
    s_mm = (current_leg.arc_mm * spent) // current_leg.cost_mp
    return {"leg": current_leg.id, "s_mm": s_mm}


def verify_replay(region: Region, recorded: dict, generate_fn=None) -> Finding:
    """W-DET-04's regeneration half: `recorded` is `{"generator_version":
    str, "seed": int, "levels": [...], "params": {...}, "canonical_sha256":
    str}` (§8.3's spend-log record). Regenerating with the recorded
    generator version and comparing the canonical hash is a replay error
    (rejected) on any mismatch, generator-version included: a recorded
    version this reference does not carry is rejected without regenerating.
    """
    version = recorded["generator_version"]
    if version not in contract.PARAMS_BY_GENERATOR:
        return _f(
            "W-DET-04", False, version, sorted(contract.PARAMS_BY_GENERATOR),
            "recorded generator_version is not one this reference can regenerate: rejected",
        )
    gen = generate_fn or generate_mod.generate
    params = recorded["params"]
    if not isinstance(params, contract.GenParams):
        params = contract.PARAMS_BY_GENERATOR[version](**params)
    region_again = gen(recorded["seed"], recorded["levels"], params, version)
    doc = region_to_dict(region_again)
    got_hash = document.sha256_canonical(doc)
    ok = got_hash == recorded["canonical_sha256"]
    return _f("W-DET-04", ok, got_hash, recorded["canonical_sha256"], "regenerating a recorded input reproduces the recorded canonical hash")


# --------------------------------------------------------------------------
# W-DET-02 -- golden files reproduce byte for byte.
# --------------------------------------------------------------------------


def regenerate_and_compare(golden_doc: dict, regenerated_doc: dict) -> Finding:
    """W-DET-02: `canonical_json(golden_doc) == canonical_json(regenerated_doc)`."""
    a = document.canonical_json(golden_doc)
    b = document.canonical_json(regenerated_doc)
    return _f("W-DET-02", a == b, "regenerated canonical bytes", "golden canonical bytes", "golden file reproduces byte for byte")


# --------------------------------------------------------------------------
# The pipeline's single entry point: every check `region_doc` alone (plus
# the always-available registries) supports.
# --------------------------------------------------------------------------


def run(region_doc: dict) -> list[Finding]:
    """Run every §12 row this module can check from a region document alone:
    `validate_region` plus `validate_registries` (contract-level, the same
    for any document). Used by `cli.py`'s `build` and `validate` commands.
    """
    region = region_from_dict(region_doc)
    findings = validate_region(region, doc=region_doc)
    findings.extend(validate_registries())
    findings.extend(check_copy(region_doc))
    return findings
