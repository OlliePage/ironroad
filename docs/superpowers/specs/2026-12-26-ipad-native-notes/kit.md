# Inventory and Worn Equipment on iPad

Read from master at `cb8044f44` on 26 Dec 2026. Paths are relative to `/Users/olliepage/Developer/ironroad`. Everything about today's screens is read from the code. Everything about how it will behave on an iPad is worked out from the code and has not been run on one. Points marked "not tested" need a look on a device or simulator.

Short names used below:

| Short name | File |
| --- | --- |
| root | `Apps/iOS/PhoneRootScreen.swift` |
| bag | `Apps/iOS/PhoneInventoryScreen.swift` |
| worn | `Apps/iOS/PhoneEquipmentScreen.swift` |
| shell | `Apps/iOS/WorldMap/PhoneShellOverlay.swift` |
| ritual | `Apps/iOS/LampRitual/` |

## Contents

1. The recommended page: bag, body and item together
2. Inventory grid
3. Item menu
4. Item detail (two versions)
5. More items list
6. Clue scroll
7. Clue casket
8. Interrupted lamp and interrupted mix
9. Lamp ritual
10. Worn Equipment
11. Kinetics forge
12. Item found
13. Shared pieces: toast, connect prompt, alerts
14. Server calls and refusals
15. Launch arguments
16. Problems
17. Tests and rules to respect
18. Questions for the owner

---

## 1. The recommended page: bag, body and item together

At 700 pt of window width and above, the Inventory tab and the Equipment tab open the same page, the "kit page". It holds three parts:

- **Bag**: the 28 slots, 4 across and 7 down.
- **Body**: EQUIPMENT BONUSES, then the 11 worn sockets on their woven rails.
- **Item**: the chosen thing, with its picture, its words and its buttons.

Below 700 pt both tabs keep today's separate iPhone screens, unchanged.

### 1.1 Why the bag stays 4 by 7

A saved place is a slot number from 0 to 27 (`InventoryArrangement`, `Apps/Shared/Orchestration/InventoryArrangement.swift:5`) and is shared with the Watch and the iPhone. A grid of 7 by 4 would keep the numbers but move every item to a different row and column, so the bag would look rearranged each time the player changed device. Keep 4 columns. Make the cells square instead of stretching them.

### 1.2 Sizes

"Page" is the area right of the rail. Allow 18 pt padding at each side and about 56 pt at the top for the title and resource strip.

| Page | Arrangement | Bag | Bag cell, gap | Body | Socket | Item |
| --- | --- | --- | --- | --- | --- | --- |
| 13" landscape, 1270 x 960 | three side by side, gaps 20 | 424 wide | 100, 8 | 440 wide | 88 | 330 wide, full height |
| 11" landscape, 1100 x 760 | three side by side, gaps 16 | 336 wide | 78, 8 | 380 wide | 76 | about 316 wide, full height |
| 13" portrait, 930 x 1300 | bag and body on top, item beneath | 424 wide | 100, 8 | 440 wide | 88 | full width, about 360 high |
| 11" portrait, 730 x 1130 | same | 340 wide | 79, 8 | 346 wide | 70 | full width, about 330 high |
| mini portrait, 640 x 1060 | same | 300 wide | 69, 8 | 300 wide | 60 | full width, about 340 high |
| 700 pt window, page about 600 | same | 284 wide | 65, 8 | 284 wide | 60 | full width, what is left |

Rules behind the table, so any width works:

- Three side by side when the page is 1000 pt wide or more. Otherwise two on top and the item beneath.
- Bag cell = the smaller of (bag width - 24) / 4 and (height available to the bag - 92 - 48) / 7. The 92 is the notice strip (44 + 8) and the count line (32 + 8). The 48 is six gaps. Never below 30, which is the iPhone's floor (bag:119).
- Bag height in full = 7 cells + 48 + 92. That is 840 in 13" landscape and 686 in 11" landscape (704 available).
- Body lattice height = width x 1.105, the iPhone's own proportion (worn:32). At 440 wide that is 486 high. EQUIPMENT BONUSES above it takes about 150.
- The lattice needs about 273 pt of width before the cape, neck and ammunition sockets touch at 60 pt.

### 1.3 What each part shows

**Bag**
- The grid.
- A 44 pt notice strip that is always reserved, blank when there is nothing to say. Today it appears and shrinks every row by about 7 pt (bag:118-119).
- "`<n>` OF 28 SLOTS USED" with the hairline above.
- The three occasional links under it: "Retry interrupted mix", "Finish an interrupted lamp rub", "More items (`<n>`)".

**Body**
- EQUIPMENT BONUSES block, same words and order as today, then the lattice. This keeps the iPhone's order.
- Centre the lattice in the height left over.

**Item**
- The picture, words and facts of the chosen thing (section 4), then its verbs as buttons.
- This is the only part that scrolls. In portrait: picture on the left (about 200 pt), words and buttons on the right.

Nothing on the page pulls to refresh. A downward drag is how a finger moves an item, so a refresh gesture would fight it. The code already says so for the bag (bag:121). Refresh when the page opens, and on Cmd-R.

### 1.4 What a tap does

| Tap on | Result on the kit page |
| --- | --- |
| A wearable, lamp, drink, ingredient or Barbell in the bag | Selects it. Gold outline on the slot. Item part shows its detail and its verbs as buttons. |
| Any other stack | Selects it. Item part shows its detail, no buttons. |
| Kinetics (the pouch) | Nothing, as today. |
| Clue scroll | Selects it. The parchment opens in the item part (see question 3). |
| Clue casket | The sealed chest opens over the body and item parts. The bag stays in view, so the player sees the items land. |
| An empty bag slot | Nothing. While choosing the second ingredient: "Nothing interesting happens.", as today. |
| A worn piece | Question 2. Recommended: selects it, and the item part shows its detail with one button to take it off. That button needs a word the app does not have. Without that word, keep today's tap, which takes it off at once. |
| An empty socket | Nothing, as today. |

