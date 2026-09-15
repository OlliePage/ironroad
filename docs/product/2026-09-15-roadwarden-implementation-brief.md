# Implement the Ironroad Roadwarden Random Event

Implement the Roadwarden Random Event in the existing Ironroad iOS app, using the attached Ironroad Random Events art pack as the visual and interaction reference. Deliver a working native experience from ordinary app use through visitor arrival, automatic challenge verification, reward reveal and return to the app. Finish with a verified pull request, a recording of the implemented flow and a clear account of any remaining dependencies.

## Read the supplied material first

Unpack `Ironroad-Random-Events-Art-Pack.zip` and inspect:

- `Ironroad-Roadwarden-Overview.png` for the whole experience.
- `Ironroad-Roadwarden-Vertical-Slice.pdf` and `screen-sequence.json` for the sixteen screen references and motion notes.
- `Ironroad-Visual-System.pdf` or its Markdown equivalent for the visual system and six visitor examples.
- `art/`, `asset-manifest.json` and `generation-prompts.json` for artwork, actual dimensions, reference relationships and known preparation work.
- `player-copy.json` for the screen copy.
- `Ironroad-Roadwarden-Animatic.mp4` for sequence and reading rhythm. This is a held-keyframe animatic; implement the actual entrances, transitions and object motion described in the guide.

Then inspect the current repository, its AGENTS.md, current default branch, PR #93 and relevant follow-up work. Locate the actual Random Events rules, persistence, Health-derived judging, inventory, navigation and animation infrastructure. Check what already exists before designing replacements. The original relevant paths include `Sources/IronroadCore/RandomEvents.swift`, its tests, `Apps/Shared/IronroadStyle.swift`, and `docs/product/2026-09-14-random-events.md`; paths and PR state may have changed.

Treat the current product rules as the authority for eligibility, targets, lamp grades, timing and reward ownership. Treat the art pack as the visual reference. Resolve routine differences from inspected source and document them. Flag substantive product conflicts instead of silently choosing a different experience.

## Implementation scope

Bring Roadwarden to production quality first. Build reusable encounter, notice-board and reward components so the other five visitors can supply their own artwork, copy, accent colours and entrance choreography. Do not make completion depend on producing all six visitors' final art. Preserve the existing watchOS contracts; this delivery's screen reference is the phone experience.

Integrate into the existing app structure and design tokens. The supplied screen compositions illustrate layout; retain working native navigation, safe areas, accessibility and inventory behaviour. The source-backed reward is **Roadwarden's Boots**. Lamp grades are **Lesser, Standard, Greater and Radiant**. The example uses a Greater lamp; it does not establish a fixed grade for every Roadwarden visit. Willow is a tree visitor in the supplied source-backed direction.

## Required experience

1. **Ordinary app state:** preserve the current destination and navigation context.
2. **Visitor interruption:** signal the automatic arrival and present the cutscene at a safe point, without interrupting an important input or system permission flow.
3. **Arrival cutscene:** the dawn road expands around the Roadwarden; use a readable entrance, staff plant and restrained cloak follow-through. Keep Skip available.
4. **Challenge reveal:** show the visitor, skill, concrete target, guaranteed lamp, possible cosmetic and remaining visit time. The event is already live. Continue moves onward; there is no Accept or Decline requirement.
5. **Live Quests notice board:** keep the visitor portrait and environment above a pinned parchment notice. Show the target, read-only completion indicator, best attempt, progress, rewards and remaining time. Clue scrolls continue to belong in the Bag.
6. **Progress update:** update from eligible evidence automatically. Animate the number and bar briefly, then leave the board static.
7. **Verification pending and verified completion:** distinguish an observed result from accepted proof. Pending proof may show “Checking progress”; only accepted completion checks the indicator and shows “Challenge verified”.
8. **COMPLETE stamp:** transform the same notice with a weighty green-black ink stamp. Keep a separate accessible completion status.
9. **Casket opening:** present the closed casket, hold for “Open casket”, then animate its lid and a contained amber glow.
10. **Lamp reward:** reveal the guaranteed lamp first, with its exact grade and a durable inventory outcome.
11. **Rare cosmetic reveal:** show Roadwarden's Boots in a separate second beat only when the eligible cosmetic was awarded. Otherwise continue directly to farewell. Handle already-owned cosmetics accurately.
12. **Visitor farewell:** use a brief gesture and the same dawn road. The supplied farewell includes a deliberate transfer of the staff to the left hand before the right-hand wave.
13. **Return to app:** restore the previous destination, position and focus. Earned items remain available in the Bag.

