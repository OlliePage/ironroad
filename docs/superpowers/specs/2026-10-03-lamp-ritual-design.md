# Lamp ritual on iPhone and Watch: design

Status: design for owner review. Nothing in it is built yet.
Date: 3 October 2026. Roadmap node: `it-lamp-ritual`. Inspected source: `master` at `1aca6919`.

## Why

A TestFlight tester on build 3557 (2 October 2026) wrote that rubbing a lamp "looks like a form" and is uninspiring and not gamified, and asked for a brainstorm. Today the lamp sheet (`Apps/iOS/PhoneLampSpendSheet.swift`) is an iOS grouped list. It has a quantity stepper, fifteen skill rows of text such as "Level 1 · +2 XP", a system "Rub / Cancel" dialog, and a one-line result such as "Flexibility gained 2 XP. Still level 1." The Watch can show lamps but cannot use them.

The payout rule makes small results feel flat. A lamp pays a fixed share of the chosen skill's next level, so a Lesser Lamp on a level-1 skill pays 2 XP and nothing visible happens. That rule stays. The design has to make a small gain read as progress and a large one feel like an event.

## Decisions

These were agreed with the owner on 3 October 2026.

1. **The skill choice is the centre of the moment, with a light touch of rubbing.** The player chooses where the XP goes on a skill grid, then presses and holds to rub. A rub gesture used to choose a skill was rejected, because it adds theatre without a decision behind it.
2. **The Watch can rub lamps too.**
3. **The Watch rubs through the iPhone.** The app write key stays on the iPhone, as decided on 2 September 2026 (`docs/product/2026-09-02-energy-and-sleep-recovery.md`). The Watch sends a rub request to the iPhone, which spends the lamp through the same coordinator as a phone rub. Giving the Watch a lamp-only key, or the full key, was rejected. **[Replaced on 26 December 2026: Ollie asked for a Watch that works with the iPhone left behind, so the Watch rubs by itself, with a narrow [key of its own](2026-12-26-watch-key-design.md). The full key still never reaches it.]**
4. **The lamp menu keeps Rub, Examine and Cancel.** This is the current `PhoneBagItemMenu.lampRows`. Dropping lamps is not part of this work. The concept renders show "Drop" because of an error in the storyboard.
5. **More than three lamps.** For a stack of more than three, the quantity chips gain a "More" control, so the existing range of 1 to min(held, 1,000) is kept.
6. **The hold to rub lasts one second.**
7. **[Withdrawn by the 4 October 2026 rule: Ironroad carries no accessibility work. The text below is kept for the separate VoiceOver app; see `migrate_accessibility/lamp-ritual/`.] There is an accessible alternative to holding.** An accessible Rub action shows the same preview and asks for one ordinary confirmation. It uses the same coordinator and safety path as the hold. A timed gesture is never the only way to spend.
8. **The Watch rubs one lamp per hold.** Batch rubbing stays on the iPhone for this version.
9. **"Rub another" resets the quantity to one.** It keeps the chosen skill if that skill is still eligible.
10. **The reveal starts the moment the hold completes.** Changed by the owner on 4 October 2026, after trying the simulator build: waiting for the server behind a "Waiting for the road to answer…" panel felt like a loading screen. The app already knows the payout, so the light plays on that figure while the request is in flight, and the server's figures replace it if they differ. The result card still shows only server-confirmed values. If the server refuses, or the rub was never sent, the reveal gives way to the failure screen, which says the lamp is safe. Words appear only if the answer is still missing 1.5 seconds after the light finishes. A tap skips the light; skipping never cancels or repeats a spend.
11. **The Watch starts a rub only while the iPhone is reachable.** It never queues a fresh rub for later. A request that was sent but whose reply was lost is resolved by an explicit "Check result" of that same request. **[26 December 2026: the first sentence is replaced. The Watch rubs whenever it has signal. The other two stand.]**
12. **Skills keep their fixed order:** Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, Prayer (`Skill.allCases`). The renders move Quads into the first row, another storyboard error, which must not be copied. On the Watch only, skills the lamp would level up come first, each group in fixed order.
13. **The gold contribution gets a glowing end marker.** On the skill tiles, a 2% gold slice is almost invisible at phone size in the renders, and it is the main information on that screen. Each tile's bar therefore ends the gold contribution with a bright glowing tick, at least 3 pt wide, whatever the true proportion. The bar's numeric proportion is never exaggerated.
14. **The lamp stays on the result; the skill comes out on a small card beside the XP.** Changed by the owner on 10 October 2026, after TestFlight build 3574 (feedback evidence `testflight:local-apple:6817876444:AKliVMhR1cVZ8BVi6Ww95xw`): the reveal ended in a hard cut to a large skill icon that jarred. Now the large lamp and the XP figure stay where the reveal drew them, the light runs about three seconds (the XP counts up for 2.4 s), and the reveal's bottom card shrinks over about 0.6 s into a small card with the skill's icon and name to the left of "+N XP", under the lamp. The headline, progress panel, buttons and the title/Done header then fade in. A tap still skips the light at once; duplicates, which never play the light, show the same layout with a plain fade. Approved frame 5's large skill icon is superseded by this; everything else in frame 5 is unchanged. The Watch reward keeps the lamp at the top, with a smaller skill ring to the left of the XP, and cross-fades from the chooser over 0.4 s. This is presentation only: the flow reducer and the spend safety rules are untouched.