Verbs as buttons, in the menu's order: "Wield" or "Wear", "Rub", "Drink", "Use", "Drop". Leave out "Examine", because the item part is what Examine shows. Leave out "Cancel", because nothing is open to cancel.

Secondary click or a long press on a slot opens the existing menu (section 3), kept within the bag's width.

**Default selection.** On first opening, select the first slot in order that holds something other than Kinetics, a clue scroll or a casket. Selecting only shows words, so it changes nothing on the server. If the bag has nothing else, the item part stays empty; do not write a new instruction to fill it. Keep the selection when the player leaves and returns. If the selected thing goes (worn, dropped, used up), select what is now in that slot, else show nothing. After wearing something, keep showing it, now as a worn piece.

### 1.5 Dragging from bag to body

What the player sees:

1. The finger or pointer moves 4 pt on an item and it lifts, as today.
2. If it can be worn, the one socket it fits gets a gold outline.
3. Dropping it anywhere on the body part puts it on. The player need not hit the socket.
4. It sits dimmed at 45% in the socket until the server answers, then becomes solid.
5. If the server says no, it goes back to its slot and the existing alert "Kit not changed" shows the server's sentence.
6. Something that cannot be worn springs back. No message.
7. Dropping on another bag slot swaps the two, as today.
8. Dragging a worn piece to the bag takes it off.

What it needs:

- **Extend the existing gesture. Do not use the system drag (`.draggable`).** On iPad the system drag starts with a long press (general knowledge, not tested here). Today's starts after 4 pt (bag:433-452) and a UI test checks that it is immediate.
- **One coordinate space for the whole page.** Today it is `phone.inventory.bag`, set on the bag alone (bag:169), and slots publish their frames through `InventorySlotFrames` (bag:604). Name one space on the page and have worn sockets publish frames the same way.
- **A drop target that is either a bag slot or a worn socket.** Today `targetedSlot` is an `Int?` (bag:53).
- **The lifted picture drawn over the whole page**, not over the bag (bag:171-179), or it will be hidden as it crosses to the body.
- **The socket an item fits:** `BagWearAction.action(for:)` (`Apps/Shared/Orchestration/BagInventoryProjection.swift:66`) returns the single slot, or nil. A Barbell copy always goes to the weapon socket.
- **The call:** bag kit uses `onWear(itemID, slot)`, which is root `changeKit` (root:1327). A Barbell copy uses `viewModel.equip(copyID:)`.
- **Taking off:** `onTakeOff(slot)` for bag kit, `viewModel.unequip(slot: .weapon)` for the Barbell (worn:109-117).
- **One change at a time.** Refuse to lift for wearing while `viewModel.isUpdating` or `bagStore.isUpdating` is true. Swapping places is local and may continue.
- **A gesture on worn sockets.** They have only a tap today (worn:540-543).

**Where a piece taken off lands.** Today `InventoryArrangement.reconcile` puts it in the first empty slot (line 18). To land where it was dropped, add a small pure function beside `replaceAfterMix` (line 64) that names the wanted slot. To swap a worn piece with the one replacing it, use the same function with the slot just emptied. If neither is built, the first empty slot is acceptable.

**A worn piece the change pushes off.** The server may take off other pieces in the same change (section 14.3). The page must redraw from the answer and not assume that only one socket changed.

**Do not add** dragging an item off the page to drop it, or dragging one ingredient on to another to mix. Dragging within the bag already means swap. Mixing stays on Use.

### 1.6 How the two tabs behave

- Both stay on the rail: "INVENTORY" and "EQUIPMENT". This keeps the iPhone's names and icons (question 1).
- Both open the same page. Only the bronze outline and the page title differ: "INVENTORY" or "WORN EQUIPMENT".
- Moving between them keeps the selection, a half-chosen mix, an open menu and an open casket.
- Three places in root treat them as separate and must treat them as one at iPad width:
  - `isActive` is true only for `.inventory` (root:1280). When it turns false the bag clears the menu, a pending drop, the parchment, the mix and the notice (bag:319-325).
  - Leaving `.inventory` forgets a refused mix (root:509).
  - Opening `.inventory` refreshes bag, clues, equipment and skills (root:510-517). Opening `.wornEquipment` refreshes nothing.
- Today, pressing the tab that is already open closes the panel (`ShellOverlayPresentation.select`). Pressing EQUIPMENT while INVENTORY is outlined must move the outline and not close anything.

### 1.7 Keyboard and pointer

- Arrow keys move the selection round the bag.
- Return does the first verb shown.
- Escape closes the menu, or stops choosing a second ingredient.
- Cmd-R refreshes.
- The pointer outlines the slot beneath it.

None of this is accessibility work, which the house rule forbids.

### 1.8 State to lift out of the views

The bag keeps its whole state in private `@State` (bag:40-60). If the window crosses 700 pt and the shell swaps, SwiftUI builds a new view and all of it goes. Move it to one model owned by root:

- the selection (new), `menuIndex`, `mixingFrom`, `bagNotice`
- `mixIsUpdating` and `mixGeneration`
- `casket`, `readingClueID`, `rubbingLamp`, `selectedBagItem`, `examinedCopyID`, `showsOverflow`, `showsLampRecovery`
- `pendingDrop`, `wearNotice`, and worn's `takeOffNotice`
- from the lamp ritual: its phase, quantity and reveal bar

What must not be lost: a chest being opened, a lamp being rubbed (the request is already sent), and the second-ingredient choice.

Map at the change of width: with an item selected, going narrow shows the bag with nothing open. A casket, parchment or lamp ritual stays open in its iPhone form.

### 1.9 Code and effort

**Effort: L.** Reusable as they are:

