# One celebration for every reward, and a welcome back

**Date:** 2026-10-03. **Status:** choices made by Ollie on 3–4 October (see "Ollie's choices"
below; current AD-043, historically AD-041); phase 1 (haptics) merged in PR #284.
The 15 October foundations slice covers the global Sound preference and companion propagation, pure event
classification and dormant return eligibility, and terminal pet-win evidence. Visual integration, native
presentation qualification and character-dependent scenes remain open. Welcome artwork stays deferred.
**Commissioned:** Ollie, 3 October 2026: "Get working on concept art for the one celebration
system for every reward, with three sizes and a proper welcome back after time off … By all means
have the big moments fill small fixes and give the haptics and whatnot."
**Roadmap:** `nt-celebrations` (Outcomes). **Plan (phase 1):**
`docs/superpowers/plans/2026-10-03-celebration-haptics.md`.
**Concepts:** `design/concepts/celebrations/2026-10-03/` (eleven frames and two review sheets, each
with its exact prompt).

## What exists today

Rewards reach the player in seven different ways, and only two of them have any feel:

| Moment | Today | Haptic | Sound |
|---|---|---|---|
| Diary tick, tier, whole diary | Full-screen pixel fireworks, escalating in four intensities, reward chest | Core Haptics patterns | optional, off by default |
| Kinetics forge | Hammer strikes on the workout result | per strike | none |
| Level-up (phone) | Parchment banner, one skill at a time | none | none |
| Level-up (Watch) | Black card with gold rays | `.notification` | none |
| Casket / sealed drop | Painted casket on a plain black screen, system-font Continue | none | none |
| Equipment found, equipping | Item art fades in / silent server change | none | none |
| Lamp rub | A sentence: "Chest gained N XP and reached level L." | none | none |
| Fight win or loss | Text card, CONTINUE (not reachable in release builds) | none | none |
| Roadwarden casket | Painted casket, lid opens, lamp rises | none | none |
| Pet won | Nothing at all; the server rolls it and drops the news | none | none |
| Level 99 | An ordinary level-up banner | none | none |
| Return after time away | Nothing | none | none |

The diary celebration (live since 28 September) is the model: a pure plan, one timeline driving the
view, fireworks and haptics, a Core Haptics player with a fallback. Phase 1 generalises its haptic half; phase 2 generalises the rest.

## Rules Ollie has already set

- Level-ups stay as banners. On 14 September he removed the black paged level-up dialog ("terrible")
  and the diary spec repeats it: a banner waits until any celebration closes.
- Never count levels ("46 levels gained!" was rejected as noise).
- The return "costs nothing and says nothing"; the pet is on its feet first; the character is
  "patient, never reproachful" and never looks at camera (journey design, 3 September).
