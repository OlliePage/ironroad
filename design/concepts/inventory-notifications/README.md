# Inventory and notifications — design review

13 September 2026. **Interactive proposal; no native app or backend changes.**

Open [the combined review](review.html). It shows Inventory and a populated
notification tray side by side. Both phones are views of the same sample state.
The [coin artwork review](../coin-pouch/review.html) remains available.

## Settled direction

- Currency consumes one of the 28 inventory slots, with an exact balance and a
  compact count. It has no separate wallet bar or redundant detail overlay.
- Single coin → three coins → larger loose pile through 15 → first light pouch
  at 16 → full → larger overflowing pouch. Full and overflowing thresholds are
  still undecided; 60 and 250 are illustrative balances.
- Equipped gear appears only in Equipment and frees its inventory slot.
  Unequipping returns it to Inventory. No “E” badges in Inventory.
- Players organise their own inventory by pressing and dragging items into
  chosen slots, including the currency stack/pouch. The arrangement is kept
  across tabs, reopening and balance/artwork changes; the currency is not
  pinned to slot one. This is part of the intended native feature set.
- The notification bell appears only on **Home and Adventure Log**, at the
  top right. Inventory, Equipment, Skills and Quests have no bell; neither does
  Settings. This supersedes the earlier proposal to show it on every tab.
  Entries persist until explicitly cleared. Mark all as read keeps the entries and removes unread
  indicators; Clear all removes notifications without removing workouts.
- Product design is Ollie's decision. These mockups are for review before any
  native implementation or deployment.

## Proposals presented for review

- Dropping onto an occupied slot swaps the two items; empty target slots accept
  a move. Other items stay where the player put them. Releasing outside the
  inventory cancels the move. Unequipping places the weapon into the first free
  slot without compacting the player's arrangement. These detailed placement
  rules are demonstrated for review, not claimed as previously approved.
- A small gold bell at the upper right of the game area, directly below the
  top tabs, with an unread badge. Its position matches on Home and Adventure Log.
- A panel opening downward from the top-right bell, with a small pointer
  connecting it to the bell. It uses most of the phone width, the shell's
  olive/stone palette, a thin warm rim and compact, line-separated updates.
  Ollie rejected the earlier bottom-sheet direction; this supersedes it.
- Plain “Notifications”, “Mark all as read” and “Clear all” labels.
  No provider names, sync statuses or architecture copy in the player surface.
- A selected entry becomes read and opens its associated workout; it remains
  in the tray. Read state and clearance are separate.
- Tapping the bell again, tapping outside, or Escape closes the panel without
  changing its entries. The bell remains visible and interactive while the
  panel is open. The underlying screen is retained. There is no bottom-sheet
  handle, pull-down dismissal or separate Done button.
- Clear all offers Undo during the current review session. No expiry timer
  removes entries or the Undo action.
- The cleared state reads “All clear.”; unavailable bulk actions are disabled.

The bell artwork is a small code-drawn placeholder for design review, not a
new approved production icon. Navigation, skill, equipment and energy icons
reuse the repository assets. The six currency sprites reuse the prior review;
no new raster art was generated here.

## Try the prototype

- Left phone: select a coin stage with the controls below the phone; Inventory
  keeps 28 slots and a single currency slot in every nonzero stage.
- Drag the currency to any slot, then change its visual stage: its position
  stays put. The prototype remembers inventory positions in browser storage.
  Keyboard alternative: focus the item, then Alt + arrow keys to move it.
- Open Equipment, then Unequip. Return to Inventory: the weapon uses a second
  slot. Tap it to equip it again and free the slot. Direct-tap equip is a review
  convenience, not an approved replacement for native item interactions.
- Right phone starts with the tray open. Try Mark all as read, Clear all, Undo,
  opening an update, or bell → Home/Adventure Log → bell.
- “Reset sample notifications”, outside the depicted app, restores the three
  examples. It is a review control, not proposed player UI.
- Sample read/cleared state persists in this page's browser storage. These
  numbers, workout names, timestamps and notifications are fixtures. There
  are no API calls or reads/writes of the player's actual data.

Other tab backgrounds are context previews, not a proposal to redesign Skills,
Settings, Quests or the workout detail screen. The closed Map stays disabled.
Both mockups preserve the released navigation order from
`Apps/Shared/Orchestration/ShellDestination.swift`: Skills, Quests, Inventory,
Equipment across the top; **Map, Home, Log, Settings** across the bottom.
The earlier Home/Map reversal was a mockup error, corrected after Ollie's review.
Equipment uses the existing eleven-socket arrangement. The tray overlays the
game area while leaving the phone's system status area unobstructed.

## Verification

Browser interaction checks cover:

- Three entries remain after Mark all as read, including a page reload.
- Clear all leaves zero notifications but retains both sample workouts.
- Undo restores the entries; a cleared tray remains cleared after reload.
- Opening the upper-body update shows its workout, reduces unread count from
  two to one, and retains all three entries when the tray is reopened.
- The bell is available on Home and Adventure Log and absent on Inventory,
  Equipment, Skills, Quests and Settings. Map remains locked. Moving between
  the two supported tabs retains the same notification entries.
- All 15 skill assets and the equipment socket artwork load.
- Equipment → Unequip → Inventory changes occupancy from one to two of 28.
  Equipping removes the weapon and returns occupancy to one.
- Dragging currency from slot one to slot eight moves it without changing
  count or capacity. Its position survives a page reload.
- Dragging currency onto the unequipped weapon swaps slots; both items remain
  in the inventory. Changing the preview from 15 coins to 16 keeps that position.
- The top-right bell opens and closes the panel, which is verified below
  the bell. All three entries and the unread count survive dismissal. The
  bell remains interactive outside the disabled background. Escape remains
  available. The previous bottom-tray drag gesture has been removed.
- Dropping outside the grid cancels without changing positions or leaving a
  floating item. Tapping the weapon after dragging still equips it correctly.
- No broken images in the tested views. JavaScript parses successfully.
- Inventory, populated/read/empty tray states are visually inspected.

These are prototype checks, not native SwiftUI tests. No production or phone
deployment has been made. The remaining decisions are final panel styling, later pouch thresholds
and zero-balance treatment. Home and Adventure Log access is settled.

Roadmap: sh-inventory-notifications-review. Claude Artifact publishing is not
available in this session; the required graph and generated master Pages mirror
are published through the repository script.
