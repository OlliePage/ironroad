# inventory

The bag item menu's spoken row label. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`BagItemMenuSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `PhoneBagItemMenu.Row.accessibilityLabel` | Named the item in each menu verb: "Rub Greater Lamp", "Examine Greater Lamp", "Cancel". The `itemName` field it read stays on `Row`, now unread. | `Apps/iOS/PhoneInventoryScreen.swift:486` | 227d8c88 | Inventory, item menu |
| Menu row modifier | Attached the label to the row button. | `Apps/iOS/PhoneInventoryScreen.swift:636` | 227d8c88 | Inventory, item menu |

Also, from the iPhone screens (task 5): Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `InventoryEquipmentSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Slot label, move and menu actions, headers, hidden art | Read each bag slot ("Slot 3, Greater Lamp, 2"), offered VoiceOver actions to pick up, cancel, place, equip, drop, examine, read, open and rub, and hid the art. `accessibleMoveID` held the picked-up item for that move and is gone with it. | `Apps/iOS/PhoneInventoryScreen.swift:29, 104, 115, 127, 221, 240, 249, 299-301, 320-321, 328-331, 333-335, 357-373, 609, 617` | dbeb4424 | Inventory |
| Item art hidden, title header | Hid the art and marked the title as a header. | `Apps/iOS/PhoneBagItemDetail.swift:19, 40` | dbeb4424 | Bag item detail |
| Clue scroll modal, hint and escape actions | Marked the scroll as a modal, hinted "Tap to close" and offered Close and Escape actions. | `Apps/iOS/PhoneClueScrollViews.swift:20, 56, 83, 99-103` | dbeb4424 | Clue scroll |
| Equipment labels, worn slot action, avatar label, bonus rows, Reduce Motion animator refresh | Described worn equipment ("One of eleven slots equipped"), each worn slot with an Unequip action, the avatar, and each skill bonus row; `equipmentAccessibilityLabel`, `accessibilityLabel` and `bonusAccessibilityLabel` built them. Reduce Motion re-configured the avatar animator. | `Apps/iOS/PhoneEquipmentScreen.swift:49, 82-83, 86-92, 227-232, 247, 289, 317-318, 367, 377, 398-404, 439, 462, 532-539, 542-547, 551, 597-598, 616-621, 659, 666, 708-713, 728, 742, 779` | dbeb4424 | Equipment |
| Decorative surfaces hidden | Hid the rail, pillar, bevel and mottle decoration. | `Apps/iOS/EquipmentSurfacePrimitives.swift:77, 215, 368, 443` | dbeb4424 | Equipment surfaces |
| Lamp sheet grouping | Combined the sheet's summary. | `Apps/iOS/PhoneLampSpendSheet.swift:124` | dbeb4424 | Lamp spend sheet |