Also implement the quiet Quests board between visits and silent expiry without a failure panel, penalty or punitive notification.

## Rules and persistence are essential

For the reference fixture, the target is **Cover 8 km in one outing**. The 5.2 km, 7.1 km and 8.4 km observations are three distinct outings over elapsed days. Never sum them to satisfy a one-outing target. Show the actual 8.4 km result while capping the progress bar at 100%. Production targets and remaining time must come from the authoritative event record and current rules.

No player control may tick a challenge complete or manufacture evidence. Use the real supported judging path. Preserve on-device handling of raw Health data. If the required path is absent, identify and implement the smallest scoped prerequisite; until that path works, keep Roadwarden unavailable for live arrival through the existing capability gate. Internal previews and tests may use deterministic fixtures that are inaccessible as player controls.

Keep proof acceptance, reward entitlement and reveal progress separate. Persist stable event, completion and reward transaction identities. Grant each reward once. Opening the casket, skipping, replaying, reopening the app or receiving duplicate evidence must neither reroll contents nor grant another item. Do not consume a lamp merely by revealing it.

Handle closure or interruption at every stage. A reward already granted must remain recoverable even if its animation never finished. Show “Added to your bag” only when the inventory state supports that claim. Determine completion-versus-expiry race handling from the authoritative rules and clock. Keep arrival rate, cooldown, target ladders, stretch pitch, expiry and cosmetic probability in the rules layer rather than the views.

## Visual fidelity and asset preparation

Match the Roadwarden anchor: square weathered face, short grey beard, olive cloak, rust scarf, ochre tunic, leather backpack, ash staff and worn boots. Preserve the charcoal shell, warm parchment, brown ink edges, bronze fittings and hand-painted material treatment. Keep text and controls native and separate from artwork.

Prepare the supplied images for actual motion. Clean the character's baked light fringe, separate the necessary arm and cloak layers, paint through the environment layers, and register the casket base before separating its lid. Keep original PNGs unchanged; record new derivatives, dimensions, profiles, pivots and references in the asset manifest. Do not claim a flattened image is a layered master or an upscaled image contains additional source detail.

Keep the visitor's face visible in all notice-board crops. Use large readable forms and restrained texture. Preserve the same light direction, horizon, costume details and item silhouettes across states. Follow the existing rendering pipeline and performance budget. Use a rights-cleared production typeface; the art pack includes no font files.

## Motion and accessibility

Use the guide's timings as starting points: approximately 4–7 seconds for arrival, 450 ms parchment reveal, 500 ms progress update, 400 ms stamp impact, 700 ms casket opening and 650 ms lamp rise. Provide stable reading holds. The rare item receives its own brief pause and reveal.

Use separated scene layers for restrained parallax while UI remains stationary. Keep particles sparse and local to the visitor or casket. Honour Reduce Motion with short dissolves and stable poses, preserve all information without sound or haptics, and pause decorative motion when inactive. Skip changes presentation only.

Support Dynamic Type, VoiceOver, readable contrast, safe areas, narrow phone widths and at least 44-point interaction targets. Do not make the challenge text fit by shrinking it below a readable size. Test long localised strings and ensure the action remains reachable when content grows.

## Non-negotiable player language

Player-facing strings must never contain the whole words **set, sets, rep, reps, session, workout, training, daily, weekly**, or named exercises. This applies to visible copy, notifications, accessibility labels, error messages and dynamic strings. Use suitable terms such as outing, sitting, effort, hold, minutes, km and kg. Apply a case-insensitive whole-word scan and a separate named-exercise check; substring matching would incorrectly flag words such as Settings.

## Acceptance evidence and handoff

Use an isolated worktree and follow the repository's branch and PR rules. Implement and verify the feature rather than stopping at a plan. Run focused local checks and required CI gates. Test:

- All thirteen experience beats and the three additional reference states.
- Best-outing semantics, post-arrival eligibility and pending proof.
- Standard reward, rare reward and already-owned cosmetic branches.
- Duplicate evidence, repeated taps and closure before and after reward grant.
- Skip, background/resume, offline or unavailable verification and silent expiry.
- Reduced motion, large text, VoiceOver, safe areas and small-screen rendering.
- Vocabulary restrictions and inventory consistency across relaunch.

Compare implementation captures directly with the supplied screen references. Include a short recording of the real native flow, the PR link, checks and results, prepared asset inventory and any remaining capability gates. Distinguish simulator evidence from real-device evidence, and presentation fixtures from real verified completion. Leave the PR open for review unless separately authorised to merge.
