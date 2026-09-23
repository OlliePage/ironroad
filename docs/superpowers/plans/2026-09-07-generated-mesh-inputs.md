# Generated Mesh Inputs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a generated or third-party mesh be a committed input to a script or a drawing — never an exported source — with provenance, a licence row and a validator check that enforces it.

**Architecture:** Three changes, in order. First the art validator goes green again (`accepted` is a status the decision log already uses and §2.6 never defined). Then a new conformance row, T-ART-06, requires every file under a `raw/` input directory to carry a provenance sidecar and to be named by the `# in:` header of a committed script. Then the contract text is amended to say what the code now checks, and AD-013 records the decision. No art is made by this plan; it builds the road the art travels on.

**Tech Stack:** Python 3 (no dependencies beyond the repo `.venv`), pytest, Markdown.

**Spec:** `docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md`

**Roadmap node:** `ch-mesh-inputs`. Follow-ons already filed: `fi-blockout-trial`, `wd-hero-meshes`, `wd-stage-props`.

## Global Constraints

- Work in a worktree off `master`; never `git stash` (the stash stack is shared).
- The art contract's own rules bind this work: a decision row goes in `docs/art/decision-log.md` at the moment the decision is taken, with `origin` `USER` or `AI` (§2.6).
- `python3 tools/art/validate_art.py` must exit clean at the end of every task after task 1. A red row is a breach, not a warning (§8).
- `python3 -m pytest tools/art/tests -q` must pass at the end of every task.
- Contract version at the top of `docs/art/art-pipeline-contract.md` changes when a clause changes (§7): `1.0.0` → `1.1.0`.
- Do not edit `docs/roadmap/index.html` or `docs/roadmap/tech-tree.html` by hand; `claim.py` and `build_tech_tree.py` write them.
- The character body and its garments are out of scope and stay script-only.

---

### Task 1: `accepted` is a decision-log status

**Files:**
- Modify: `tools/art/validate_art.py:15`
- Modify: `docs/art/art-pipeline-contract.md` (§2.6 status list)
- Modify: `docs/art/decision-log.md` (the statuses sentence in the preamble)
- Test: `tools/art/tests/test_validate_art.py`

**Interfaces:**
- Consumes: nothing.
- Produces: `va.STATUSES` gains `"accepted"`. Later tasks rely on `validate_art.py` exiting clean.

- [ ] **Step 1: Write the failing test**

Add to `tools/art/tests/test_validate_art.py`:

```python
def test_accepted_is_a_status(tmp_path):
    log = """# log
| Id | Date | Decision | Origin | Status | Evidence |
|---|---|---|---|---|---|
| AD-001 | 2026-09-01 | first | USER | accepted | x |
"""
    assert va.validate(make_tree(tmp_path, log)) == []


def test_real_decision_log_is_clean():
    assert va.check_decision_log(REPO) == []
```

- [ ] **Step 2: Run the tests to verify they fail**

From the main repository root, using the assigned checkout (create it if absent):
`cd .claude/worktrees/mesh-inputs && python3 -m pytest tools/art/tests/test_validate_art.py -q -k "accepted or real_decision"`

Expected: both FAIL with `status 'accepted' is not in the §2.6 list`.

- [ ] **Step 3: Add the status**

In `tools/art/validate_art.py`, line 15:

```python
STATUSES = {"in build", "proposed", "accepted", "rejected", "anchor"}
```

- [ ] **Step 4: Say so in the two documents**

In `docs/art/art-pipeline-contract.md` §2.6, the sentence that reads

```
A row's `status` is kept current: `in
build`, `proposed`, `rejected`, `superseded by AD-nnn`.
```

becomes

```
A row's `status` is kept current: `in
build`, `proposed`, `accepted`, `rejected`, `superseded by AD-nnn`. `accepted`
is a decision the art director has agreed and nothing has yet built; `in build`
is one the build has reached.
```

In `docs/art/decision-log.md`, the preamble sentence

```
Statuses: `in build`, `proposed`,
`rejected`, `superseded by AD-nnn`, `anchor`.
```

becomes

```
Statuses: `in build`, `proposed`,
`accepted`, `rejected`, `superseded by AD-nnn`, `anchor`.
```

- [ ] **Step 5: Run the tests and the validator**

