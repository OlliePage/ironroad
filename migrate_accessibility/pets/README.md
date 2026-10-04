# pets

The Pets tab's spoken card label. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`PetCardSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `PetCollection.Card.accessibilityLabel(foundOn:)` | Said "Chest pet, found 1 September 2026, active", or "Forearms pet, not found yet, 23% by now". The visible `name` and `status` stay. | `Apps/Shared/Orchestration/PetCollection.swift:24-30` | 227d8c88 | Pets tab, card grid |
| Pet card modifier | Attached the label to the card. | `Apps/iOS/PhonePetsScreen.swift:20` | 227d8c88 | Pets tab, card grid |