- `PhoneBagItemDetail(embedded: true)` (`Apps/iOS/PhoneBagItemDetail.swift:23`)
- `PhoneBagItemMenu` rows and placement (bag:615)
- `EquipmentRailLayer` (`Apps/iOS/EquipmentSurfacePrimitives.swift:67`)
- `WornLoadout` (`Apps/Shared/Orchestration/WornLoadout.swift`)
- every store: `PhoneEquipmentViewModel`, `PhoneBagStore`, `PhoneClueScrollStore`, `PhoneLampSpendBook`
- the server, unchanged

To extract or make visible:

- the grid and its gesture from `PhoneInventoryScreen`
- `PhoneWornSlot`, `PhoneWornSlotCard`, `PhoneEquipmentBonusSummary`, `PhoneEquipmentItemPanel` (all private in worn)

New: the page layout, the shared model, the wider drop target, and a DEBUG sample with worn kit where wearing works (section 15).

---

## 2. Inventory grid

**1. What and where.** Player name "Inventory". `PhoneInventoryScreen`, bag:4. Built at root:1276-1306 in a NavigationStack with its bar hidden. Reached from the Inventory tab, from the Kinetics figure in the resource pill (root:715), and from two actions on a workout result (root:1105-1110).

**2. What it shows, top to bottom.**

- Panel title "INVENTORY" (drawn by the shell, 23 pt).
- 28 slots, 4 across and 7 down, 6 pt apart. No numbers, no headings. Each is a rounded cell with a thin outline.
- In a slot:

| Thing | Picture | Extra |
| --- | --- | --- |
| Kinetics | Pouch or coins; the picture changes with the balance at 1, 3, 15, 59, 249 and above | Count at top left, 17 pt, shortened as "10k" or "1m" |
| Ironbound Barbell | One slot per copy owned | None |
| Bag stack | The item | Count at bottom right on a dark plate when more than 1 |
| Clue scroll | A rolled scroll with a red seal | None |
| Clue casket | A chest | None; 45% while being opened |
| Placed, not yet read | The item at 45% | None |

- A 44 pt strip, only when needed. Either:
  - "Use `<item>` with…" on the left and "Cancel" on the right, or
  - the last result, for example "You stir the salts into the whey shake.", "Nothing interesting happens.", "Your next lifting XP is 10% higher."
- "`<n>` OF 28 SLOTS USED", gold, 18 pt, with a hairline above.
- If not connected: the connect prompt (section 13). If the equipment read failed: its sentence.
- At the foot, only when needed, as text links 44 pt high:
  - "Retry interrupted mix" (gold)
  - "Finish an interrupted lamp rub" (gold)
  - "More items (`<n>`)" (cream), when there are more than 28 things

States:

- **Empty:** 28 empty cells and "0 OF 28 SLOTS USED". No other words.
- **Loading:** no spinner. The last saved bag shows.
- **Bag read failed:** the last saved bag shows. The store holds "Your inventory couldn't refresh. Check the connection and try again." but this screen never shows it.
- **Refusal:** alert titled "Kit not changed", the server's sentence, "OK" (bag:161-165).

Gestures:

- **Tap** (bag:415-430): scroll opens the parchment. Casket opens the sealed chest. Lamp, wearable, drink, ingredient and Barbell open the menu. Other stacks open the detail sheet. Kinetics does nothing.
- **Drag** (bag:433-452): starts after 4 pt and swaps two slots. Saved on the device and sent to the Watch. Letting go outside the grid cancels.

**3. What makes it iPhone-shaped.**

- Four flexible columns fill the page's width (bag:122). On a 1270 pt page a slot is about 310 x 117.
- Row height is the panel's height less fixed allowances, divided by 7 (bag:118-119), so it changes when the strip appears.
- Three sheets (bag:237, 246, 255), one full-screen cover (247), one pushed page (341), one dialog on the whole screen (344).
- The menu is as wide as its container (bag:743 onwards).
- All state is private to the view (bag:40-60).
- The bottom links are a safe-area inset (bag:208-233), which on iPad would run the width of the page.

**4. iPad layout.** Section 1. The bag is the left part, square cells of 65 to 100 pt.

**5. Code and effort.** Section 1.9. L, shared with Worn Equipment.

**6. Launch arguments.** Fullest sample, 13 slots filled:

`--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory --ironroad-review-art-slots`

Without the last argument: Kinetics and one Barbell only.

**Picture warning.** A picture of Inventory from an October audit build, used while drawing, shows a "Finds" link and plain boxes for unknown items. The current screen has no "Finds" link. Do not draw it.

---

## 3. Item menu

**1. What and where.** A stone popup that comes out of a tapped slot. `BagItemContextMenuView` bag:778, rows and placement `PhoneBagItemMenu` bag:615-773.

**2. What it shows.** The item's name in gold (17 pt) as a heading, then rows in cream (19 pt), each 44 pt high with a dark line above:

| Item | Rows |
| --- | --- |
| Barbell | "Wield", "Drop", "Examine", "Cancel" |
| Weapon from the bag | "Wield", "Examine", "Cancel" |
| Other wearable | "Wear", "Examine", "Cancel" |
| Lamp | "Rub", "Examine", "Cancel" |
| Drink | "Drink", then "Use" if it is also an ingredient, "Examine", "Cancel" |
| Ingredient | "Use", "Examine", "Cancel" |

- A small notch points at the item. Tapping anywhere else closes it.
- Rows that change something dim to 45% while a change is in progress.
- "Drink" and "Use" appear only when the server says mixing is on.
- Only a Barbell copy can be dropped. "Drop" asks first: "Drop the `<name>`?", "You can find another, but this one is gone.", "Drop", "Keep".

**3. iPhone-shaped.** It fills the container's width, 200 pt when beside an item. The Drop dialog hangs off the whole screen (bag:344-360). On iPad such a dialog becomes a popover pointing at whatever it is attached to, and the system usually hides its Cancel button, so "Keep" may not appear (not tested).