Run: `python3 -m pytest tools/art/tests -q && python3 tools/art/validate_art.py; echo "validator exit $?"`

Expected: tests PASS; validator prints nothing and `validator exit 0`.

- [ ] **Step 6: Commit**

```bash
git add tools/art/validate_art.py tools/art/tests/test_validate_art.py docs/art/art-pipeline-contract.md docs/art/decision-log.md
git commit -m "The art gate goes green: 'accepted' is a status §2.6 never defined"
```

---

### Task 2: T-ART-06, provenance on every raw input

**Files:**
- Modify: `tools/art/validate_art.py` (new `check_raw_inputs`, new `IN_HEADER` pattern, add to `CHECKS`)
- Test: `tools/art/tests/test_validate_art.py`

**Interfaces:**
- Consumes: `va.STATUSES` from task 1 (only so the suite is green).
- Produces: `va.check_raw_inputs(root: Path) -> list[str]` and `va.IN_HEADER`, a compiled regex matching `# in: <path>` lines. Task 3's contract §8 table documents this row.

**What the row checks.** A *raw input* is any file directly under a directory named `raw/` anywhere in `assets/` or `design/`. For each one:

1. a sibling `<full filename>.provenance.txt` exists — `boss_warden.glb` → `boss_warden.glb.provenance.txt`;
2. that sidecar has a `tool:`, a `licence:` and a `date:` line, each with a non-empty value;
3. some script under `tools/*/blender/` names the input's repo-relative path in an `# in:` header.

Rule 3 is what makes "an input, never a source" checkable: a mesh nobody's script consumes is either dead weight or is reaching the build another way.

- [ ] **Step 1: Write the failing tests**

Add to `tools/art/tests/test_validate_art.py`:

```python
def _raw(root: Path, name: str = "warden.glb") -> Path:
    raw = root / "assets" / "world" / "bosses" / "warden" / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    mesh = raw / name
    mesh.write_bytes(b"glTF stub")
    return mesh


def _script(root: Path, body: str, name: str = "warden.py") -> Path:
    b = root / "tools" / "world" / "blender"
    b.mkdir(parents=True, exist_ok=True)
    script = b / name
    script.write_text(body)
    return script


PROV_OK = "tool: Meshy 5\nsource: design/concepts/warden/a.png\nlicence: Meshy Pro, commercial\ndate: 2026-09-07\n"


def test_raw_input_without_provenance_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    _raw(root)
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "no warden.glb.provenance.txt sidecar" in breaches[0]


def test_provenance_needs_tool_licence_and_date(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    _script(root, "# in: assets/world/bosses/warden/raw/warden.glb\n# out: x\n")
    mesh.with_name(mesh.name + ".provenance.txt").write_text("source: a.png\n")
    breaches = va.check_raw_inputs(root)
    assert any("no 'tool:' line" in b for b in breaches)
    assert any("no 'licence:' line" in b for b in breaches)
    assert any("no 'date:' line" in b for b in breaches)


def test_raw_input_no_script_consumes_it_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "no script declares it with '# in:'" in breaches[0]


def test_declared_raw_input_with_provenance_passes(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    _script(root, "# in: assets/world/bosses/warden/raw/warden.glb\n# out: x\nimport bpy\n")
    assert va.check_raw_inputs(root) == []


def test_in_header_naming_a_missing_input_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    _script(root, "# in: assets/world/bosses/ghost/raw/ghost.glb\n# out: x\n")
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "declared input" in breaches[0] and "does not exist" in breaches[0]


def test_provenance_sidecar_is_not_itself_a_raw_input(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    _script(root, "# in: assets/world/bosses/warden/raw/warden.glb\n# out: x\n")
    assert va.check_raw_inputs(root) == []
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest tools/art/tests/test_validate_art.py -q -k "raw or provenance or in_header"`

Expected: FAIL with `AttributeError: module 'validate_art' has no attribute 'check_raw_inputs'`.

- [ ] **Step 3: Write the check**

In `tools/art/validate_art.py`, beside `OUT_HEADER` (line 19):

```python
IN_HEADER = re.compile(r"^#\s*in:\s*(\S.*?)\s*$", re.MULTILINE)
PROVENANCE_FIELDS = ("tool", "licence", "date")
```

and after `check_blender_scripts`:

