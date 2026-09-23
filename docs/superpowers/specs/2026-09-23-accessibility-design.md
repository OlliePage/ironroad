# Accessibility as checked rules (`sh-accessibility`)

*2026-09-23. Roadmap node `sh-accessibility` (shell, size M).*

## Why

The Energy design says state is "never communicated by colour alone" and that
VoiceOver must convey the resource name, balance, state and latest change
(`docs/product/2026-09-02-energy-and-sleep-recovery.md`, requirements 12 and 13
and the acceptance list). The visual standard's VS-07 asks for static idle,
cape and motes, no walk or camp transitions and immediate destination placement
under Reduce Motion, with the fight's pose, icon and resolved text readable and
no predicted damage in VoiceOver (`docs/art/visual-standard.md`,
`docs/product/2026-09-08-intent-only-combat.md`).

Much of that is already in the code, written by hand view by view: the fight
plates and intent panel have spoken labels, map markers carry a dashed outline
as well as a colour, and the avatar holds frame 0 under Reduce Motion. None of
it is checked. A new tile state, a new fight splash or a new looping animation
can ship without a spoken equivalent, painted in colour alone, or moving under
Reduce Motion, and nothing fails. This node turns the three sentences into
rules that fail a test.

## The rules

**Rule S (spoken equivalent).** Every state of a covered element has a
non-empty VoiceOver label, and a value where the element has a changing
quantity, in UK English. The words come from a presentation model in
`Apps/Shared/Orchestration`, which SwiftPM tests, and not from a string built
inside a view. Fight words pass `FightSurfaceStyle`; everything else passes
`DisplayCopyPolicy`. Fight words never state a predicted number for the
enemy's coming move.

**Rule C (never colour alone).** Every element whose tint changes with its
state is modelled as a set of states, each a `StateCue`: the colour role
(`CueTone`) the view paints, plus what is drawn besides the colour (a glyph,
visible text, or a pattern such as a dashed outline, a hollow pip or a
struck-through number). The check, `ColourIndependence.violations`, removes
the colour: any two states of one element with different tones must still
differ in glyph, text or pattern. The views paint the tone through one
function (`IronroadStyle.colour(for:)`) and draw the model's glyph, text and
pattern, so the model is what the screen shows. Opacity is not counted as a
non-colour cue.

**Rule M (Reduce Motion).** On a covered surface every animation, transition,
animation timeline and avatar clip starts through one shared helper, the
`motion` environment value (`MotionGate`, in `Apps/Shared/MotionGate.swift`).
Under Reduce Motion it returns no animation (or a named reduced one, such as a
cross-fade), an identity content transition, a paused timeline and a held
frame. No covered file reads `\.accessibilityReduceMotion` itself.

## What is covered

| Surface | Files | Elements under rule C | Spoken (rule S) |
|---|---|---|---|
| Skill grid | `Apps/iOS/PhoneSkillGridScreen.swift`, `Apps/watchOS/WatchSkillGridScreen.swift` | tile progress bar (advancing / decaying), corner mark (decay warning / decaying) | tile label and value, iPhone and Watch alike |
| Energy | `Apps/iOS/PhoneEnergyCard.swift`, `Apps/iOS/PhoneEnergyDetailScreen.swift`, `Apps/Shared/RecoveryEnergyPresentation.swift`, `Apps/watchOS/WatchEnergyDetailScreen.swift`, `Apps/watchOS/WatchResourceIsland.swift` | band, XP tier, ledger change | card, balance panel, ledger row, spoken XP tier |
| Fights | `Apps/iOS/Fight/` (every file) | stamina pip, card cost, prayer seal, Protect Item seal, intent symbol, hit splash, Flee | your plate, enemy plate, card, seal, splash, Flee |
| Road | `Apps/iOS/WorldMap/` and `Apps/Shared/Avatar/` (every file) | map node (reached / ahead) | node label, avatar position |