**4. iPad layout.** The verbs become buttons in the item part. The menu stays for secondary click and long press, no wider than the bag. "Drop" asks in an alert, or in a popover attached to the Drop button, with both "Drop" and "Keep" visible.

**5. Code and effort.** S. Placement already takes a container size. Row and placement functions are tested in `AppsTests/iOS/PhoneBagItemMenuTests.swift`, which copies the slot frame formula, so change that test with the grid.

**6. Launch arguments.** Same as section 2, then tap a slot. For "Drink" and "Use" use the mixing sample in section 15.

---

## 4. Item detail

There are two, and they look different.

### 4a. Bag stack: `PhoneBagItemDetail`, `Apps/iOS/PhoneBagItemDetail.swift:23`

**1. Reached** by tapping a stack with no menu, by "Examine", or from More items.

**2. Shows,** centred, 24 pt apart, on the dark background:

- Sheet title "Inventory" and "Done" (not when embedded)
- The name, large bold system serif
- The picture, 240 pt high
- "Quantity: `<n>`"
- The examine sentence
- Facts, one per line, where there are any: "+4% XP from every lift", "+3 defence", "`<Move>`: `<n>` power", "Requires any lifting skill at level `<n>` to equip", "Head slot"; for a drink "Drink it and your next lifting XP is 10% higher."
- "Cosmetic", for Roadwarden's Boots only

### 4b. Barbell copy: `PhoneInventoryItemDetail`, worn:123, with `PhoneEquipmentItemPanel`, worn:649

**1. Reached** by "Examine" on a Barbell, or from More items. A pushed page with the shell's "Back".

**2. Shows** one stone panel with a bronze border (green when worn):

- Picture 82 x 82 on the left
- On the right: "IRONBOUND BARBELL" in gold with the rarity in small capitals beside it, its bonus in green capitals, then its lore in grey
- No buttons
- The equipment error or the connect prompt beneath, if either applies

**3. iPhone-shaped.** One is a sheet and the other a pushed page, each filling the screen for a few lines of text.

**4. iPad layout.** Both sit in the item part and no longer open anything. Use one look: the stone panel, with the picture larger (about 160 to 200 pt) and the house typeface. Keep each one's words exactly. Changing the serif name to the house face is a change of look, not of words. Below the words, the verbs from section 3 as buttons.

**5. Code and effort.** S on its own. Part of the L in section 1.9. `embedded: true` already removes the sheet's own title and Done.

**6. Launch arguments.** Section 2, then tap a slot.

---

## 5. More items list

**1. What and where.** Titled "Inventory", from the link "More items (`<n>`)". A sheet at bag:255-296.

**2. Shows** "Done" and a plain system list with 48 pt pictures, a name and a chevron:

- every unworn Barbell copy
- every bag stack as "`<name>` × `<n>`"
- every clue, "Clue scroll, 1 of 3" or "Clue casket, ready to open" (no chevron, not tappable)

It lists **everything**, not only what did not fit. A row opens the detail. Things past the 28th have no slot, so they cannot be worn, rubbed, drunk or used from here.

**3. iPhone-shaped.** A sheet with a pushed page inside it.

**4. iPad layout.** The list opens in the item part with "Back" in the shell's style. A row shows that item's detail in the same place, with its verbs. That also lets the player act on things past the 28th. This is a small gain in reach and uses only existing verbs and calls, but it is a change in behaviour, so name it when the design is shown. Do not add a fifth column or a second page to the bag.

**5. Code and effort.** S.

**6. Launch arguments.** None. No sample has more than 28 things.

---

## 6. Clue scroll

**1. What and where.** `PhoneClueScrollParchment`, `Apps/iOS/PhoneClueScrollViews.swift:40`. Tap a clue scroll in the bag. Placed over the grid at bag:202-206.

**2. Shows** the bag dimmed by 55% black and one sheet of parchment, at most 420 pt wide:

- "Clue scroll" in blue, 21 pt
- the clue, 22 pt
- the skills it counts, if any, 16 pt
- progress such as "1 of 3", 20 pt, with an 8 pt bar
- "Judged on your next qualifying session.", 16 pt

No buttons. Tap anywhere to close.

**3. iPhone-shaped.** Little. It is limited to 420 pt already. It covers the bag because there was nowhere else.

**4. iPad layout.** The same parchment in the item part, at its own width, with the bag undimmed. In 11" landscape the part is about 316 pt wide, so the clue wraps more; let it scroll. The owner's decision of 14 Sep 2026 says it is laid open "over the bag" and closes on a tap anywhere, so this needs his word (question 3). If he prefers it over the bag, keep it at 420 pt, centred on the bag part.

**5. Code and effort.** S.