## The flow

The concept renders in [`design/concepts/items/2026-10-03-lamp-ritual/`](../../../design/concepts/items/2026-10-03-lamp-ritual/) show every screen; start with `lamp-ritual-board.png`. They are concept art, not runtime screenshots. Where they disagree with this document, this document wins: see decisions 4, 12, 13 and 14.

### iPhone

1. **Inventory.** Tapping a lamp opens the existing item menu. Rub opens a full-screen lamp scene. Nothing is spent on opening.
2. **Choose.** The lamp, trimmed to its visible edges, fills about the upper third on a warm halo. Quantity chips sit below it (×1 ×2 ×3, plus More when needed). Under the line "Where should the light go?", a three-column scrolling grid holds all fifteen skills. Each tile shows the skill icon, name, level, current progress in green and the lamp's contribution in gold with its glowing end marker. A LEVEL UP badge appears when the preview crosses a level. Previews show only from a skills read that started after the scene opened, as today.
3. **Select and hold.** Selecting a tile outlines it in gold, dims the others and opens a drawer. The drawer gives the exact preview, for example "One Lesser Lamp: +N XP, enough to reach level L", with a large progress bar and a "Hold to rub" button. The lamp tilts and brightens and the haptics build during the one-second hold. Letting go early, dragging off the button, leaving the screen or changing the selection cancels it, and nothing is spent.
4. **The reveal.** At the threshold the request is sent exactly once, and white-gold light with amber falloff at once streams down from the lamp towards the skill's card, counting up the predicted XP over about three seconds (decisions 10 and 14). When the server answers, its XP takes over if it differs from the prediction.
5. **Result.** The lamp and the returned XP stay where the reveal put them, and the skill's card settles into a small card (icon and name) to the left of the XP (decision 14). Under them are the actual level reached and the fresh progress bar. The existing level-up treatment plays first if a level was crossed. The buttons are "Use another lamp (N left)" (renamed from "Rub another" on 4 October 2026 for its unfortunate double meaning), shown only when fresh stock and skill data allow, and "Back to inventory".
6. **Small gains and failures.** A small gain uses the same card, with its gold slice and marker. Failures are worded by what the app knows:
   - The rub was never sent: "The light didn't reach the road. Your lamp is safe; try again."
   - The server refused without changing anything: the existing refusal explanation, then a fresh choice.
   - The rub was sent but the result is unknown: "The earlier rub is not confirmed. Check its result before rubbing more lamps."

### Watch

