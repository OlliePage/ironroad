# Clue scrolls live in the bag

**Date:** 2026-09-14. **Status:** Ollie's decision, binding on the shape; not
implemented on the server or a device. **Roadmap:** `it-quests-ui` (re-briefed
by this record), `it-random-events-ui`.

As in old-school RuneScape, a clue scroll is an item in the 28-slot bag. It takes
one slot, sits wherever the player drags it, and tapping it opens the scroll on
screen: a parchment showing the clue (the scroll's condition text), its
countable progress and, once completed, the casket to open. Decision 20 stands
on its two other points, no expiry and one scroll open at a time; its clause
placing scrolls in a container of their own, off the bag, is withdrawn.

## What changes

| Earlier contract | Now |
|---|---|
| `ironroad-app-spec.md`, *Bag*: "Clue scrolls use their own container and never consume a slot." | A clue scroll is a bag item and takes one slot. |
| `ironroad-app-spec.md`, *Freedom to combine*: "Scrolls live outside the bag." | Withdrawn. One open scroll is one slot; lamps still stack. |
| `ironroad-app-spec.md`, *Quests tab*: "Where clue scrolls live, so they never occupy a bag slot." | The Quests panel is the random-event visitor's notice board and nothing else. |
| Grill decision 20, "scrolls live in their own container rather than the 28-slot bag" | That clause only. No expiry and one-open-at-a-time are unchanged. |
| `docs/product/2026-09-14-random-events.md`, *Relation to existing rules*: "both live outside the bag" | The scroll lives in the bag; the visitor lives on Quests. |

## Observable behaviour

- **In the bag.** The open scroll appears as one item in the grid, draggable and
  swappable like any other, kept in its chosen slot across tabs and reopening,
  the same arrangement rules the inventory already follows. It counts as one of
  the 28 when the capacity rule is enforced; today the server enforces none.
- **Opened on tap.** Tapping the scroll lays it open over the bag: the clue in
  the game face, the countable progress beneath it, and a line saying it is
  judged from the next qualifying sitting. Tapping anywhere closes it. No
  action lives on the open scroll; it is read, not operated.
- **Completed.** The scroll shows as a casket in the same slot until opened.
  Opening it reveals the reward the completing session's drop bundle already
  holds, so the server's reward path is unchanged; the casket is a second door
  onto the same bundle. **Assumption**: Ollie may prefer the casket to stay on
  the workout row only.
- **The read.** `GET /quests` remains the source; whether the phone folds the
  scroll into the bag grid itself or the server exposes it as a bag row is
  `it-quests-ui`'s call. The behaviour above is the contract, not the wiring.
- **Quests without a visitor.** With the scroll gone from it, the Quests panel
  stands empty between visits. **Assumption**: it shows the bare notice board
  with the line "No one is in town", nothing else; the panel does not hide.

## Open for Ollie

1. Casket in the scroll's slot when done, or on the workout row only?
2. The empty Quests panel between visits: a bare board, or hide the tab's
   content entirely?
