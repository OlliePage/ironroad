# widgets

Spoken text for the iPhone Skills widget. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored
in `SkillsWidgetSpokenText.swift.txt`. Line numbers are those before the removal, at the merge commit
`bc8c1cf9`. The widget also drops its four `.dynamicTypeSize(.large)` caps (the title, the two Power numbers
and the skill levels); they are not stored, only noted here.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Power and Total block label (large) and Power tile label (medium) | Read "Power level N, Total level M" as one element, Power first. | `Apps/SkillsWidgetSupport/SkillsWidgetView.swift:58-59, 97` | 8e31a48b | Skills widget, large and medium |
| `SkillsWidgetView.label` | Built that sentence. | `Apps/SkillsWidgetSupport/SkillsWidgetView.swift:100-103` | 8e31a48b | Skills widget |
| Skill tile label and value | "Chest, level 85" with "70 per cent to the next level" or "Maximum level". | `Apps/SkillsWidgetSupport/SkillsWidgetView.swift:122-124` | 8e31a48b | Skills widget |
| Freshness line grouping | Read "Updated 3 minutes ago" as one element. | `Apps/SkillsWidgetSupport/SkillsWidgetView.swift` (the `.combine` on `freshness`) | 8e31a48b | Skills widget |
| Portrait label and `SkillsWidgetPortrait.description` | Described the character: "holding the equipped Ironbound Barbell" or "with no weapon equipped". | `Apps/SkillsWidgetSupport/SkillsWidgetView.swift:67`, `Apps/SkillsWidgetSupport/SkillsWidgetData.swift:35-37` | 8e31a48b | Skills widget, large |

Test changes: `PhoneSkillsWidgetPresentationTests` no longer renders the accessibility text size, and
`HomeHeadlineTests` dropped the check that the widget's spoken label followed the headline order.