- Celebration sound is opt-in and off by default.
- Pacing: slow enough to take in (diary, 28 September: "It's very fast. Everything happens all at
  once").

## The three sizes

| Size | Moments | Look (concept) | Haptic | Sound (when on) |
|---|---|---|---|---|
| Small | XP arriving, equipping, a common drop, a Lesser or Standard lamp rubbed | A slim stone toast under the top rail, gold sparks, gone in about two seconds (`01-small-toast`) | one light tap (0.4 intensity, 0.6 sharpness) | none |
| Medium | Level-up, casket opened, diary tier, equipment found, fight won, Greater lamp | Level-up: the existing parchment banner gains a gold ring that fills and short pixel rays (`02b`, recommended over the dialog in `02`). Casket: the approved painted casket inside the stone-and-bronze frame, items rising in an arc, TAKE ALL (`03`) | rising pair: 0.6 then 0.9, 120 ms apart | one cue |
| Large | Level 99, a pet won, a Radiant lamp, a whole diary, the return after time away | Full screen, the traveller on a stone stage with the pet, pixel fireworks, a bronze banner (`04`); the return is its own sequence below | five rising taps (0.3 → 0.8), a strong hit (1.0), then a 1.4 s fading rumble | one cue |

The Watch gets the medium plate at Watch size (`08`) and maps the sizes onto its three system
haptics: small `.click`, medium `.success`, large `.notification` then `.click` 180 ms later (the
same pairing the diary already uses for a whole diary).

## The welcome back

**When.** The first workout to arrive after seven or more days with none. Seven days is where the
camp design takes the pack off and where the designed comeback bonus starts, so the moment and the
bonus agree. A dormant pure model compares the new workout's start
against an explicitly authoritative latest earlier workout's end. The bounded recent-workout list cannot
prove that predecessor. No live trigger or presentation is wired until the real game opens and a
complete-history source and account-scoped once-only presentation ledger are qualified.

**What.** A wordless three-frame sequence in the world well, where the gate is, played once after
the workout result closes, at the same safe moment the diary celebration waits for:

1. while away: embers, the bedroll out, the traveller asleep, the pet curled up (`05`);
2. the return: the fire flares, the pet is up first with its tail high, the traveller throws off
   the blanket and reaches for the pack (`06b`);
3. back on the road: the fire kicked out, a curl of smoke, the pack on, the pet trotting ahead
   (`07b`).

It carries the large haptic and nothing else: no number, no "Welcome back", no bonus figure. The
versions with words (`06`, `07`) are there for comparison only.

## Ollie's choices (3–4 October 2026, AD-043)

1. **Level-up: the upgraded banner (`02b`).** The framed plate (`02`) is out; Ollie also flagged its
   stray gold ring ("Medium plate alternative has a random golden ring").
2. **The return: wordless (`05`, `06b`, `07b`).** The worded versions (`06`, `07`) are out. This
   seven-day camp sequence stays separate from the Settings pause curtain: "i will keep the
   distinction and keep the art that shows when a workout hasnt happened in seven or more days".
3. **The pet at level 99 is the pet the player has equipped at that moment.** "There are many pets."
   The concept's bulldog pup is a placeholder.
4. **The gate stays for now.** "gate is staying for now, but we build the "while you're away" to
   show when the real game kicks off." The live Skills widget instead gets away art of the traveller
   sitting, sleeping and so on during an unannounced gap; the six widget away poses are approved
   (AD-042).
5. **Sound: one switch for the whole app.** "Celebration sound is equal to whether the overall sound
   setting on the app is on or off," confirmed on 4 October: "it should just fold into the "sound
   on/off" for the app". The only sound switch today is Settings → "Celebration sounds" (stored as
   `diaryCelebrationSoundsEnabled`, off by default). Phase 2 renames it "Sound", keeps the same
   stored value so each player's current choice carries over, keeps it off by default, and makes
   every sound the app plays read it: every celebration size, the diary fireworks, and any later
   sound. The Watch's sounds follow the same switch.
6. **One character everywhere (AD-042).** The camp traveller is the approved character. His body
   follows each lifting skill at the account's real levels, and he wears only equipped kit (today a
   loincloth and the Ironbound Barbell). The concept frames break this: the level-99 stage (`04`)
   shows a fully muscled traveller in a cape and boots, and the camp frames (`05`, `06b`, `07b`) show
   boots and a full pack. Both are redrawn to AD-042 before phase 2 builds them.

## Phases

**Phase 1, now, no art needed.** A shared `CelebrationSize` with one haptic pattern per size,
built on the diary's beat type and player; the Watch mapping; haptics wired to every existing
moment in the table above; the "Celebration sounds" switch extended to cover them. Plan:
`docs/superpowers/plans/2026-10-03-celebration-haptics.md`.

**Phase 2 foundations, 15 October.** The single app-wide Sound switch (choice 5), additive companion
preference transfer, pure reward intensity identities, conservative dormant return eligibility, and
terminal accepted pet-win evidence can progress without new artwork. The complete receipt and source
boundaries are recorded in `docs/operations/2026-10-15-celebration-foundations.md`.