**6. Launch arguments.** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory --ironroad-review-art-slots`, then tap the scroll.

---

## 7. Clue casket

**1. What and where.** Titled "Clue scroll". `.sealedRewardDetail` at bag:235, `PhoneSealedRewardPanel` and `PhoneSealedRewardPage` in `Apps/iOS/PhoneSealedRewardPanel.swift:55, 107`, `PhoneSealedRewardView` in `Apps/iOS/PhoneSealedRewardView.swift:47`. Tap a casket in the bag.

**2. Shows,** in place of the bag, under the shell's "Back":

- Heading "CLUE CASKET" and the chest, up to 260 pt
- **Sealed:** "Sealed. Tap to open." and the button "OPEN"
- **Opening:** "Opening…"
- **Opened:** "Opened"; the items rise out one at a time with name in capitals, "× `<n>`", and a "NEW" badge on a first find; "Added to your inventory."; the button "TAKE ALL"
- **Failed:** "Still sealed" and the reason
- A small drop shows a plain list headed "ITEMS FOUND" instead of the chest

**3. iPhone-shaped.**

- It takes over the whole panel, so the bag the items go into is hidden.
- Its column is limited to 620 pt already.
- Its bottom padding clears the floating resource pill (`PhoneSealedRewardPanel.swift:142`), which the iPad shell does not have.

**4. iPad layout.** Open it over the body and item parts and leave the bag in view. In landscape that gives about 790 pt on the 13" and 712 pt on the 11", enough for its 620 pt column. In portrait the body is only 300 to 440 pt wide, so cover the body and the item part beneath it, or cover the whole page if the chest is cramped. Do not let the bag be dragged while the chest is opening. The workout result uses the same chest, so agree the size with whoever has that screen.

**5. Code and effort.** S to M. Take the bottom padding from the shell. `inFrameDetail` (`Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift:104-151`) covers its whole host, so attach it to the right-hand parts and not the page. Opening must survive a change of width (section 1.8).

**6. Launch arguments.** Sealed: as section 6, then tap the casket. One that opens: add `--ironroad-review-casket-opens`. The chest alone: `--ironroad-sealed-reward-review`.

---

## 8. Interrupted lamp and interrupted mix

**1. What and where.** For a rub or a mix whose answer never arrived.

- Lamp: link "Finish an interrupted lamp rub", sheet at bag:237-245, `PhoneLampRecoveryPanel` in `Apps/iOS/PhoneLampSpendSheet.swift:6`.
- Mix: link "Retry interrupted mix". No screen; the result goes in the strip.

**2. The lamp sheet shows:**

- "Interrupted lamp" and "Done"
- "Unfinished lamp spend"
- "`<n>` × `<lamp>` · `<Skill>`"
- "Check the earlier result, even if no lamps remain in your inventory."
- "Check result", and while waiting "Checking lamp result…"
- the result or error, and "Try loading recovery" when the saved request cannot be read

**3. iPhone-shaped.** A sheet for five lines.

**4. iPad layout.** Show the same panel in the item part. Both links stay under the bag.

**5. Code and effort.** S.

**6. Launch arguments.** None.

---

## 9. Lamp ritual

**1. What and where.** `PhoneLampRitualScreen`, `Apps/iOS/LampRitual/PhoneLampRitualScreen.swift:4` ("Screen" below). A full-screen cover from "Rub" (bag:247-254). Phases are `choosing`, `selected`, `applying`, `revealing`, `result`, `failed` (`Apps/Shared/Orchestration/LampRitualFlow.swift:3`).

**2. What it shows.**

*Choosing*
- The lamp's name in gold (21 pt) at left, "Done" in a 67 x 34 capsule at right
- The lamp, about 260 x 162, glowing
- Chips "×1", "×2", "×3", "More", each 48 x 33. "More" becomes a stepper from ×4. Only as many as are held.
- "Where should the light go?" (26 pt)
- "Gold shows how far one lamp carries each skill", or "Gold shows how far `<n>` lamps carry each skill"
- All 15 skills, 3 across and 5 down, scrolling. Each tile is 104 high: name, icon 50 x 43, level, a green bar with the gain in gold, and "LEVEL UP" when it would gain a level. A skill that cannot take more is at 50%.

*Reading levels:* "Checking your current levels…"

*Levels unknown:* "Couldn't read your current levels, so nothing can be rubbed yet. Check the connection and try again." and "Try again"

*Selected*
- The question goes, and the grid shows only the chosen tile's row
- A drawer at the foot: a grab handle, the skill's icon and name (27 pt gold), "One Lesser Lamp: +`<n>` XP," and "enough to reach level `<m>`", a bar with the two levels at its ends and a star, and the button "Hold to rub"
- The button needs a press of 1 second. Sliding 24 pt off it cancels.
- Tap the handle or drag down to close the drawer

*Reveal,* 3 seconds, tap to skip: gold light, the lamp, "+`<n>` XP" counting up, and the skill's card. After 1.5 seconds more without an answer: "Waiting for the road to answer…"

*Result*
- The lamp and the XP stay. The skill's card shrinks and moves left.
- "Your earlier rub had landed." when it was a repeat
- "`<Skill>` level `<n>`!", "`<Skill>`" or "`<Skill>` is now level `<n>`"
- A bar between "Level `<n>`" and "Level `<n+1>`", and a line of congratulations
- "Use another lamp (`<n>` left)" and "Back to inventory", each 342 wide

*Failed:* the lamp, a message box and one button.

| Message | Button |
| --- | --- |
| "The light didn't reach the road. Your lamp is safe; try again." | "Try again" |
| "Nothing was rubbed: your inventory or the skill has changed. Check them and choose again." | "Try again" |
| "To rub lamps, reconnect with a full setup code in Settings → Connection." | "Try again" |
| "The earlier rub is not confirmed. Check its result before rubbing more lamps." | "Check result" |
| "The earlier rub is not confirmed. To check its result, reconnect with a full setup code in Settings → Connection." | "Check result" |
| "Lamp recovery could not be saved or read. No new lamps will be rubbed. Try loading recovery again." | "Load recovery again" |

**3. What makes it iPhone-shaped.**

- Reveal and result are placed on a 402 x 874 drawing, stretched separately across and down while each piece keeps its size: `PhoneLampRitualReveal.swift:56`, `PhoneLampRitualResult.swift:31`, `PhoneLampRitualStageViews.swift:34`. In landscape the card and the XP end up about 630 pt apart.
- The stone plate (`LampRitualStone`, 851 x 1849) and the light (`LampRitualRewardLight`, 851 x 1849) are tall pictures stretched to the window (`PhoneLampRitualStyle.swift:283-288`). There is no landscape art.
- Tiles are flexible (Screen:268), so in landscape each is about 440 wide by 104 high.
- The drawer and its hold button run the full width (Screen:216, `PhoneLampRitualDrawer.swift:121-157`).

**4. iPad layout.**

*Landscape:* two parts.

- Left: the stone plate at its own proportion, never stretched. About 430 pt wide on the 13" and 372 on the 11". On it: the lamp's name, the lamp, the chips, and at its foot the panel that is the drawer today, with "Hold to rub". The panel is there once a skill is chosen; before that the question "Where should the light go?" and the line under it hold the place.
- Right: all 15 skills with no scrolling, 5 across and 3 down, tiles about 150 x 104. Choosing one gives it a gold outline and dims the others to 34%. Tapping another changes the choice with no need to close anything.
- The reveal and the result play on the plate at the 402 x 874 positions, scaled once, by the plate's width. The chosen tile on the right shows the new level at the end.

*Portrait:* the 13" has the plate at about 430 with 3 columns beside it. The 11" has the plate at about 360 with 3 narrower columns. On narrower pages use today's single column, centred, at most 430 wide.

Show it inside the page, not as a cover, so the resource strip stays in view. The rail must not respond during `applying` and `revealing`. If that is hard to arrange, keep the cover and use the same two-part layout.

**5. Code and effort.** M. Scale by one factor. Give the plate a fixed proportion. Turn the drawer's content into a panel that both layouts use. Lift phase, quantity and reveal bar (section 1.8): a rub already sent must finish and show its result if the window is resized. `PhoneLampSpendBook` already saves an unfinished request, so a lost view never spends a lamp twice.

**6. Launch arguments.** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-inventory`. The bag has 3 Lesser and 5 Greater lamps. Tap one, then "Rub". Rubbing works in this sample.