- **W1, choose.** Tap a lamp in the Watch inventory. One large skill card shows the predicted XP and its progress bar. The Digital Crown moves between skills, with level-up skills first.
- **W2, hold.** Press and hold to rub; the button reads "Rubbing…". The crown is frozen during the hold, and an early release cancels.
- **W3, reward.** After the iPhone confirms the rub, the lamp stays at the top of the frame and a smaller skill ring, to the left of the returned XP, fills through the gold contribution; the frame shows the actual level (decision 14). It cross-fades in from the chooser over 0.4 s. "Rub another" appears only when eligible.
- **W4, iPhone out of reach.** If the iPhone is unreachable before anything is sent, the Watch says "Bring your iPhone closer. Your lamp is safe and hasn't been rubbed." with a Try again button. Once a request has been sent, a missing reply shows a pending state with Check result, never this screen.

## How it is built

The detailed engineering handover is [`DEVELOPER-HANDOFF.md`](../../../design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md), written from a read-only inspection of `1aca6919`. It covers the code seams, the Watch relay's requirements, the payout and progress arithmetic, persistence and retry rules, accessibility, and the acceptance table. Its items marked `[ASSUMPTION]` are now settled by the decisions above, and its "Start here" paths point at the original scratch package. In summary:

- **One coordinator.** `PhoneLampSpendBook` stays the single owner of lamp spends, for phone and Watch alike. It gains a typed, confirmed outcome (XP, level before and after, duplicate flag) that the reveal and the Watch reply use instead of the result string. A spend left unresolved on either device blocks new spends on both.
- **The Watch relay.** It extends the existing WatchConnectivity routing in `ConnectionSettings`; there is still only one session delegate. Each Watch rub gets a stable, account-scoped operation identity that maps to one `lamp-<uuid>` server request, so a retry after a lost reply cannot spend twice. Replies distinguish four outcomes: not accepted, pending, refused and confirmed. Credentials never cross to the Watch.
- **Pure presentation state.** A pure presentation state model (loading, choosing, selected, holding, submitting, recovery, revealing, result) is kept in `Apps/Shared/Orchestration`, next to `LampSpendPresentation`. Payout arithmetic stays in `Sources/IronroadCore/Lamps.swift` and is never copied into the views or the Watch.
- **Art.** The views use the real lamp masters, skill icons and game font. The generated stone plate and reward light in the concept `source/` folder are candidates only. The implementation pull request decides whether to adopt them, imports the chosen sizes into the asset catalogues with their provenance, and builds the motes as a native particle layer.
- **Release note.** The pull request that makes the ritual visible adds a line to `Apps/Shared/releases.json`.

## Out of scope

The following are not part of this work:

- Lamp payout rates and the economy.
- Dropping lamps.
- Batch rubbing on the Watch.
- Opening reward caskets from the Watch, though the relay is built so it can carry that later. *(Since 26 December 2026 the Watch opens them itself.)*
- A Watch key of any kind. *(It has [one](2026-12-26-watch-key-design.md) since 26 December 2026.)*

## Acceptance

Acceptance follows section 7 of the handover document. The checks that matter most are:

- **Holding.** A hold that ends early sends no request, and one that completes sends exactly one, even with repeated callbacks.
- **Confirmed values.** The reveal and result show the server's returned values.
- **Lost replies.** A lost reply on either device ends in Check result, never in a second spend.
- **Watch reach.** The Watch spends only when the iPhone is reachable at the moment of the hold. *(Replaced on 26 December 2026: it spends when the server is reachable, whether or not the iPhone is.)*
- **Evidence.** Native captures of every screen are taken on a phone and a Watch Ultra. The concept PNGs are not evidence.

The tester's complaint is resolved only when the owner has rubbed a lamp in a TestFlight build and agrees it no longer feels like a form.

## Known limits

Two gaps were accepted at the final review on 4 October 2026 and are left as they are:

- **The iPhone does not refresh after a Watch rub.** When a lamp is rubbed from the Watch, any inventory or skill screen already open on the iPhone keeps its old figures until its next read (reopening it, or returning the app to the foreground).
- **A Watch message that never arrived.** If a Watch rub's message never reached the iPhone, the iPhone does not know that rub is waiting and will let the owner rub on the iPhone. A later Check result on the Watch then spends the Watch's rub for the first time. Every spend still comes from one deliberate hold, so nothing is ever spent twice for one hold, but the owner may end up with one more rub than they expected if they rubbed again on the iPhone in between. *(Since 26 December 2026 the Watch asks the server itself, so this can happen only with an older Watch build.)*