Rule M scans every covered file; a new file added to a covered folder is
scanned without anyone remembering to list it.

## How each rule is checked

1. **Rule S and rule C: SwiftPM tests** in `IronroadAppOrchestrationTests`
   (`SkillGridAccessibilityTests`, `EnergyAccessibilityTests`,
   `FightAccessibilityTests`, `WorldMapAccessibilityTests`,
   `ColourIndependenceTests`). Each test enumerates every state of its element
   (all four Energy bands and tiers, every Energy boundary balance, every map
   node kind reached and ahead, every prayer seal state, and so on), asserts a
   non-empty spoken string for each, runs the copy policy over every string,
   and asserts `ColourIndependence.violations` is empty. `ColourIndependenceTests`
   proves the check itself by feeding it a colour-only pair and expecting it to
   be caught.
2. **Rule M: a source check** (`ReduceMotionGateTests`, same target). It reads
   the covered Swift files, strips comments and string literals, finds every
   motion call (`.animation(`, `withAnimation(`, `.transition(`,
   `.contentTransition(`, `TimelineView(`, `.phaseAnimator(`,
   `.keyframeAnimator(`, `PhaseAnimator(`, `KeyframeAnimator(`,
   `.symbolEffect(`, `animator.play(`), and requires the call's own arguments to
   go through `motion.`. Three things pass without it, because none of them
   moves anything: `.animation(nil, …)`, `.transition(.opacity)` and
   `.contentTransition(.identity)`. A line may opt out with a
   `// motion-exempt: <reason>` comment, which the test prints so it is seen in
   review. The test also fails if a covered file reads
   `Environment(\.accessibilityReduceMotion)`, if a covered path goes missing,
   or if the scan finds no motion sites at all (a scanner that sees nothing
   proves nothing). It is proved by synthetic sources: an ungated
   `.animation(.easeOut, value: x)` must be reported, a gated one and a
   commented-out one must not.

   *Why a source check.* It is the cheapest mechanism that fails in the gate
   every builder already runs (`./scripts/test.sh`), in milliseconds, with no
   simulator and no new tool. A runtime check would need a simulator per
   screen and could only sample the states a UI test reaches; a linter rule
   would add a tool nobody here runs. Its limit is that it checks the call,
   not the timing: an animation hidden behind a helper function outside the
   covered files is not seen, which is why the helper itself is one file and
   the covered set is whole folders.
3. **One XCUITest** (`IronroadAccessibilityAuditTests`) runs
   `performAccessibilityAudit()` over the demo screens reachable with the
   existing DEBUG launch arguments: the skill grid (`--ironroad-demo-skills`),
   the map (`--ironroad-demo-world`), Home with the Energy card, and the demo
   fight (`--ironroad-demo-fight`). Issue types excluded deliberately are
   listed in the test with a reason each, and in the PR.

## Visible changes the rules require

The rules found four places where state was colour alone. Each fix is the
smallest visible cue that follows an existing convention on the screen.

- **Stamina pips** in your fight plate: spent pips are drawn hollow (an
  outline) instead of a dull filled dot.
- **Card cost** when you cannot afford the card: the number is struck through
  as well as turning red.
- **Prayer seals**: an unlit seal's ring is dashed, a lit one solid, the same
  convention the map uses for ground ahead and ground reached.
- **Decaying skill tile**: an hourglass at the corner beside the red bar. The
  live grid does not show decay yet (the server does not send it), so today
  this appears only in previews.

## Spoken text

- Skill tile: "Chest, level 62" and a value "58 per cent to next level" (or
  "maximum level"), then "decaying in 2 days", "pet obtained" and the decay
  warning where they apply. A fight-drained or boosted level reads "Chest,
  level 55, lowered from 62" or "raised from 62". The Watch tile says the
  same words, where it previously said "percent" and "Mastered". The
  percentage is rounded: the check found that truncating 0.58 × 100 said 57.
