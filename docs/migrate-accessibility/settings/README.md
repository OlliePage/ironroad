# settings

Settings' spoken labels and hidden icons. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `SettingsSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`. The screens are unchanged for a player with the settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Save label, icon hiding, page grouping | Named the Save Settings button, hid header icons and grouped the page. | `Apps/iOS/SettingsScreen.swift:268, 434, 678, 715, 918` | dbeb4424 | Settings |
| Icon hidden | Hid the section icon. | `Apps/iOS/SettingsBodyMassHealthSyncSection.swift:28` | dbeb4424 | Settings, body mass sync |
| Icon hidden | Hid the section icon. | `Apps/iOS/SettingsDecayPauseSection.swift:25` | dbeb4424 | Settings, decay pause |
| Icon hidden | Hid the section icon. | `Apps/iOS/SettingsPrayerSection.swift:32` | dbeb4424 | Settings, prayer |
