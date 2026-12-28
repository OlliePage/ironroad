# Lane `petwon`: a pet you win says so

Node: `nt-pet-won` (new, a child of `nt-celebrations`). No migration. Base: the joined branch.

> **Corrected on 28 December 2026, before building.** Four things had changed or were wrong:
> - **One server change is needed.** `petWins` lists only the pets written under the workout's own id. A run, ride or row done *inside* a
>   Hevy or Train workout is paid as an activity of its own and has no result of its own, so a pet it won was named nowhere. The workout's
>   result now lists those too. The field itself was already there, and is only sent to an app that asks for it, so an older app sees nothing new.
> - **Train's finish came later than this plan.** A workout saved in Ironroad pours its XP on the finish page and has no phone banner. The
>   pet's banner is part of that pour, after the last level, and the finished page has the card.
> - **The banner is the levels' parchment, not the rail.** The levels before it have the parchment, ring and rays, and the rarest prize in the
>   game must not look smaller than they do.
> - **"Once" is kept by the inbox, not by the banner.** The common case is a result that opens by itself at launch with no banner, and there
>   the card gives the large feel. A result first opened on another device, or opened a second time, is quiet. The card stays, as the level
>   cards do.
>
> The boards are `PetUp`, `PetDone`, `PadPetDone`, `PetBanner`, `PetResult` and `WatchPet` in `design/contract/train/`.

A result already carries `petWins` (the skills whose pet it won, in Stats order) and no screen says a word about it. The celebrations design of 3 October lists it: "Pet won | Nothing at all". The full scene (traveller on a stage with the pet) waits for the traveller's face and for drawn pets, so this lane builds the moment without either.

1. **One shared type**, `Apps/Shared/Orchestration/PetWinPresentation.swift`, made from a validated `WorkoutOutcomePayload`:
   - one entry a pet, in the order the payload gives, named as the Pets cards name it ("Chest pet": share the function with `PetCollection.Card.name`, do not repeat the words);
   - the banner's words: title "Chest pet found", body "It's in your Log, under Collections." The same words serve the result card and the Watch;
   - which pets a mounted banner has already shown, so that a queued second workout still announces its own and a same-event upgrade does not repeat one. `PhoneLevelUpSequence` is the model: progress is keyed by outcome and by render identity, and it never acknowledges a receipt;
   - nothing for a correction, a digest or an outcome without a pet.
   Register the words in `DisplayCopyRegistry`.
2. **Phone banner** (`PhoneOutcomeBanner`): after the last level-up page, one page a pet: the levels' parchment with its ring and rays, `PhonePetArt(skill:owned: true)` as the icon, the words above, and the same open and dismiss buttons. Today the last level-up's dismissal closes the banner: with a pet left it must move on to the pet, and the pet's dismissal closes it. `feedback.celebrate(.large)` once an outcome, when its first pet shows; a level-up still gets `.medium`.
3. **Phone result** (`PhoneWorkoutOutcomeScreen.canonical`): a card straight after the level-up cards, never above them (Ollie, 10 October: "nothing above the level-up cards"), with the pet's art, its name and the sentence. Reuse the level-up cards' surface. Add `phone.outcome.pet`.
4. **Train's finish** (`WorkoutPourPlan`, `WorkoutPourScreen`, `TrainRunFinish`): a banner a pet after everything else in the pour, 2.6 seconds each on top of the pour's own 8, and the card beside the chest (iPhone) or under the exercises (iPad).
   **Watch result** (`WatchWorkoutOutcomeScreen.finalSummary`): one line under the XP, "Chest pet found". No art. The Watch's own Train finish is another card's and says nothing yet.
5. Two or more pets in one workout is possible: every place above handles it.

Tests (the shared type compiles here): one pet, two, none; a pet with and without level-ups; the order of pages when both exist; a dismissed pet stays dismissed when the same event arrives again with more facts; a second workout with the same pet's skill still announces; a correction or a digest announces nothing; the words pass the copy scan and equal the Pets card's name.
Say in your notes which native tests a Mac should add: the last level-up dismissal leads to the pet, and the pet's closes the banner.

Release note for the pull request: "Winning a skill pet is now announced when the workout's result arrives."

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- Build the announcement now, without the full-screen scene. **Yes.** (A won pet is the rarest prize in the game and says nothing today. The scene's direction is approved (AD-046), but its art is not drawn.)
- Which feel does it get? **The large one: five rising taps, a hit and a rumble.** (The approved table puts a won pet in the large size.)
- A push notification for a pet? **Not now.** (The workout's own notification already brings the player to the result. The spec's line 339 allows one later.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Where this stopped (28 December 2026, set aside for the Train canvas)

**Here:** the six boards; the workout's result lists a pet won by a run, ride or row inside it, with a test; the words (`PetWinPresentation`, with a test); the pour's timeline can name pets (`WorkoutPourPlan(pets:)`, `Frame.pet`, `petTime`, with tests). **No screen shows any of it yet**, so nothing has changed for a player except what the server lists.

**Left, in this order:**
1. `PhoneOutcomeInbox`: an in-memory set of results whose pets are still owed their feel. Fill it in `accept` where a forge is owed (`seenAt == nil`, has `petWins`, `previous.map { its petWins are empty } ?? !renderedEventIDs.contains(id)`); clear it wherever `setForge(_, waits: false)` means "seen elsewhere", and on a change of account. `celebratesPets(of:) -> Bool` takes the ID out and answers whether it was there. Add `petWins` to `changedFacts`. A `finishPour` that does `finishForge` and clears it, for the pour's three `ended:` closures and `TrainRunHost`; the Kinetics forge keeps plain `finishForge`, because the card comes after it.
2. `PhoneLevelUpSequence`: a pet page once no level is left, kept by outcome and identity; `dismissNotice` answers true only when no pet is left. `PhoneOutcomeBanner`: `LevelUpNotice` with the pet glyph (24 points) laid over its icon, and the ring, rays and sparks taken out of `PhoneLevelUpBannerArt` as a modifier for both. The banner button keeps `phone.outcome.banner.open`.
3. One card view for the result (iPhone and iPad), the finish and the run's finish. The result's asks `celebratesPets(of:)` when it first shows.
4. `WorkoutPourModel`: pass `petWins` to both plans it makes; `isOver` at the start only when there are neither awards nor pets; `celebratesPets()` true once and only where it pours, asked at the first pet and again at the finished page. No figure while a page without rows is still pouring.
5. The Watch's line in `finalSummary`; the app tests; the line in What's new.
