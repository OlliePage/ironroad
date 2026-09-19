# Inventory and notifications — approved amendment

Ollie's September 13 review supersedes the horizontal coin wallet and the
Workout Outcomes/Open Inbox cards in the first phone-feedback release.

The Inventory contains 28 slots. Kinetics occupy one slot while the balance is
positive. Drag directly with a finger to move an item; no long hold is required.
There is no pull-to-refresh gesture in Inventory. Dropping on an occupied slot swaps the
two items. Dropping outside the grid changes nothing. The arrangement persists
per saved server/account. Coin quantities and art change without moving the
item. Spending the last coin frees its slot; earning again uses its previous
position when that position is still empty. Equipped gear is absent from the
Inventory and appears in Equipment. Unequipping puts it in the first free slot.
The coin item does not open another wallet screen.

| Balance | Artwork |
| --- | --- |
| 1 | Single K coin |
| 2–3 | Three loose coins |
| 4–15 | Coin pile |
| 16–59 | Light leather pouch |
| 60–249 | Full pouch |
| 250+ | Larger, overflowing pouch |

Ollie explicitly approved full at 60 and overflowing at 250. The approved
`pouch-overflowing-v2.png` replaces the smaller initial overflowing draft.
Display whole amounts below 10,000, then truncate to `10k`, `100k`, `999k`,
`1m`, `10m`, etc. Keep the exact Int64 balance for game state and accessibility.
No earning rates or equipment bonuses change.

The bell appears only on Home and Adventure Log. It opens a panel beneath the
bell from the top-right, over the existing app. Tap the bell or outside the
panel to dismiss. There is no bottom sheet, close cross, or Inventory bell.
Keep the existing navigation order: Skills/Quests/Inventory/Equipment above;
Map/Home/Log/Settings below. Map remains locked.

Notifications remain in a durable, account-scoped phone archive until explicitly
cleared. Opening a row marks it read without removing it. Mark all as read
retains every entry; Clear all removes tray entries and offers Undo. New arrivals
are preserved when undoing a clear. Dismissed event IDs prevent refresh or app
restart from resurrecting cleared entries. The archive contains only canonical
results actually received by this installation; it cannot recover notifications
that previous builds already discarded.

Explicit read/clear actions acknowledge delivery through the existing shared
receipt system and persist retry intent. This can update the Watch's unread
result count, but it does not delete workouts, XP, equipment or Kinetics. Rendering
a celebration still acknowledges delivery without clearing its phone tray entry.
Provider/receipt diagnostics stay out of the tray's player-facing presentation.

The Watch uses the same currency stages and compact quantity formatter, excludes
equipped gear, and mirrors the phone arrangement as a read-only layout through
WatchConnectivity. Its balance and equipped state remain server-authoritative.
Layout delivery is optional for compatibility with older companion builds,
validated, account-scoped, and guarded by connection generation and layout
revision. There is no Watch drag interaction in this release.

## September 13 touch and artwork review

Returning to Skills using its tab opens the overview of all skills, including
after visiting another tab or collapsing Skills from a detail. Refreshes keep
the current detail open; only a new tab opening resets the Skills stack.

Phone coin artwork is up to 30% larger inside the existing slots, with the larger
pouches capped to fit without cropping. Watch artwork keeps its current sizing.
At Ollie's request, the development build temporarily adds
six movable artwork samples to empty phone inventory slots: 1, 3, 8, 16, 60 and
250. The real balance remains a separate item. Samples never enter the saved
inventory, WatchConnectivity payload, server balance or rewards. They preserve
their review positions during refreshes while that account is open. Disable
`PhoneInventoryReviewSamples.isEnabled` after the visual review; Release builds
already exclude samples, and `--ironroad-hide-coin-samples` hides them in Debug.

The sword in the resource island currently reads the server's `combatLevel`
field, which is the product's weighted **Fitness level**. Its existing tap action
opens Home; there is no separate detail destination. The follow-up explains
that behavior without introducing another screen or changing its action.

## September 16 Watch arrangement parity

The Watch's earlier read-only arrangement restriction is superseded by
[Watch inventory shape and arrangement](../operations/2026-09-16-watch-inventory-parity.md).
Slots share one outer frame at each text size. Watch supports direct move/swap
and a scroll-then-place alternative, with scoped two-way layout delivery when
both companions are updated. Native runtime and physical acceptance remain
separate from the portable tests and compile checks recorded there.
