# Pixel Traveller Proof Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One comparison sheet proving that a 3D traveller with per-muscle growth controls, rendered in the approved pixel style, can stand beside the approved ladder at widget size.

**Architecture:** Headless Blender scripts under `tools/character/pixel/` build the proof body from the PR #52 authored body and accepted v4 leg muscles, add a biceps control, a loincloth and the Ironbound Barbell, render through a toon-band and ink-outline setup at native pixel height, and a stdlib/Pillow script quantises and assembles the comparison sheet. A pure Python function maps skill level to control weight and is unit-tested.

**Tech Stack:** Blender 5.2 LTS (`/Applications/Blender.app/Contents/MacOS/Blender -b --python <script> -- <args>`), Python 3.11 with numpy and Pillow, pytest.

**Spec:** `docs/superpowers/specs/2026-10-04-pixel-traveller-proof-design.md`

## Global Constraints

- Work only in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-pixel-traveller-proof` on branch `claude/ch-pixel-traveller-proof`; start every shell command with `cd` into it. Never touch `/Users/olliepage/Developer/ironroad`.
- Scratch and large intermediates: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-pixel-traveller-proof/`. Only scripts, small source meshes and the final review images are committed.
- The approved target is `design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`; the level-1 anchor is `50-base-level1-loincloth.png` in the same folder.
- He wears only the loincloth and the Ironbound Barbell (`design/items/ironbound-barbell-source.png`). No armour, tunic, bracers, boots or hammer.
- Level to weight: `stage = 1 + floor((level − 1) × 20 / 99)` clamped to 1…20, `weight = (stage − 1) / 19`.
- No app code changes. No accessibility work of any kind (Ollie, 4 Oct).
- Read `tools/character/README.md` and `docs/art/handover.md` (Setup) before running Blender; follow the repository's existing script conventions (`# out:` headers for Blender scripts, T-ART-02).
- Bring PR #52 files across with `git checkout origin/codex/avatar-body-source -- <paths>` for exactly the files needed; record which in the README.
- One commit per task; local Milo Garth identity; no co-author trailer. Do not run `tools/roadmap/claim.py`. Do not push.
- Run `python3 tools/art/validate_art.py` before each commit that adds images.

## Review Focus

1. **The level-1 render must be visibly weedier than the level-40 one at widget size**, not just at full size.
2. **Growing the biceps must not change the legs, chest or height**, and growing the legs must not change the arms.
3. **The outline and bands must stay crisp after quantisation** (no blur, no anti-aliased fringe).
4. **The barbell is held in the hand**, plates down, not floating or intersecting the leg.
5. **Re-running the scripts gives byte-identical images** (fixed seeds, fixed camera), so later comparisons mean something.

---

### Task 1: Level-to-weight mapping

**Files:** Create `tools/character/pixel/levels.py`, `tools/character/pixel/tests/test_levels.py`.

- [ ] **Step 1: Failing tests**

```python
from tools.character.pixel.levels import stage, weight

def test_bounds():
    assert stage(1) == 1 and weight(1) == 0.0
    assert stage(99) == 20 and weight(99) == 1.0

def test_level_40_is_stage_8():
    assert stage(40) == 8

def test_monotonic_and_twenty_stages():
    stages = [stage(level) for level in range(1, 100)]
    assert stages == sorted(stages) and set(stages) == set(range(1, 21))

def test_out_of_range_clamps():
    assert stage(0) == 1 and stage(120) == 20
```

- [ ] **Step 2:** Run `python3 -m pytest tools/character/pixel/tests/test_levels.py -q`; expect failure.
- [ ] **Step 3:** Implement `stage(level) = min(20, max(1, 1 + ((level − 1) * 20) // 99))` and `weight(level) = (stage(level) − 1) / 19`. If the existing package layout needs a different import path, follow it.
- [ ] **Step 4:** Run; expect pass. Commit "Add the proof's level-to-weight mapping".

### Task 2: Proof body with leg and biceps controls, loincloth and barbell

**Files:** Create `tools/character/pixel/build_proof_body.py` (Blender), bring across the PR #52 body source and v4 leg sculpt, write `assets/character/pixel/proof_body.glb` (or the repo's equivalent location).

- [ ] **Step 1:** Read PR #52's `tools/character/blender/body.py`, `lower_muscle_sculpt_v4.py` and `design/authoring/2026-09-09-rounded-muscles-v4/approval.md`; bring the body source and v4 muscle mesh across.
- [ ] **Step 2:** Build the proof body: the authored body with the four `artist_leg_*` keys; a new `proof_biceps` key on both upper arms, rounded like the v4 legs, amplitude chosen so weight 1.0 matches the approved ladder's level-99 arms relative to the level-1 arm; a `proof_weedy` key if the base is fuller than the level-1 anchor (applied at full weight when every muscle is at level 1, fading to zero as the mean muscle weight reaches 0.25).
- [ ] **Step 3:** Add a bald head with a short dark beard region and the approved skin tone; the loincloth; the Ironbound Barbell parented to the right hand, plates down.
- [ ] **Step 4:** Verify headless that setting `proof_biceps` to 1.0 moves no vertex outside the upper arms (max displacement < 0.5 mm elsewhere) and each leg key moves none outside the legs; print the measurements. Commit "Build the proof body with independent leg and biceps controls".

### Task 3: Pixel render

**Files:** Create `tools/character/pixel/render_pixel.py` (Blender) and `tools/character/pixel/quantise.py` (Pillow).

- [ ] **Step 1:** Render orthographic front views with three or four hard light bands (shader-to-RGB through a constant colour ramp, or the repo's existing approach if one exists) and a dark warm-brown outline (inverted-hull or Freestyle), transparent background, at the figure height the large widget's portrait panel shows (measure: the portrait panel is about 36 % of the large widget's width; render the figure about 150 px tall, and also at 64 px).
- [ ] **Step 2:** `quantise.py` maps each render to a palette of at most 16 colours sampled from `51-ladder-v3.png`, with no dithering and nearest-neighbour enlargement ×4 for viewing.
- [ ] **Step 3:** Render twice and confirm byte-identical outputs. Commit "Render the proof traveller in the pixel style".

### Task 4: Comparison sheet and report

**Files:** Create `tools/character/pixel/compare_sheet.py`; outputs to `design/reviews/2026-10-04-pixel-traveller-proof/` (`comparison.png`, `comparison-widget-size.png`, `README.md`).

- [ ] **Step 1:** Render the five cases from the spec (all level 1; biceps 99 only; legs 99 only; biceps 40, legs 20; every control at 99) and place them beside crops of the approved ladder's level 1 and level 99 at the same height, labelled.
- [ ] **Step 2:** A second sheet at widget size (about 150 px figures) and at 64 px.
- [ ] **Step 3:** `README.md`: what matches the approved look, what does not, measured isolation results from Task 2, and an estimate for the full build (remaining five upper muscles, all ten on 20 stages, six widget poses from clips, sleeping clip, face likeness, bake into widget and Watch).
- [ ] **Step 4:** `python3 tools/art/validate_art.py`; commit "Add the pixel traveller proof comparison".
