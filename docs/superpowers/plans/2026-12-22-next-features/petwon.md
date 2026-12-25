# Lane `petwon`: a pet you win says so

Node: `nt-pet-won` (new, a child of `nt-celebrations`). No migration, no server change. Base: the joined branch.

A result already carries `petWins` (the skills whose pet it won, in Stats order) and no screen says a word about it. The celebrations design of 3 October lists it: "Pet won | Nothing at all". The full scene (traveller on a stage with the pet) waits for the traveller's face and for drawn pets, so this lane builds the moment without either.

1. **One shared type**, `Apps/Shared/Orchestration/PetWinPresentation.swift`, made from a validated `WorkoutOutcomePayload`:
   - one entry a pet, in the order the payload gives, named as the Pets cards name it ("Chest pet": share the function with `PetCollection.Card.name`, do not repeat the words);
   - the banner's words: title "Chest pet found", body "It's in your Log, under Collections." The same words serve the result card and the Watch;
   - which pets a mounted banner has already shown, so that a queued second workout still announces its own and a same-event upgrade does not repeat one. `PhoneLevelUpSequence` is the model: progress is keyed by outcome and by render identity, and it never acknowledges a receipt;
   - nothing for a correction, a digest or an outcome without a pet.
   Register the words in `DisplayCopyRegistry`.
2. **Phone banner** (`PhoneOutcomeBanner`): after the last level-up page, one page a pet: the rail layout it already draws, `PhonePetArt(skill:owned: true)` as the icon, the words above, and the same open and dismiss buttons. Today the last level-up's dismissal closes the banner: with a pet left it must move on to the pet, and the pet's dismissal closes it. `feedback.celebrate(.large)` once an outcome, when its first pet shows; a level-up still gets `.medium`. Add `phone.outcome.banner.pet`.
3. **Phone result** (`PhoneWorkoutOutcomeScreen.canonical`): a card straight after the level-up cards, never above them (Ollie, 10 October: "nothing above the level-up cards"), with the pet's art, its name and the sentence. Reuse the level-up cards' surface. Add `phone.outcome.pet`.
4. **Watch result** (`WatchWorkoutOutcomeScreen.finalSummary`): one line under the XP, "Chest pet found". No art.
5. Two or more pets in one workout is possible: every place above handles it.

Tests (the shared type compiles here): one pet, two, none; a pet with and without level-ups; the order of pages when both exist; a dismissed pet stays dismissed when the same event arrives again with more facts; a second workout with the same pet's skill still announces; a correction or a digest announces nothing; the words pass the copy scan and equal the Pets card's name.
Say in your notes which native tests a Mac should add: the last level-up dismissal leads to the pet, and the pet's closes the banner.

Release note for the pull request: "Winning a skill pet is now announced when the workout's result arrives."

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- Build the announcement now, without the full-screen scene. **Yes.** (A won pet is the rarest prize in the game and says nothing today. The scene's direction is approved (AD-046), but its art is not drawn.)
- Which feel does it get? **The large one: five rising taps, a hit and a rumble.** (The approved table puts a won pet in the large size.)
- A push notification for a pet? **Not now.** (The workout's own notification already brings the player to the result. The spec's line 339 allows one later.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.