---

## 10. Worn Equipment

**1. What and where.** Player name "Worn Equipment", tab label "EQUIPMENT". `PhoneEquipmentScreen`, worn:7. Built at root:1310-1315.

**2. What it shows, top to bottom.**

- Panel title "WORN EQUIPMENT"
- "EQUIPMENT BONUSES" (21 pt) with "NONE ACTIVE" or "`<n>` ACTIVE" at the right (10 pt), and a carved line beneath
- "DEFENCE `<n>`" (16 pt), only when above 0
- "SKILL XP BOOSTS" (16 pt)
- Rows (12 pt) such as "Lifting outfit +50% XP on every lift", or "No skill XP boosts equipped."
- Eleven stone sockets joined by woven rails. Positions as fractions of the lattice's width and height:

| Row | Sockets |
| --- | --- |
| 1, y 0.107 | head 0.50 |
| 2, y 0.299 | cape 0.28, neck 0.50, ammunition 0.72 |
| 3, y 0.489 | weapon 0.20, body 0.50, shield 0.80 |
| 4, y 0.686 | legs 0.50 |
| 5, y 0.882 | hands 0.20, feet 0.50, ring 0.80 |

- Rails join head-neck, cape-neck, neck-ammunition, neck-body, weapon-body, body-shield, weapon-hands, body-legs, shield-ring and legs-feet.
- An empty socket shows a grey picture of its kind. Slot names never appear as words.
- With a two-handed weapon on, an empty shield socket is darkened with a diagonal line. No words explain it.
- Under the lattice: the connect prompt, or the equipment error in red.
- Refusal: alert "Kit not changed", the sentence, "OK".
- Pull down to refresh equipment and bag.

**Tapping a worn piece takes it straight off.** No question, no detail, no word (worn:540-543). Tapping an empty socket does nothing.

There is no picture of the traveller here. The code has an unused summary card and avatar (`PhoneAdventurerSummaryCard`, worn:148 onwards, previews only). Do not design from it.

**3. What makes it iPhone-shaped.**

- The lattice is as wide as the page while its height stops at 358 and its sockets at 66 (worn:32-33, 59-62). On a 1270 pt page neighbouring sockets are about 380 pt apart on long rails.
- The bevel is drawn for sockets of 54 to 64 pt (`EquipmentSurfacePrimitives.swift:46`).
- The page scrolls and pulls to refresh, which would fight a downward drag.

**4. iPad layout.** The middle part of the kit page in landscape, the right half of the top row in portrait (section 1). Fix the lattice's proportion at width x 1.105 and let the socket be 20% of its width, from 60 to 88 pt. Bonus rows may go up to 14 pt, as there is room, but not bigger.

The grey slot pictures are 44, 88 and 132 px files. An iPad draws 2 px to the point, so a 66 pt picture in an 88 pt socket uses the 132 px file at exactly one to one. The system would pick the 88 px file and enlarge it by half. Add a 66 pt entry made from the existing 132 px file, or draw at 44 pt. No new art is needed.

**5. Code and effort.** L, shared with the bag. On its own, capping the lattice is S.

