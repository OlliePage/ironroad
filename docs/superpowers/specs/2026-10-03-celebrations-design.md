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
AD-042-compliant real-level/equipped-kit art. On 15 October Ollie approved the 01 small-toast direction with current assets/real earned values, the 03 stone-and-bronze casket layout with the already-approved casket and actual awarded items, and the 08 Watch plate direction. These are native presentation directions, not acceptance of generated lettering or invented example rewards.
The wordless return remains behind the locked real-game gate. No artwork or game activation is
approved by merging dormant foundations.


## Approved presenter slice, 15 October 2026

The 01/03/08 directions above are approved. This slice implements small notices for server-confirmed Barbell/bag equipment changes and exact Lesser/Standard lamp XP after its confirmed ritual reveal; no total-delta XP inference or speculative preview earns a notice. Failed, stale and unchanged responses, reads, duplicate lamp receipts and background/account transitions do not announce a new reward. Broader workout-XP/common-drop toast routing remains open.

The casket uses the existing accepted masters and opening rig, only the returned item stacks, adaptive rows inside a native metal/stone frame, and the existing TAKE ALL/retry/replay boundaries. The Watch medium plate uses current subject art, canonical gain/notification values and supplied frozen notification copy. It retains the existing native dismissal and haptic owners; it adds no custom Watch audio.

The upgraded 02b phone banner (#410) and large rosette (#411) are existing merged work. Character-dependent stage/pet scenes and the wordless welcome/return remain deferred. Physical Watch presentation, sound/radio delivery and release/deployment are separate qualification gates.