```python
def _blender_scripts(root: Path) -> list[Path]:
    return [
        s for s in sorted(root.glob("tools/*/blender/*.py"))
        if not s.name.startswith("_") and s.name != "conftest.py"
    ]


def check_raw_inputs(root: Path) -> list[str]:
    """T-ART-06: every raw input has provenance and is declared by a script's '# in:'."""
    breaches: list[str] = []
    declared: set[str] = set()
    for script in _blender_scripts(root):
        for ref in IN_HEADER.findall(script.read_text(encoding="utf-8")):
            declared.add(ref)
            if not (root / ref).exists():
                breaches.append(
                    f"T-ART-06 {_rel(root, script)}: declared input {ref} does not exist"
                )
    for top in ("assets", "design"):
        base = root / top
        if not base.exists():
            continue
        for raw_dir in sorted(base.rglob("raw")):
            if not raw_dir.is_dir():
                continue
            for item in sorted(raw_dir.iterdir()):
                if not item.is_file() or item.name.endswith(".provenance.txt"):
                    continue
                rel = _rel(root, item)
                sidecar = item.with_name(item.name + ".provenance.txt")
                if not sidecar.exists():
                    breaches.append(f"T-ART-06 {rel}: no {sidecar.name} sidecar")
                else:
                    text = sidecar.read_text(encoding="utf-8")
                    for field in PROVENANCE_FIELDS:
                        if not re.search(rf"^{field}:\s*\S", text, re.MULTILINE | re.IGNORECASE):
                            breaches.append(
                                f"T-ART-06 {_rel(root, sidecar)}: no '{field}:' line"
                            )
                if rel not in declared:
                    breaches.append(f"T-ART-06 {rel}: no script declares it with '# in:'")
    return breaches
```

Add it to the `CHECKS` tuple at the bottom of the file, after `check_blender_scripts`:

```python
CHECKS = (
    check_concept_sidecars,
    check_blender_scripts,
    check_raw_inputs,
    check_decision_log,
    check_reviews,
    check_no_blend_files,
)
```

Read the existing `CHECKS` tuple before editing it and preserve the order of the entries already there; only `check_raw_inputs` is new.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m pytest tools/art/tests -q && python3 tools/art/validate_art.py; echo "validator exit $?"`

Expected: every test PASSES; `validator exit 0` (the repository has no `raw/` directories yet, so the new row is silent on it).

- [ ] **Step 5: Commit**

```bash
git add tools/art/validate_art.py tools/art/tests/test_validate_art.py
git commit -m "T-ART-06: a raw input needs provenance and a script that names it"
```

---

### Task 3: The contract amendment and AD-013

**Files:**
- Modify: `docs/art/art-pipeline-contract.md` (version line, §3.2, new §3.4, §5 table, §6 bullet, §8 table)
- Modify: `docs/art/decision-log.md` (AD-013)

**Interfaces:**
- Consumes: `check_raw_inputs` from task 2 — §8's new row documents exactly what it checks.
- Produces: the contract text every later art session reads. No code.

- [ ] **Step 1: Bump the version**

The header line becomes:

```
**Version 1.1.0, ratified 2026-09-05; amended 2026-09-07 (AD-013).** This document fixes how every piece of
```

- [ ] **Step 2: Rewrite the §6 bullet**

Replace the whole `**No generated meshes as sources.**` bullet with:

```markdown
- **No generated meshes as sources — but they may be inputs.** A mesh from
  Rodin, Meshy, Hunyuan, an image-to-3D service or a CC0 kit may never be an
  exported source. It may be a **committed input to a script or to a drawing**
  under §3.4. For the character body and its garments not even that: the
  registry's joint positions, the region values, the shape keys and the growth
  bands make the script the only way, and the body's whole purpose is that it
  changes with proportion.
```

- [ ] **Step 3: Add §3.4**

After §3.3 (`Referee renders`), before `## 4. Style anchors`:

```markdown
### 3.4 Generated and third-party meshes

A generated or third-party mesh is an **input**, never an output. It is
committed under a `raw/` directory beside the asset it feeds, with a
`<filename>.provenance.txt` sidecar:

```
tool: Meshy 5, image-to-3D
source: design/concepts/warden/2026-09-07-warden-front.png
licence: Meshy Pro plan, commercial use
date: 2026-09-07
```

A committed script names it in an `# in:` header and does every downstream
step deterministically — decimate to the governing contract's triangle budget,
anchor at the origin, orient +Y up and front toward +Z, scale to metres,
assign materials, export. What the manifest hashes and the build consumes is
the script's output; the raw input never reaches the build on its own. The
licence is recorded in the decision log, as §3.2 already requires for Poly
Haven.

