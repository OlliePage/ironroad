# inventory

The bag item menu's spoken row label. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`BagItemMenuSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `PhoneBagItemMenu.Row.accessibilityLabel` | Named the item in each menu verb: "Rub Greater Lamp", "Examine Greater Lamp", "Cancel". The `itemName` field it read stays on `Row`, now unread. | `Apps/iOS/PhoneInventoryScreen.swift:486` | 227d8c88 | Inventory, item menu |
| Menu row modifier | Attached the label to the row button. | `Apps/iOS/PhoneInventoryScreen.swift:636` | 227d8c88 | Inventory, item menu |
