# Intent-only enemy telegraphs: implementation plan

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.
> Roadmap node `fi-telegraph`, branch `claude/fi-telegraph`.

**Goal.** Before an enemy acts, the fight screen always shows that it is winding
up and what kind of attack is coming (an icon and a plain label, readable
without colour or motion and spoken by VoiceOver), at every reveal state. The
move's name and gloss appear only once the compendium has taught them. No
predicted damage, range or incoming-HP figure appears anywhere in the intent
panel, on screen or in accessibility text.

**Binding design.** `docs/product/2026-09-08-intent-only-combat.md`, "Before an
enemy acts" and the `fi-telegraph` acceptance bullet (AD-028). It amends
decision 36's numeric telegraph. The lines this node implements:

1. Show the wound-up pose and an always-readable attack-kind icon and
   accessible label.
2. Show a move name or gloss only when the compendium reveal rules allow it.
3. No predicted damage, numeric range, precomputed roll or incoming-HP preview,
   including in VoiceOver labels.
4. Intent stays visible while the player chooses; no timing challenge.
5. Icon and text remain readable without colour or motion
   (`docs/art/visual-standard.md` VS-07).

**Already true on master (verified).** The panel shows no numbers today. Damage
splashes are built only from resolved `attacked` events
(`Apps/iOS/Fight/FightStageView.swift`). Name and gloss unlock at
`killedRepeatedly`. An unknown move shows only "?".

## Design

**Attack kind.** `FightSession.AttackKind` is `heavy` or `strike`. Heavy is the
species' heaviest move, by the same rule the engine uses to schedule it
(`heaviestEvery`). That rule moves from a private property of `FightState` to a
public `Species.heaviestMoveIndex`, so the fight and the panel cannot disagree.
Every species' heaviest move is also the one with the tell. `FightCopy.gloss`
reads the kind too, so "Big damage, unless blocked." and the heavy icon always
coincide.

**Intent panel.** `IntentPanel.unknown` and `.revealed` gain the kind. A new
`FightCopy.intentText(for:)` builds everything the panel shows (header, kind
symbol, kind label, name or "?", gloss, tell) and its VoiceOver label in the
orchestration target. The SwiftUI view only lays it out. This puts every
string the panel can show under SwiftPM tests.

**Wind-up pose.** `FightSession.enemyPose` is `windUp(kind)` while an intent is
pending, `staggered` while the enemy reels, and `idle` once the fight is over.
The stage applies a placeholder transform from `FightSession.StagePose`
(lean back and scale, anchored at the feet, stronger for heavy) to the
existing art, until
`fi-creature-art` supplies registered wind-up drawings. Under Reduce Motion the
pose is held still and only the transition animation is removed, because VS-07
requires the pose to stay readable.

## Files

- Modify `Sources/IronroadCore/Species.swift` (`heaviestMoveIndex`) and
  `Sources/IronroadCore/FightState.swift` (use it).
- Modify `Apps/Shared/Orchestration/FightSession.swift` (`AttackKind`, kinds on
  `IntentPanel`, `enemyPose`, `StagePose`).
- Modify `Apps/Shared/Orchestration/FightCopy.swift` (`attackKindLabel`,
  `intentText(for:)`, gloss by kind, registry samples).
- Modify `Apps/iOS/Fight/FightIntentPanel.swift` and
  `Apps/iOS/Fight/FightStageView.swift` (render from the model).
- Tests: `Tests/IronroadCoreTests/FightStateTests.swift`,
  `Tests/IronroadAppOrchestrationTests/FightSessionTests.swift`,
  `Tests/IronroadAppOrchestrationTests/FightCopyTests.swift`,
  `Tests/iOSUITests/IronroadUISmokeTests.swift`.

## Tests (each able to fail for a real bug)

- Engine: on every `heaviestEvery` turn, the chosen intent is
  `Species.heaviestMoveIndex`.
- Kind: for every species, the heaviest move is `heavy`, the other is `strike`,
  and the heavy move is the one with the tell.
- Reveal: for every species, move and reveal state, the panel's name and gloss
  appear only at `killedRepeatedly`, and the kind at every state.
- No numbers: for every species, every move, every reveal state and staggered,
  no visible string and no accessibility label contains a digit. First seen
  failing by leaking the move's Max Hit into the label.
- Pose: wind-up with the pending move's kind, staggered while reeling, idle
  after the ending.
- Copy: every intent string passes `FightSurfaceStyle` and the display-copy
  registry.
- UI smoke (simulator): in the demo fight, the intent panel's VoiceOver label
  names the kind and contains no digit.

## Assumptions

- `[ASSUMPTION]` Two kinds only, heavy and strike. Under rules v2 enemies only
  attack (no guard or buff moves), and every species has one heavier move.
- `[ASSUMPTION]` The wind-up is a placeholder transform on existing art, marked
  as such in code, until `fi-creature-art`.
- `[ASSUMPTION]` Move names stay listed in the compendium from `encountered`,
  while the intent panel names the pending move only at `killedRepeatedly`.
  The design gates the pre-strike identity ("HAMMERFALL is a learned name, not
  an early reveal"). After every resolved strike, the fight's own log line
  already names the move at any reveal state ("Hammerfall hits you for 20."),
  so the names themselves are not secret. Nothing is changed in the
  compendium.
- `[ASSUMPTION]` Labels "Heavy attack" and "Strike"; SF Symbols `burst.fill`
  and `bolt.fill`.

## Steps

- [x] 1. Plan, draft PR.
- [x] 2. Failing engine test for `Species.heaviestMoveIndex`; move the rule.
- [x] 3. Failing session tests (kinds, reveal, pose); implement.
- [x] 4. Failing copy tests (intent text, no digits, vocabulary); implement;
      prove the no-digit test by leaking a number.
- [x] 5. Views render from the model; placeholder pose on the stage.
- [x] 6. UI smoke assertion; full Swift suite; iOS and Watch builds; the smoke
      test on simulator 45E3995C.
- [ ] 7. PR ready for review; claim stays active.
