# fights

The fight intent panel's spoken line. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`FightIntentSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `FightCopy.IntentText.accessibilityLabel` and the `spoken(_:)` joiner | Read the panel as one line: "Intent: heavy attack. Hammerfall. Big damage, unless blocked. The Anvil rears up.", or "Intent: staggered, it makes no move." The visible text (`visibleText`) is unchanged. | `Apps/Shared/Orchestration/FightCopy.swift:44, 58-60, 65, 71, 77` | 227d8c88 | Fight screen, intent panel |
| Panel modifier | Attached the line to the panel. | `Apps/iOS/Fight/FightIntentPanel.swift:48` | 227d8c88 | Fight screen, intent panel |

Tests changed: the four label assertions in `FightCopyTests` went, and `intentHasNoNumbers` now checks only the
visible text. The rule it enforced (no number in the intent panel) still holds for what is shown.
