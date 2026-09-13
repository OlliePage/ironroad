# Inventory and notifications — approved amendment

Ollie's September 13 review supersedes the horizontal coin wallet and the
Workout Outcomes/Open Inbox cards in the first phone-feedback release.

The Inventory contains 28 slots. Kinetics occupy one slot while the balance is
positive. Hold and drag to move an item; dropping on an occupied slot swaps the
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
