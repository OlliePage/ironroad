# The clue scroll in the bag

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.

**Roadmap node:** `it-quests-ui` ("The clue scroll in the bag", size M).

**Goal:** On the phone, the open clue scroll is one item in the 28-slot bag. It
sits wherever the player drags it and keeps that slot like any other item.
Tapping it lays the clue open over the bag with its countable progress. Once the
scroll is complete it shows as a casket in the same slot; tapping the casket
opens it and shows what was inside, and it then leaves the bag.

## Binding design

`docs/product/2026-09-14-clue-scrolls-in-the-bag.md` (Ollie, 2026-09-14),
*Observable behaviour*:

- "The open scroll appears as one item in the grid, draggable and swappable like
  any other, kept in its chosen slot across tabs and reopening, the same
  arrangement rules the inventory already follows."
- "Tapping the scroll lays it open over the bag: the clue in the game face, the
  countable progress beneath it, and a line saying it is judged from the next
  qualifying sitting. Tapping anywhere closes it. No action lives on the open
  scroll."
- "The scroll shows as a casket in the same slot until opened. Opening it
  reveals the reward the completing session's drop bundle already holds [...]
  the casket is a second door onto the same bundle."
- "`GET /quests` remains the source; whether the phone folds the scroll into the
  bag grid itself or the server exposes it as a bag row is `it-quests-ui`'s call."
- "Quests without a visitor [...] the panel does not hide."

## What already exists (verified)

- `GET /quests` (`ClueScrollPayloads.swift`): `active` and `completed` scrolls,
  each with `conditionText`, `target`, live `progress`, `completedWorkoutID`.
  The phone already has the client call (`SkillsAPIClient.watchQuests()`) but
  shows no scroll anywhere; only the Watch's Quests screen does.
- Completion (`judgeClueScrolls`, `SQLiteClueScrollStore.swift`) writes the
  scroll's reward into the completing workout's `session_drop` bundle,
  unopened. So the casket is exactly `POST /drops/{completedWorkoutID}/open`,
  already in the phone client (`openDrop`, PR #138), and `GET /drops` says
  whether that bundle is still unopened.
- The bag grid (`PhoneInventoryScreen`) arranges string ids with
  `InventoryArrangement`; the Watch shows ids it does not know as "Item
  available on iPhone" and never clears them, the same as bag stacks today.
- The Quests panel between visits already shows Roadwarden's quiet board
  ("The road is quiet."), and nothing on it depends on the scroll. It does not
  hide.

## Design

- **Phone-side fold, no server change.** A pure projection,
  `Apps/Shared/Orchestration/ClueScrollBag.swift`, turns `/quests` plus
  `/drops` into bag entries keyed `clue:<scroll id>`. One key for the scroll's
  whole life means the casket lands in the scroll's own slot. An active scroll
  is a `scroll` entry. A completed scroll is a `casket` entry while its bundle
  is `unopened` or `pending`, and nothing once the bundle is opened or no
  longer listed. A malformed read (duplicate ids, a completed scroll with no
  workout, a zero target) is rejected rather than guessed.
- **Absence needs both reads.** Until `/quests` and `/drops` have both
  succeeded, a placed scroll or casket cannot be shown to be gone, so the bag
  keeps its slot. Every other item's reconcile rules are unchanged.
- **Store.** `Apps/iOS/PhoneClueScrollStore.swift` reads both routes under the
  bag store's account-scope rules and opens a casket through `openDrop`. Any
  refresh already in flight is retired so a listing read before the open cannot
  bring the casket back; the bag is re-read afterwards. The root refreshes it
  wherever it refreshes the bag, and after the log opens a drop (the other door
  onto the same bundle).
- **Bag screen.** The scroll uses the existing scroll art (`NavQuests`); the
  casket uses the log's casket. Tapping the scroll lays it open on the shared
  `LevelUpParchment` in the level-up notice's ink: "Clue scroll", the clue in
  the game face, the candidate skills when the clue names a count of them,
  "2 of 5" with a bar, and "Judged on your next qualifying session." Tapping
  anywhere closes it.
  Tapping a casket opens it and shows the log's result sheet under a "CLUE
  CASKET" heading.

## Tests (each can fail for a real bug)

`Tests/IronroadAppOrchestrationTests/ClueScrollBagTests.swift` (SwiftPM):

- An active scroll becomes exactly one `clue:` entry; a completed scroll with an
  unopened or pending bundle becomes a casket under the same id; opened and
  unlisted bundles yield nothing.
- Malformed reads throw.
- Reconciling the real `InventoryArrangement`: the scroll takes one slot; after
  completion the casket keeps that slot; once opened (with both reads good)
  the slot frees; with either read failed the slot is kept; the id is never
  placed twice.
- `markOpened` removes the casket only; failed or partial reads lose authority.

The store's I/O glue and the SwiftUI changes are covered by the iOS and Watch
compile gates. No simulator run, to spare the internal disk, unless review asks.
The one guard that decides whether a failed read can lose the player's chosen
slot was proved by removing it: exactly `aFailedReadCannotFreeTheScrollsSlot`
failed.

## [ASSUMPTION]s

1. The casket sits in the scroll's slot when done (the doc's suggested answer).
   It is also still on the workout row, since both are doors onto one bundle.
2. The Quests panel between visits keeps Roadwarden's existing quiet board
   ("The road is quiet."), which already neither hides nor mentions scrolls.
   The doc suggested "No one is in town"; I have not rewritten approved board
   copy.
3. The phone folds the scroll in; no server change.
4. Tapping a casket opens it straight away (OSRS's Open), rather than first
   laying the finished scroll open.
5. A completed scroll whose bundle is `pending` (Energy not final) already shows
   as a casket; opening it then explains that the result is not final yet.
6. The Watch keeps showing the scroll under Quests. Its bag shows no bag stacks
   at all today, so moving the scroll there is a follow-up, not cheap.

## Steps

- [x] Plan, draft PR.
- [x] `ClueScrollBag` projection and reconcile rule: failing tests, then implementation.
- [x] `PhoneClueScrollStore`.
- [x] Bag screen: slot art and labels, laid-open parchment, casket opening; root wiring.
- [x] Regenerate the project; full Swift suite; iOS and Watch builds.
- [x] PR ready for review (claim stays active).
