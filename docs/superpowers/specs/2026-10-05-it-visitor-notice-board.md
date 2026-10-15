# A home for visitors: the live notice board with progress and days left

**Status:** Phone implementation in progress on 15 October 2026. Host qualification is recorded in `docs/qa/2026-10-15-visitors-board.md`; native runtime captures, the five missing paintings, Watch glance and activation acceptance remain gates. This PR is the tracking home for roadmap node `it-random-events-ui`.

## Summary

A visitor is the game's version of a random event: a stranger (the Roadwarden, for example) turns up after a workout, sets one challenge sized to the player's real level, and pays a lamp and sometimes a keepsake when it is met. The Roadwarden already has a working phone presentation (an arrival scene, a board, a stamp and a casket reveal) and has been switched on in production since 27 September 2026. This brief covers the part of the concept the game does not yet have: a notice board that works for every visitor, shows the challenge, the player's progress, the reward on offer and the days left in the visitor's own scene, and says a short farewell when a visitor leaves unfinished. It matters because the five other visitors cannot be switched on until the phone can show them (Ollie, 23 September: "keep random events off if it cant be shown").

## What the player sees today

Only the Roadwarden is visible. His arrival gets a push notification; opening the app plays his scene; the visit then lives in the Challenges tab as a temporary "Visitor" tab beside Achievements (`PhoneNoticeBoardScreen`, `Apps/iOS/PhoneDiaryViews.swift:49`, with `ChallengesPresentation` at `Apps/Shared/Orchestration/RandomEventPresentation.swift:78`). That board (`PhoneRandomEventBoard`, `Apps/iOS/PhoneRandomEventViews.swift:66`) shows his painted road, a parchment with "The Roadwarden's" challenge text, a tick box, "Best outing N / M km" with a progress bar, "N days remaining", the lamp grade as "Guaranteed reward" and his boots as "Possible keepsake" or "Keepsake collected". When the on-device check passes, a "COMPLETE" stamp lands and a Continue button opens the casket.