**Phase 2 presentation, still open.** The toast; the upgraded banner;
the casket inside the frame; the large stage with the equipped pet; the wordless welcome-back
sequence and its trigger (built now, shown when the real game opens, per choice 4); the pet's large moment; and level-99 detection from `levelAfter == 99`. Character scenes wait for
AD-042-compliant real-level/equipped-kit art. On 15 October Ollie approved the 01 small-toast direction with current assets and real earned values, the 03 framed-casket layout with the approved casket and actual awarded items, and the 08 Watch plate direction. These approvals do not adopt generated lettering or invented example rewards.
The wordless return remains behind the locked real-game gate. No artwork or game activation is
approved by merging dormant foundations.

## Independent Phone presenters, 16 October 2026

The `nt-phone-toast-casket` branch implements the approved 01/03 Phone slice independently of the unqualified Watch plate. Confirmed Barbell/bag equipment changes and exact Lesser/Standard lamp XP after the authoritative ritual result produce ephemeral notices. Predicted, duplicate, stale, unchanged and refused responses produce no new notice. Existing spend, haptic, receipt and acknowledgement owners remain authoritative; broader workout-XP/common-drop routing remains open.

The Phone casket adds native stone/bronze framing and adaptive rows around the approved rig and actual response stacks. Retry, replay and TAKE ALL boundaries remain. Phone native/visual/full-host qualification completed in independently merged #417; workout XP notice shipped separately in #419. Source reuse alone is not acceptance. The approved 08 Watch outcome/notification plate stays in draft PR #415 with its runtime, viewport and scroll gates. Character-dependent scenes, welcome artwork, physical Watch acceptance and activation/deployment remain deferred.

## Remaining Watch plate qualification, 18 October 2026

The approved 08 Watch plate remains in PR #415. The independent Phone presenters and workout XP notice have merged in #417/#419; their native proofs do not qualify the Watch. The canonical outcome and native notification keep their existing actions, frozen copy, receipt and haptic owners. At source `69c6fe31`, actual 162/198-point canonical scrolling/action→Skills/dismissal, four native component originals, signed Simulator Phone/embedded Watch and host gates passed. At `f9048e15`, both native notification sizes passed scrolling, complete frozen level-61 copy and the real app-icon default response to the canonical receipt, with root and independent original visual review. Later notification-method-only changes reuse other gates through exact input equivalence; they do not relabel old executions. Welcome art, physical Watch acceptance and activation remain deferred.

## What stands today, 28 December 2026

This corrects the notes above, which were written while the pieces were on their own branches.

**Built and with players:** the small toast (workout XP, equipping, a Lesser or Standard lamp, common drops), the upgraded level-up banner, the framed casket, the Watch plate, one Sound switch for rewards, and the three sizes of feel on the iPhone and in the Watch's boxes.

**Added by `claude/nt-celebrations-rest`:**

- Reaching 99 is large wherever it happens: the banner, a finished workout or run, a rubbed lamp, and the Watch's result. Until now it felt like any level.
- A lamp that gives a level feels at least as large as that level.
- The Watch's lamp taps by its size, also when Check result settles it. It gave the same tap for every lamp.
- An item found taps once when the Watch first shows it, as it does on the iPhone.
- Equip on the "Item found" page gives the light tap and the "Equipped" toast that the bag gives.

**Left as it is, on purpose:**

- Putting something on from the Watch keeps the Watch's plain "done" tap. The same button also takes things off and drinks, and its tap answers the press.
- The end of a rest and "time is up" in Train ring whatever the Sound switch says. They are alarms the player set, not rewards.

**Not built, and why:**

- The welcome back, all of it. Ollie rejected its pictures on 19 October (AD-046: S02, S03 and S04) and the iron door stays. Choices 2 and 4 above no longer stand.
- The full screen at level 99. Ollie approved its direction on 19 October (S01), but it has never been drawn with the player's own growth, kit and pet, and it waits for the traveller's face.
- A won pet's moment belongs to `nt-pet-won`, and a won fight's to the closed world.