- Energy: "Energy, 88 of 100, Energized. Next activity: full XP." with the
  latest change after it. The XP tier is spoken as words ("Fresh legs: 1.1
  times XP."), not as the badge's "FRESH LEGS · 1.10× XP", with the multiplier
  read from `RecoveryEnergyXPCalculator`. A ledger row reads "Sleep recovery.
  Restored 27 Energy, 61 to 88."
- Fight: plates and cards keep their current words, now built in the model.
  A splash reads "9 damage, critical, super effective", "Miss" or
  "Blocked 4, 2 damage".
- Road: a node reads "Den, reached" or "Landmark, ahead", using the chart's
  kind names (`WorldMapNode.Kind.chartTitle`). The avatar keeps the label
  "You are here" and gains a value: "The Hearth, campfire, in The Lowlands.
  The boss is 9 legs ahead."

## Assumptions

- **[ASSUMPTION] A1.** The hourglass marks a decaying tile, the down arrow a
  decay warning, until `decay-warning-ux` (PR #127) designs decay on the grid.
- **[ASSUMPTION] A2.** Dashed rings for unlit prayer seals, hollow pips for
  spent Stamina and a struck-through cost for an unaffordable card are the
  non-colour cues. Each is one constant in the view and can be changed without
  touching the rule.
- **[ASSUMPTION] A3.** Map nodes use the parchment chart's kind names, so the
  event node reads "Landmark" and the gather node "Gathering place" on both
  maps.
- **[ASSUMPTION] A4.** The avatar's position is a VoiceOver value on the
  existing "You are here" label rather than a new label, so the map's UI tests
  keep their meaning.
- **[ASSUMPTION] A5.** The encounter card (`FightEncounterCard`, being changed
  by PR #150) and the fight ending (`FightEndingView`) already say every
  coloured state in words; they are scanned by rule M as part of the fight
  folder but not routed through rule C's model in this node.
- **[ASSUMPTION] A6.** The shell overlay (`PhoneShellOverlay`, in the map
  folder) is covered by rule M because it lives in a covered folder; its
  Reduce Motion cross-fade is kept as the named reduced animation.
- **[ASSUMPTION] A7.** `PhoneRootScreen` still hands the system flag to
  `AvatarDirector`, which drops the walk cycle and camp transitions under
  Reduce Motion; it is the shell host, not a covered surface, and several open
  PRs are editing it.

## Energy copy: "workout" reworded (Ollie, 2026-09-24)

`DisplayCopyPolicy` bans "workout" in every context, and the Energy screen's
own copy used it ("NEXT WORKOUT · FULL XP", "Completed workouts spend
Energy"). Nothing checked it, because the copy was never registered. Ollie's
decision was to reword it rather than exempt the screen. The fixed words now
live in `EnergyCopy` (Orchestration), registered under the `energyCopy`
context and checked at the strict instruction tier. The badge reads "NEXT
ACTIVITY · FULL XP", the card's empty corner "REST RESTORES / ACTIVITY SPENDS",
and the explanation "Completed activities spend Energy … Energy never blocks
an activity." To stop a sentence typed straight into a view bringing the word
back, `EnergyCopyTests` also scans every string literal in the Energy card,
detail screen and Watch detail, outside comments and `#if DEBUG` blocks.

- **[ASSUMPTION] A8.** "Activity" rather than Ollie's example "session",
  because "session" is in the same banned list.
- The workout-history headlines in `RecoveryEnergyPresentation.swift`
  ("WORKOUT XP PROCESSING", "Your workout is being processed.") belong to the
  workout outcome, not the Energy screen, and are left for their own screen's
  owner. So are workout titles, which are the player's own data.

## Out of scope

Dynamic Type layouts beyond what already exists, the Watch complications,
Settings, the inventory and bag, the workout outcome and level-up screens, and
the 3D renderer's own motion (`wd-scene-motion`).