This is what makes the route safe: the input is committed, the script is
committed, and two runs still give an asset the validator cannot tell apart.
A mesh no script declares is a breach (§8, T-ART-06).

Where a generated mesh earns its place is a judgement per asset, and the
principle is that it rises with complexity and falls away when a family or a
fixed viewing angle is wanted: heroes and one-offs (ruins, bosses, creature
blockouts) yes; things needed as families with variation (trees, rocks) or at
200 to 300 triangles (a trail stone, a fire, a bedroll) no, because a script
is quicker than the cleanup; anything seen from one fixed angle at map scale
is drawn, not modelled. `docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md`
sorts the current asset list and argues each row.
```

- [ ] **Step 4: Add the §5 location row**

In the §5 table, after the `Blender scripts (the sources)` row:

```markdown
| Generated and third-party mesh inputs | `<asset directory>/raw/` with a `.provenance.txt` each |
```

- [ ] **Step 5: Add the §8 conformance row**

After the `T-ART-05` row:

```markdown
| T-ART-06 | Every file under a `raw/` directory in `assets/` or `design/` has a `.provenance.txt` sidecar naming a `tool`, a `licence` and a `date`, and is declared by the `# in:` header of a script under `tools/*/blender/`; every `# in:` names a file that exists. |
```

- [ ] **Step 6: Add AD-013 to the decision log**

Append to the table in `docs/art/decision-log.md`:

```markdown
| AD-013 | 2026-09-07 | A generated or third-party mesh (Meshy, Rodin, Hunyuan, a CC0 kit) may be a committed input to a script or a drawing, never an exported source: provenance sidecar, licence recorded here, a script does every downstream step, the manifest hashes the script's output. The character body and its garments stay script-only. Amends §6, adds §3.4 and T-ART-06. | AI | accepted | `docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md`; Ollie, 2026-09-07 |
```

- [ ] **Step 7: Run the validator and the suite**

Run: `python3 -m pytest tools/art/tests -q && python3 tools/art/validate_art.py; echo "validator exit $?"`

Expected: tests PASS; `validator exit 0`. T-ART-03 accepts AD-013 because task 1 added `accepted`.

- [ ] **Step 8: Release the node and commit**

```bash
python3 tools/roadmap/claim.py ch-mesh-inputs --release branch \
  --evidence docs/art/art-pipeline-contract.md docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md tools/art/validate_art.py
git add docs/art docs/superpowers docs/roadmap tools/art
git commit -m "Generated meshes may be inputs, never sources (AD-013)"
```

Then republish `docs/roadmap/tech-tree.html` to the artifact URL in
`docs/roadmap/tech-tree.json` `meta.artifactUrl`, and run
`tools/roadmap/push_roadmap_to_master.sh "ch-mesh-inputs released to branch"`.

---

## What this plan deliberately does not do

- **It makes no art.** No mesh is generated, no prop is authored, no
  subscription is bought.
- **It does not settle `wd-props-2d`.** Whether world props are drawn 2D or
  modelled is a look decision and art contract §1.1 reserves those for the art
  director. The rule here is written to hold either way; see the spec's "The
  open question this does not answer".
- **It does not touch the character.** The body and garments stay script-only
  under §6.

## What happens next, in order

1. **Ollie decides `wd-props-2d`** — drawn 2D props over the 3D-authored
   character, or modelled props. `wd-hero-meshes` and `wd-stage-props` both
   wait on it, and its shape decides theirs.
2. **`fi-blockout-trial`** — one creature end to end through the generated-mesh
   route, scored blind against the rubric. Needs the Meshy subscription and
   `design/style/character.png`, which AD-010 chose on 2026-09-06 but which was
   never copied into place (`design/style/` does not exist; `ch-style-anchor`
   is the node).
3. **`fi-creature-art`** — the twenty-seven blockouts and fifty-four drawings,
   gated on the trial.
4. **`wd-hero-meshes` and `wd-stage-props`** — the world's assets, split by the
   spec's sorting table.