**6. Launch arguments.** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-equipped --ironroad-demo-equipment` shows the Barbell worn. No argument shows bag kit worn. For a picture of a shield and boots worn, see `design/reviews/2026-10-03-app-audit/after/PC10/equipment-worn-from-bag.jpg`, drawn by the test at `AppsTests/iOS/PhoneWorkoutHistoryPolicyTests.swift:106`.

---

## 11. Kinetics forge

**1. What and where.** "The Kinetic Forge". `PhoneKineticsForgeView`, `Apps/iOS/PhoneKineticsForgeView.swift:6`. Opens from a workout's result (`Apps/iOS/PhoneWorkoutOutcomeScreen.swift:254-256`), not from the bag. Whoever has the workout result should own the final layout.

**2. What it shows.** Bar title "The Kinetic Forge" with "Skip". Three stages:

- *Before:* "Your effort, ready to forge", "Workout complete", the XP (44 pt), "workout XP earned", a 3-column list of skills with "+`<n>`", the button "Forge your effort".
- *Forging,* up to about 9 seconds: "Effort, made metal", "At the forge", three hammer blows with a buzz each, a disabled button "Forging…".
- *After:* "Made to carry you" or "Every spark counts", "Workout complete", "+`<n>`" (58 pt), "Kinetics forged"; or "Effort carried forward" and "Nothing lost. Your next Kinetic is closer."; then "Your pouch" with "`<a>` → `<b>`", a bar, "`<n>` / 4,000 XP towards the next Kinetic", and "View rewards".

**3. iPhone-shaped.** Width stops at 480 and height is at least 700 (lines 30-31). Everything scales from a 402 pt wide drawing (94). Offsets are fixed (155, 168, 182). On iPad it is a phone-sized column in the middle of a dark screen.

**4. iPad layout.** Landscape: the anvil scene at the left, about 600 wide, with a column at the right for the title, the XP, the skills, then the result, the pouch and the button. The player reads the result beside the die and not over it. Portrait: one column about 600 wide.

**5. Code and effort.** M. The scene and the words are laid over one another today and must be split. The timing and blows can stay.

**6. Launch arguments.** `--ironroad-ui-smoke --ironroad-demo-forge`. To hold a moment add `--ironroad-forge-time 0`, `6.95`, `7.75` or `9.5`. For the result with no new Kinetic add `--ironroad-forge-carry-proof`.

Related: `KineticsWalletView` ("`<n>` Kinetics", a bar, "`<n>` / 4,000 XP") in `Apps/Shared/KineticsViews.swift` shows on iPhone only in the workout result's details.

---

## 12. Item found

**1. What and where.** "Item found". `PhoneEquipmentDiscoveryScreen`, `Apps/iOS/PhoneEquipmentDiscovery.swift:4`. A sheet opened from a notification, over any screen.

**2. Shows:** "Item found", "Done", "EQUIPMENT FOUND", the picture (210 pt), its rarity, name and facts, whether it is owned, any warning, "Equip", "Keep in inventory", "Reward recorded".

**3. iPhone-shaped.** Little. Its column stops at 620.

**4. iPad layout.** Keep it as a sheet. The iPad's default sheet suits it.

**5. Code and effort.** None, or S to check it.

**6. Launch arguments.** `--ironroad-equipment-discovery-proof`

---

## 13. Shared pieces

**Toast when something is put on.** `PhoneEquipmentToastOverlay`, `Apps/iOS/PhoneSmallCelebrationToast.swift:41`, placed at root:451-456 with 25 pt at each side. On iPad it would be about 1200 pt wide. Cap it at about 420 and centre it at the top of the page. The lamp ritual has its own, also full width (Screen:57-63). Effort S.

**Connect prompt.** `Apps/iOS/PhoneConnectPrompt.swift:7`: a padlock (64 pt), "NOT CONNECTED", the button "CONNECT". It stretches across the page. Show it once, in the item part, capped at about 330.

**Errors.** Bag refusals arrive in the alert "Kit not changed". Barbell failures go to `viewModel.errorMessage`, shown as text under the grid (bag:153-157) and again under the lattice (worn:68-79). On one page it would show twice. Show it once, under the body.

---

## 14. Server calls and refusals

All in `Sources/IronroadServer/WebhookRouter.swift`. Nothing needs changing on the server.

### 14.1 Bag kit: `PUT /bag/worn/:slot` (line 2261)

- Body `{"itemID": "<id>"}` to wear, `{"itemID": null}` to take off.
- Needs the write key. The answer is the whole bag, including what is worn.
- Client: `PhoneBagStore.wear` (line 172) and `wearAndCatchUp` (227), through root `changeKit` (1327).

| Status | Sentence shown |
| --- | --- |
| 404 | "No such slot." |
| 404 | "No such item." |
| 409 | "That item is not in your inventory." |
| 400 | "That item does not fit this slot." |
| 409 | "Needs `<Skill>` `<n>`." or "Needs level `<n>` in any lifting skill." |
| 503 | "The bag is temporarily unavailable." |
| No answer | "Couldn't change your kit. Try again." |

The level is judged on the best level ever reached, and only by the server. Do not grey out "Wear" on the device's own reckoning. The item's facts already say what it requires.

**Taking off is never refused for a full bag.** The server has no such rule. With 28 slots full, the piece goes into "More items".

### 14.2 The Barbell

- `GET /equipment`
- `PUT /equipment/slots/weapon` with `{itemID, copyID}` (line 1155); a null `itemID` takes it off. 404 if not owned, 400 if it does not match.
- `POST /equipment/copies/:copyID/discard` (line 1210) for "Drop". Repeating it is harmless.

### 14.3 What else comes off

| Put on | Also comes off | Where |
| --- | --- | --- |
| A weapon or shield from the bag | The Barbell | `Sources/IronroadPersistence/SQLiteFightStore.swift:527` |
| A two-handed weapon | The shield | :531 |
| A shield | A two-handed weapon | :534-537 |
| The Barbell | The bag weapon and the shield | `Sources/IronroadPersistence/SQLiteEquipmentStore.swift:91` |

The app already reads the other store after each of these (root:1327, root:795). On the kit page the player sees the second piece leave its socket and land in the bag.

### 14.4 The others

- `POST /bag/mix`: "You no longer have enough of those ingredients."
- `POST /bag/drink`:
  - "Drinking that does nothing, so it stays in your bag."
  - "Your next lifting XP is already 10% higher, so this one stays in your bag."
  - "Your bag does not hold that drink."
  - No answer: "Couldn't confirm the drink. Trying again is safe: the same one is never drunk twice."
- `POST /bag/lamps/spend`: the failures in section 9
- `GET /quests` and `GET /drops`: the clues and caskets
- `POST /drops/{workoutID}/open`: opens a casket. Repeating it is safe. 409 while the workout is still being worked out.

---

## 15. Launch arguments

DEBUG simulator build. All start with `--ironroad-ui-smoke` unless shown otherwise.

| To show | Arguments |
| --- | --- |
| Basic bag | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory` (balance from the environment variable `IRONROAD_REVIEW_BALANCE`, 8 if unset) |
| Fullest bag, scroll, sealed casket | the above plus `--ironroad-review-art-slots` |
| A casket that opens | the above plus `--ironroad-review-casket-opens` |
| Mixing and drinking | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory --ironroad-mixing-review` |
| Lamp ritual | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-inventory` |
| Worn Equipment, Barbell on | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-equipped --ironroad-demo-equipment` |
| Forge | `--ironroad-ui-smoke --ironroad-demo-forge` |
| The chest alone | `--ironroad-sealed-reward-review` |
| Item found | `--ironroad-equipment-discovery-proof` |

No sample exists for: bag kit worn, more than 28 things, an interrupted lamp or mix, not connected.

**Wearing does nothing in the samples.** `PhoneBagStore.wear` stops when it is a preview (`Apps/iOS/PhoneBagStore.swift:173`) and its sample bag has no worn list. Dragging to wear cannot be shown until a DEBUG sample has worn kit and answers locally, as the lamp sample does.

---

## 16. Problems

1. **Lamp reveal and result fly apart in landscape.** Across and down are stretched separately: `PhoneLampRitualReveal.swift:56`, `PhoneLampRitualResult.swift:31`, `PhoneLampRitualStageViews.swift:34`.
2. **Tall lamp art stretched to a wide window:** `PhoneLampRitualStyle.swift:283-288`.
3. **Worn sockets about 380 pt apart** on a wide page: worn:32-33, 59-62.
4. **Bag cells about 310 x 117** on a wide page, and every row changes height when the strip appears: bag:118-122.
5. **"Drop" may lose its "Keep" button** and point at the wrong place: bag:344-360. Not tested.
6. **A change of width loses the player's place,** including a chest being opened or a lamp being rubbed: bag:40-60.
7. **Moving between the two tabs counts as leaving:** root:509-517, 1280; bag:319-325.
8. **One tap removes a worn piece,** which clashes with tap-to-select beside it: worn:540-543.
9. **A Barbell error would show twice** on one page: bag:153-157, worn:68-79.
10. **The toast is about 1200 pt wide:** root:451-456.
11. **Bottom spacing assumes the floating pill:** `PhoneSealedRewardPanel.swift:142`; shell:217.
12. **Things past the 28th can only be looked at:** bag:255-296.
13. **Two item details in two styles** will share one place: `PhoneBagItemDetail.swift:50` onwards, worn:649.
14. **No sample shows worn bag kit or a working wear:** `PhoneBagStore.swift:103-115, 173`.
15. **Item pictures are not at whole multiples.** They are trimmed and fitted to 80% of the cell (`Apps/Shared/ItemSlotArtwork.swift:71-92`), on iPhone as well. They are 256, 512 and 768 px pictures drawn in a pixel style, so this is less visible than on true low-resolution art. Follow the iPhone here; hold the whole-multiple rule for the 44 px slot pictures.
16. **The app is built for iPhone only:** `project.yml:102` (`TARGETED_DEVICE_FAMILY: 1`), with orientations set for iPhone alone at line 101. For whoever has the shell.
17. **`ipad/now/20-inventory.jpg` is out of date** (section 2).

**The frame.** It works for this family, with one adjustment: two rail tabs leading to one page. The frame's rule that things pushed on iPhone sit side by side on iPad is what joins them.

---

## 17. Tests and rules to respect

- **No new sheets or covers.** `Tests/IronroadCoreTests/PresentationScanTests.swift` fails on any `.sheet(` or `.fullScreenCover(` not in `presentation-allowlist.txt`. A new entry "needs the owner's decision". Moving one of the bag's four to another file counts as new, so leave the iPhone's where they are and add none for iPad.
- **No accessibility code.** `NoAccessibilityScanTests` fails on it. Keep `.accessibilityIdentifier`.
- **Typeface.** `PlayerTypographyScanTests` with its allowlist. New words use `IronroadStyle` fonts.
- **Named rows.** `DeadButtonAreaScanTests` names two rows in `PhoneInventoryScreen.swift`. `ListLinkIndicatorScanTests` covers the More items list.
- **UI tests that touch this family:** `IronroadInventoryNotificationTests` (the drag starts at once; dragging down must not scroll), `IronroadUISmokeTests`, `IronroadMixingCaptureTests`, `IronroadLampRitualTests`, `IronroadPhoneFeedbackTests`.

Identifiers to keep:

- `phone.inventory.screen`, `.grid`, `.slot.<n>`, `.slot.<n>.content.<x>`, `.summary`, `.mix.selection`, `.mix.cancel`, `.mix.result`, `.mix.retry`, `.lamp-recovery`, `.clue-scroll`, `.casket`
- `phone.inventory.menu.use`, `.drink`, `.equip`, `.drop`, `.rub`, `.examine`, `.cancel`
- `phone.equipment.screen`, `.slot.<name>`, `.defence`, `.boost.<n>`, `.weapon.panel`
- `event.bag-item`, `event.bag-item.facts`, `phone.panel.back`, `phone.connect-prompt.action`
- `phone.lamp.ritual.*`, `phone.lamp.recovery*`, `phone.forge.*`, `kinetics.wallet`
- `phone.outcome.sealed-reward*`, `phone.outcome.reward-done`

---

## 18. Questions for the owner

1. **One page, two tabs?** On iPad the bag, the body and the chosen item share one page. Recommended: keep both INVENTORY and EQUIPMENT on the rail, both leading to it. The other choice is one tab, which would remove a name players know from the iPhone.
2. **Tapping a worn piece.** On iPhone it comes straight off. Recommended on iPad: show it in the item part with a button to take it off. That needs a word for the button, and the app has none. The other choice is to keep the iPhone's tap.
3. **The clue scroll.** The decision of 14 Sep 2026 opens it over the bag. On iPad it could open beside the bag. Recommended: beside it.
