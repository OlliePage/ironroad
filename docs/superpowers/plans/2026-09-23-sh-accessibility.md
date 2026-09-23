# Plan: accessibility as checked rules (`sh-accessibility`)

*2026-09-23. Spec: `docs/superpowers/specs/2026-09-23-accessibility-design.md`.*

## Goal

The skill grid, Energy, fights and the road each have a spoken equivalent for
every state, never distinguish a state by colour alone, and stop moving under
Reduce Motion, and each of those three things fails a test when it stops being
true.

## Design lines implemented

- Energy design requirements 12 and 13 and its VoiceOver acceptance line.
- VS-07 (`docs/art/visual-standard.md`): static idle and motes, no walk cycle,
  immediate placement, fight pose and text readable, no predicted damage.
- Intent-only combat's accessibility bullets: icon and text remain without
  colour or motion; no incoming number in VoiceOver.

## Files

New, SwiftPM-tested (`Apps/Shared/Orchestration`):
- `AccessibilityCues.swift`: `CueTone`, `CuePattern`, `StateCue`,
  `ColourIndependence`.
- `SkillGridAccessibility.swift`, `EnergyAccessibility.swift`,
  `FightAccessibility.swift`, `WorldMapAccessibility.swift`.

New, app only (`Apps/Shared`):
- `MotionGate.swift`: the `motion` environment value.
- `AccessibilityCueStyle.swift`: `IronroadStyle.colour(for: CueTone)`.

Changed views: `PhoneSkillGridScreen`, `WatchSkillGridScreen` (tile only),
`PhoneEnergyCard`, `PhoneEnergyDetailScreen`, `RecoveryEnergyPresentation`
(colours and headline delegate to the model), `FightStageView`,
`FightYourPlate`, `FightEnemyPlate`, `FightCardView`, `FightLoadoutStrip`,
`FightIntentPanel`, `FightActionRow`, `WorldMapView`, `WorldMapAvatarMarker`,
`WorldMapNodeMarker`, `PhoneShellOverlay`.

Tests: five orchestration suites and `ReduceMotionGateTests`;
`Tests/iOSUITests/IronroadAccessibilityAuditTests.swift`; the avatar value in
`IronroadUISmokeTests` if its assertion changes.

Other: `Dockerfile` test stage copies the scanned app sources so the Linux run
can read them; `Ironroad.xcodeproj` regenerated for the new files.

## Tests (each can fail for a real bug)

- `ColourIndependenceTests`: a pair of states differing only in tone is
  reported; a pair differing in glyph, text or pattern is not; states with the
  same tone are never compared.
- `SkillGridAccessibilityTests`: every tile state (plain, decaying, warned,
  both, maximum level, pet, lowered, raised) has a label and value; per cent,
  not percent; the bar and corner mark pass colour independence; a decaying
  tile draws a glyph the plain tile does not.
- `EnergyAccessibilityTests`: every band, tier and boundary balance
  (0, 29, 30, 59, 60, 79, 80, 100) speaks its balance, band and tier in words
  with no "×" or "·"; the multiplier comes from the calculator; the latest
  change names its source and amount; bands, tiers and changes pass colour
  independence; all strings pass `DisplayCopyPolicy`.
- `FightAccessibilityTests`: plates, cards, seals, splashes and Flee speak
  every state; no spoken intent or plate string contains a digit for the
  enemy's coming move; pips, cost, seals, perk, intent symbol, splash and Flee
  pass colour independence; every string passes `FightSurfaceStyle` (seal and
  Flee lock labels through `violations(lockLabel:)`).
- `WorldMapAccessibilityTests`: every node kind, reached and ahead, has a
  label and passes colour independence; the avatar value names the node, its
  kind, the region and the legs to the boss, and says "Position unavailable"
  off the route.
- `ReduceMotionGateTests`: the synthetic cases above, every covered path
  exists, at least one motion site is found, no violations in the real tree.
- `IronroadAccessibilityAuditTests` (simulator, run once): the audit passes on
  skills, map, Home and the demo fight with the recorded exclusions.

## Assumptions

A1 to A7 as in the spec: hourglass for decaying; dashed seal ring, hollow pip
and struck cost as the new cues; chart kind names on the map; the avatar
position as a value; encounter card and ending not model-routed;
`PhoneShellOverlay` covered by folder; `PhoneRootScreen` left alone.

## Steps

Executed inline rather than by per-task subagents: every task edits the shared
cue types and several share view files, and the Mac can afford one build at a
time.

- [x] Claim; spec; this plan; draft PR.
- [x] `AccessibilityCues` and `ColourIndependenceTests` (red, then green).
- [x] `ReduceMotionGateTests` with the scanner (red on the real tree), then
      `MotionGate` and the covered views through it (green).
- [x] Skill grid model and tests; iPhone and Watch tiles use it.
- [x] Energy model and tests; card, detail and presentation use it.
- [x] Fight model and tests; plates, cards, seals, splashes and Flee use it.
- [x] Merge origin/master; map model and tests; node marker and avatar use it.
- [x] Dockerfile test stage; regenerate the project.
- [x] Targeted suites, full Swift suite, iOS and Watch compile gates.
- [ ] Audit UI test once on the assigned simulator; record exclusions. Held:
      no simulator runs while the internal disk is below 20 GB; the strategist
      runs it later.
- [x] PR ready; report.