What does not exist: any presentation of the other five visitors; a farewell for a visitor that leaves unfinished (nothing in `Apps/` reads the server's `departed` list); and a board that is not hard-wired to the Roadwarden. The store's `currentEvent` only ever returns a Roadwarden visit (`Apps/iOS/PhoneRandomEventStore.swift:26-37`, `visitorID == .roadwarden`), `RandomEventNotice` carries metres and a boots keepsake (`PhoneRandomEventViews.swift:6-34`), `RandomEventArtwork` names Roadwarden image assets (`:36-52`), and the board's subtitle "Endurance" and reward title "Roadwarden's Boots" are literals (`:152-165`). Lifting visitors (the Quarryman and the Ironbelly) are written and judged on the server but gated behind `LIFTING_VISITORS_ENABLED`, which is not set in `fly.toml` and so is off. The Roadwarden gate `ROADWARDEN_ENABLED` is `"true"` in `fly.toml:31` (commit `c7ec62b38`, 27 September); the product doc's header still says no visitor is live, which is stale.

There is no register finding for this. The canvas artboard is "A visitor's notice board" (https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES). The concept board (`ConceptVisitors.dc.html`, "Not built yet / Designed only") shows one phone, the Challenges screen with a tab strip DIARIES, VISITORS, TROPHIES over the road background. Under the tabs sits one section: the Roadwarden's painted artwork on the road backdrop with a "Leaves in 3 days" pill at its edge, and below it a parchment titled "The Roadwarden" with his quoted line ("The road wants walking. Cover it in one go, and I'll know you meant it."), the challenge "Cover 2 km in one outing", a progress bar, and a REWARD row showing a Greater lamp icon and a Boots icon with their names. The side notes say the live visit stays pinned as a notice on his own backdrop, completion stamps the notice and opens the casket, and between visits "the board stands bare". The 2 km target and the quoted line are illustrative.

Two parts of the concept have been overtaken and must not be copied as drawn. The TROPHIES tab belongs to the trophy room, which Ollie rejected on 4 October 2026. The permanent VISITORS tab stays: on 5 October 2026 Ollie confirmed the notice board goes ahead and set aside his earlier 30 September direction that an absent visitor takes no permanent space ("The decision came after we can have a Visitor notice board. We can change on that."). So Challenges gets a permanent Visitors tab whose board stands bare between visits, as the concept draws it.

## Ollie's decisions

- 14 September 2026 (`docs/product/2026-09-14-random-events.md`, "Presentation"): the arrival plays like a short, skippable Dave the Diver cutscene, once; the live visit then sits as "a static notice board" on the same themed backdrop with the challenge sentence, its target and countable progress, the lamp grade and cosmetic on offer and the days before the visitor leaves; completion stamps the board and opens the casket.
- 24 September 2026: design accepted. A visitor leaves after 14 days but says "a short farewell, in its own voice, once" ("No failure notice, no streak"). Cadence kept at 8 per cent per session with a five-day gap. The five placeholder visitor names (Roadwarden, Stoker, Quarryman, Ironbelly, Willow) will be renamed later with new art "in-keeping with the design texture of the rest of the app and protagonist and scenes"; the Floating Llama stays. Nothing here renames a visitor.
- 23 September 2026: "keep random events off if it cant be shown"; `LIFTING_VISITORS_ENABLED` stays off until the phone can show lifting visitors.
- 5 October 2026: the visitor notice board goes ahead with a permanent Visitors tab that stands bare between visits; this replaces the 30 September direction below. [ASSUMPTION: read from "The decision came after we can have a Visitor notice board. We can change on that."]
- 30 September 2026 (superseded on 5 October): an absent visitor takes no permanent tab, marker or empty state; a Visitor tab and a small marker on Challenges appear only while a visit exists; a newly arrived visitor does not take over a page the player is reading.
- 3 October 2026: Old School RuneScape conventions are intended; 4 October 2026: the trophy room is rejected.
- Repository rules: no accessibility work; fixed text sizes; the world stays closed until it is 3D.

## What to build

### Scope in plain language

1. One board that renders any visitor from the server's own data, not only the Roadwarden: the visitor's name and arrival line, the challenge sentence, a countable progress line suited to the challenge, the lamp grade and keepsake on offer, and the days left. This is the work that lets the lifting visitors (and later the Health visitors) be switched on.
2. The visitor's own backdrop. Six backdrops are owed (mountain shrine, open road, furnace room, quarry face, sparring yard, riverbank; product doc, "Backdrops"). Only the open road exists. The builder ships the board with per-visitor art slots and a safe fallback, and the other five paintings come from the art pipeline. Do not generate or invent art here; request it through the art quality gate.
3. The "Leaves in N days" label from the concept, in place of or beside the current "N days remaining" text, in the game's own look.
4. The farewell. When the server's `departed` list holds an unfinished visit the app has not yet shown a farewell for, show the visitor's farewell line once (`RandomEventVisitor.farewellLine`, for example "The roadwarden moves on. Till next time."), then leave the permanent Visitors board bare. No failure language.
5. Between visits the Visitors tab stays and its board stands bare, with a quiet line such as "No visitor on the road", as the concept draws it (Ollie, 5 October 2026). Amend the 30 September navigation section of `docs/product/2026-09-14-random-events.md` to match in this PR.
6. A Watch glance of the live board is part of the node's summary; treat it as a second step after the phone board ships (`[ASSUMPTION]`: separate PR).

### Technical approach

Reuse what exists; this is generalisation, not a rewrite.

- **Wire data.** `RandomEventPayload` (`Sources/IronroadCore/RandomEventPayloads.swift:4-47`) already carries `visitorID`, `templateID`, `params`, `conditionText`, `pitch`, `lampGrade`, `cosmeticAlreadyOwned`, `arrivedAt`, `departsAt`, `completedAt` and `reward`. `RandomEventsPayload` (`:50-`) has `active`, `completed` and `departed`. Visitor content (name, arrival line, farewell line) comes from `RandomEventVisitors.visitor(for:)` in `Sources/IronroadCore/RandomEvents.swift`.
- **Store.** Widen `PhoneRandomEventStore.currentEvent` (`PhoneRandomEventStore.swift:26`) so it is not limited to `.roadwarden`, but keep every existing guard (enabled flag, arrival time, departure time, the granted-reward-until-finished rule). Add a farewell state alongside the existing per-event presentation record (`PhoneRandomEventDocument.presentations`, with stages such as arrival, board, stamp, finished). The product doc names two cases this must handle: a visit can complete after `departsAt` (a delayed proof or late-synced workout), so a shown farewell is not a dead end and polling must continue; and with no server-side "seen" state a reinstall would replay every old farewell, so bound the remembered set, for example to departures within a grace window after `departsAt`.
- **Progress.** Today progress is "best outing in metres of a target" (`RandomEventBoardProgress`, `RandomEventNotice.bestMetres`), which only suits distance. Each template needs its own countable line: kilometres, minutes, scored efforts, or "weight for reps". The server already owns the numbers (`RandomEventParameters`, `Sources/IronroadCore/RandomEvents.swift`); judging for lifting visitors happens inside the score commit, so the client shows server progress rather than computing it. Check whether `GET /events` already returns a running progress figure for lifting templates; if not, add an optional field rather than deriving it on the phone. The Roadwarden's on-device Health progress (`CardioAwardStore`) stays as is.
- **View.** Replace the hard-coded literals in `PhoneRandomEventBoard` (`:66-166`) with values from a `RandomEventVisitorPresentation` (name, family label, backdrop asset, keepsake name and icon, lamp icons). Keep `RandomEventRoadScene`, `EventParchment` and the stamp and Continue behaviour. Replace the system fonts and plain `ProgressView` in the board with the house fonts and progress bar used elsewhere (see `Apps/iOS/PhoneSkillDetailScreen.swift` `SkillProgressBar`; and the house face work in PR #317) so the board matches the concept's look.
- **Copy.** Player-facing copy goes through `RandomEventPresentationCopy` (`RandomEventPresentation.swift`, the `all` list that the copy scan reads); add the new strings there. Visitor copy contains no fitness vocabulary (Roadwarden completion plan, constraints).
- **Navigation.** Keep the existing `ChallengesPresentation` contract (`hasVisitor`, `showsVisitor`, a new visitor never takes over the achievements page) and the dot on the Challenges tab (`PhoneRootScreen.swift:1431-1447`).

### Switching on

The lifting visitors stay off until this ships and has been seen working. The release step is a separate decision: set `LIFTING_VISITORS_ENABLED` only on Ollie's word, after the board is on a TestFlight build he has looked at (his 23 September decision).

## Out of scope

- Renaming the five placeholder visitors and drawing their new art (later batch, same node, per 24 September).
- The trophy room and any Trophies tab (rejected 4 October 2026).
- The arrival cutscene's content and timing (built for the Roadwarden; only reuse it).
- Changing arrival odds, gaps, ladders or rewards (decided 24 September).
- On-device Health judging for the other Health visitors (`it-random-events-health`, still designed only).
- A new push notification for departure (decided: none).
- The Watch glance, unless split into its own follow-up PR.

## Depends on and blocks

- Depends on `it-random-events` (merged), `it-random-events-server` (merged) and `it-random-events-guard` (merged): the rules, `GET /events` and the safe visitor step.
- Depends on `it-roadwarden-native` (merged) and `it-visitor-rework` (merged): the Roadwarden board, and the farewell and departed list the new board reads.
- Depends on `it-quests-ui` (merged) for the clue scroll's own home in the bag; the board does not touch it.
- Depends on art from the art pipeline for the five missing backdrops and the new names; the board must work with the fallback until then.
- Blocks switching on `LIFTING_VISITORS_ENABLED`, and `it-random-events-health` showing its visitors.

## References

- Concept board: `ConceptVisitors.dc.html` ("A visitor's notice board"), https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Product doc: `docs/product/2026-09-14-random-events.md` (the 30 September navigation amendment, "Ollie's answers, 2026-09-24", "Departure", "Presentation", "Implementation road").
- Plans: `docs/superpowers/plans/2026-09-15-roadwarden-native.md`, `2026-09-24-roadwarden-completion.md`, `2026-09-23-it-random-events-server.md`, `2026-09-23-it-random-events-guard.md`.
- Code: `Apps/iOS/PhoneRandomEventViews.swift`, `PhoneRandomEventStore.swift`, `PhoneRoadwardenArtwork.swift`, `PhoneRoadwardenProof.swift`, `PhoneDiaryViews.swift`, `PhoneRootScreen.swift` (board mounted at `:1053`), `Apps/Shared/Orchestration/RandomEventPresentation.swift`, `Sources/IronroadCore/RandomEvents.swift`, `RandomEventPayloads.swift`, `Sources/IronroadPersistence/SQLiteRandomEventStore.swift`.
- Art: `Apps/iOS/RoadwardenAssets.xcassets` (road, character, parchment, lamps, boots, casket); review captures `design/reviews/2026-09-15-roadwarden/`.
- Config: `fly.toml` (`ROADWARDEN_ENABLED`), `Sources/IronroadServer/ServerConfiguration.swift:531-549`.
- Rules: `docs/art/visual-standard.md`, `design/style/approved-visuals.json`.
- Reference branch (closed PR #286): nothing to port.

## Acceptance and proof

- A Quarryman or Ironbelly visit (from the QA server with `LIFTING_VISITORS_ENABLED` on in the QA environment only) shows its own challenge sentence, a progress line in the right unit, the lamp grade and keepsake, and days left, with the Roadwarden's board unchanged in behaviour.
- Completing a visit stamps the board and Continue opens the casket exactly as for the Roadwarden.
- A visit past `departsAt` with no completion shows the farewell once, then the permanent Visitors board stands bare; relaunching does not repeat it; a completion that arrives after departure still pays out and is shown.
- With no visit, the permanent Visitors tab opens its bare board; Challenges has no visitor marker.
- Tests: the store returns non-Roadwarden visits; the farewell is shown once and its seen set is bounded; decoding a payload without `departed` still works; a copy scan covers the new strings; the Roadwarden's existing store and view tests still pass.
- After captures, in `design/reviews/2026-10-03-app-audit/after/visitors/`: a Roadwarden board with "Leaves in N days", a lifting visitor board, the stamped board, and the farewell. Review side by side with the concept frame, not the text of this brief.
- Release-log line (`Apps/Shared/releases.json`) when a visitor beyond the Roadwarden is switched on: "Visitors now have a notice board showing their challenge, your progress and days left." (84 characters). The permanent board and existing Roadwarden farewell are visible changes and get a release-log line even while other visitor flags stay off.

## Open questions for Ollie

- Should "Leaves in N days" replace the current "N days remaining" text, or sit as a pill on the scene as in the concept?
- The concept quotes the visitor's own line on the board ("The road wants walking..."). Is that line on the board a keeper, given the product doc's speech rule? Check `docs/product/2026-09-14-random-events.md`, "The speech rule", before writing copy.
- Should the five other visitors be switched on one at a time as their backdrops arrive, or together once all six paintings exist?

## Checklist

- [x] Claim node `it-random-events-ui`; re-read the product doc sections listed above and the Roadwarden plans.
- [x] Generalise `PhoneRandomEventStore.currentEvent` and `RandomEventNotice` to any visitor, keeping every existing guard.
- [x] Per-template progress line from server data; optional progress added without changing frozen arrivals (v79 after bonus v78).
- [ ] Visitor presentation table (name, backdrop, keepsake, family label) with a fallback backdrop; request the five missing paintings through the art quality gate.
- [x] Restyle the board to the house fonts and bar, add "Leaves in N days".
- [x] Farewell state with a bounded seen set and handling for late completion.
- [x] Guard tests and the Roadwarden regression tests green; `./scripts/test.sh` passes.
- [x] Five after captures saved under `design/reviews/2026-10-03-app-audit/after/visitors/`; see manifest and `docs/qa/2026-10-15-visitors-board.md`.
- [ ] Release-log line when a new visitor goes live; ship in its own TestFlight build (`make update`).
- [ ] Update the canvas artboard "A visitor's notice board" and release the roadmap node (`claim.py --release`) only when the node's whole summary is true.
