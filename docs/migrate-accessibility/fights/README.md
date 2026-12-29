# fights

The fight intent panel's spoken line. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`FightIntentSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `FightCopy.IntentText.accessibilityLabel` and the `spoken(_:)` joiner | Read the panel as one line: "Intent: heavy attack. Hammerfall. Big damage, unless blocked. The Anvil rears up.", or "Intent: staggered, it makes no move." The visible text (`visibleText`) is unchanged. | `Apps/Shared/Orchestration/FightCopy.swift:44, 58-60, 65, 71, 77` | 227d8c88 | Fight screen, intent panel |
| Panel modifier | Attached the line to the panel. | `Apps/iOS/Fight/FightIntentPanel.swift:48` | 227d8c88 | Fight screen, intent panel |

Tests changed: the four label assertions in `FightCopyTests` went, and `intentHasNoNumbers` now checks only the
visible text. The rule it enforced (no number in the intent panel) still holds for what is shown.

## Fight screen (Task 4)

Everything the fight screen said aloud, plus its Reduce Motion switch. Stored in `FightScreenSpokenText.swift.txt`
(every removed line, grouped by file and original line). Line numbers are those before the removal, at commit
`058928c8`. The visible fight is unchanged.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| End turn label and hint | "End turn", "The enemy makes its move". | `Apps/iOS/Fight/FightActionRow.swift:24-25` | 3b16991a | Fight, action row |
| Flee label, hint and `fleeHint` | "Flee, locked, needs escape N" or "Flee, N percent", then why it cannot be used or what a flee costs and risks. | `Apps/iOS/Fight/FightActionRow.swift:53-68` | 3b16991a | Fight, action row |
| Card label, value, hint and `accessibilityLabel` builder | Read each card as "name, kind, damage type, costs N Stamina, effect, N left"; value "unavailable this turn" or "unaffordable"; hint "Plays the card" or "Ends your turn". | `Apps/iOS/Fight/FightCardView.swift:54-56, 88-96` | 3b16991a | Fight, hand |
| Enemy plate label builder | "Species, tier N, X of Y hit points, lean, weak to ..., conditions". | `Apps/iOS/Fight/FightEnemyPlate.swift:44-45, 55-65` | 3b16991a | Fight, enemy plate |
| Your plate label builder | "You: X of Y hit points, Stamina, Chi, Block, conditions". | `Apps/iOS/Fight/FightYourPlate.swift:49-50, 70-80` | 3b16991a | Fight, your plate |
| Equipped line | "Equipped: weapon, armour N". | `Apps/iOS/Fight/FightLoadoutStrip.swift:25-26` | 3b16991a | Fight, loadout strip |
| Prayer seal label, value, trait and `sealLabel` | Named each prayer with its Chi drain or unlock level, "lit" when on, selected trait. | `Apps/iOS/Fight/FightLoadoutStrip.swift:86-98` | 3b16991a | Fight, loadout strip |
| Protect Item label | "Protect Item: a fourth item is kept on death" or "locked, needs prayer N". | `Apps/iOS/Fight/FightLoadoutStrip.swift:116-119` | 3b16991a | Fight, loadout strip |
| Turn counter label | "Turn N". | `Apps/iOS/Fight/FightScreen.swift:26` | 3b16991a | Fight, header |
| Stage labels | The enemy ("name, staggered"), "You", and the hit splash text. | `Apps/iOS/Fight/FightStageView.swift:79, 87, 139` | 3b16991a | Fight, stage |
| Tell line label | "Your turn" or the tell text. | `Apps/iOS/Fight/FightTellLine.swift:19` | 3b16991a | Fight, tell line |
| Hand label | "Your hand". | `Apps/iOS/Fight/FightHandView.swift:20-21` | 3b16991a | Fight, hand |
| Grouping (`.contain`, `.combine`, `.ignore`) | Made stage, hand, bag, encounter card, ending and intent panel single VoiceOver containers. | `FightScreen.swift:36`, `FightStageView.swift:52`, `FightBagScreen.swift:42`, `FightEncounterCard.swift:83`, `FightEndingView.swift:73,137`, `FightIntentPanel.swift:47` (all `Apps/iOS/Fight/`) | 3b16991a | Fight |
| Reduce Motion in the stage | Turned off the 0.25 s ease on hit events. | `Apps/iOS/Fight/FightStageView.swift:10, 49` | 3b16991a | Fight, stage |
