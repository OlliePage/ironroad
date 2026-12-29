# Ironroad on iPad: Settings, Wiki and the first run

> Withdrawn on 26 December 2026: "the iPhone records, the iPad shows". An iPad does everything an iPhone does.
> Where this note says otherwise, the design document wins.

Repo `/Users/olliepage/Developer/ironroad`, master `cb8044f44`, read 26 Dec 2026. Read-only study: no build, test or simulator run was done, so layout figures are worked out from the code, not measured on a device. All paths below are relative to the repo.

## 0. Things true of every screen here

**Frame arithmetic.** Page width is about window width minus 104 (92 rail plus gaps).

| Window | Page |
|---|---|
| 13" landscape 1376x1032 | ~1270x960 |
| 11" landscape 1210x834 | ~1100x760 |
| mini landscape 1133x744 | ~1030x670 |
| 13" portrait 1032x1376 | ~930x1300 |
| 11" portrait 834x1210 | ~730x1130 |
| mini portrait 744x1133 | ~640x1060 |

An iPhone page is only 321 pt wide inside its stone panel on a 375-pt iPhone, 348 on a 402-pt one (`Apps/iOS/WorldMap/PhoneShellOverlay.swift:5-19`, `Apps/iOS/PhoneRootScreen.swift:466`). So **a 320-pt pane on iPad equals a whole iPhone page**. Two panes fit in every full-screen iPad size, mini portrait included.

**Frame suggestion: switch at about 730 pt, not 700.** At a 700-pt window the page is ~596 pt, too narrow for two 300-pt panes with a gap. The narrowest full-screen iPad is 744. A 730 threshold means the iPad shell always has room for two panes and no "iPad shell, one column" state needs building or testing. If the threshold stays 700, Settings and Wiki need a one-column fallback for pages under ~620.

**Leave behind on iPad.** `PhoneShellOverlay.swift:204-213` draws the page title, `:217-222` adds a 68-pt bottom margin and a fade mask for the floating resources pill. On iPad the title and resources live in the top strip, so neither belongs in the page.

**Code facts.**
- Nothing in `Apps/iOS` or `Apps/Shared` reads `UIScreen`, `userInterfaceIdiom` or a size class today. Decide layout from measured width.
- Deployment target iOS 18.0. The app is iPhone-only and portrait-only (`project.yml:101-102`); both notification extensions are also family 1 (`:183`, `:221`).
- Type: `IronroadStyle.gameFont(size:)`, `IronroadStyle.font(.title 22 | .label 13 | .body 15 | .number 18 | .link 15)`, `IronroadStyle.numberText` for any figure with a comma.

**Colours used here.** background 0x141109, frame 0x3B3A31, well 0x23201A, inset 0x0A0906, figure yellow 0xFFE93F, cream 0xF2E6C9, muted 0xA89E7E, header 0x8F8468, green 0x4CE887, red 0xD8433B, red text 0xFF6B5B, skill stone 0x4E4E4C, skill bevel 0x7E6951, bronze 0x8B6A35, selected tile 0x77502B, rail 0x33291C.

**Source scans a new view must pass** (`Tests/IronroadCoreTests/`):
- `PlayerTypographyScanTests` + `typography-allowlist.txt`: no system fonts and no SF Symbols except chevrons in new code. The Settings row symbols and wiki body text are existing allowlisted exceptions tied to the exact file and line text. Moving that code to a new file breaks its allowlist entry; the list may only shrink.
- `ListLinkIndicatorScanTests`: every `NavigationLink` carries `.phoneLinkIndicatorHidden()`.
- `DeadButtonAreaScanTests`: a plain button's label with a Spacer, stretched frame or min height needs `.contentShape(Rectangle())` or a background inside the label. It names two calls in `SettingsScreen.swift` (`showsDeveloperSettings.toggle(`, `showsIndividualKeys.toggle(`).
- `AccessKeyFieldScanTests` reads `Apps/iOS/SettingsScreen.swift` by path for the four `TextField`s bound to `$setupCode`, `$readKey`, `$appWriteKey`, `$notificationWriteKey`. Moving or renaming them needs the test updated with them.
- `NoAccessibilityScanTests`: identifiers only.

---

## 1. Settings overview

**1. What and where.** "Settings". `SettingsScreen`, `Apps/iOS/SettingsScreen.swift:5` (body 167-274). Created at `PhoneRootScreen.swift:1155-1180`. Reached from the Settings tab (`phone.navigation.settings`) and, already pushed to Connection, from any CONNECT button (`openConnection()`, `PhoneRootScreen.swift:1070-1075`). Screen id `phone.settings.screen`.

**2. What it shows.** A scrolling column, 14 padding, 20 between blocks.

Heading **"YOUR PREFERENCES"** (18, header colour), then one card: inset at 0.88, bronze 1-pt edge at 0.5, radius 3, rows divided by 1-pt bronze at 0.25. A row is a 21-pt symbol in a 29-wide column, title 21 cream, detail 15 muted, padding 14/15, no chevron.

| # | Title | Detail | Kind |
|---|---|---|---|
| 1 | "Body weight" | "Measurements used for your training" | opens a page |
| 2 | "Sleep recovery" | "Apple Health & Energy" when on; "When off, Iron Road counts a standard 8-hour night each morning." when off | switch |
| 3 | "Workouts from Health" | "Apple Health & cardio XP" | opens a page |
| 4 | "Mindfulness from Health" | "Apple Health & Prayer XP" | switch |
| 5 | "Pause decay" | "N days left this year" / "1 day left this year" / "Allowance not yet confirmed" | switch |
| 6 | "Notifications" | "Choose your workout alerts" | opens a page |
| 7 | "Sound" | "App sounds, including celebrations" | switch |

Under the switches, in the same card:

- **Sleep recovery** (`SettingsEnergySection`, `SettingsScreen.swift:761-809`, id `phone.settings.sleep.toggle`). State title: "Not enabled", "Unavailable", "Enabled — no sleep data yet", "Using Apple Health sleep", "Needs attention". Fold "About sleep recovery": the state's sentence plus "Sleep restores Energy. It does not award skill XP." State sentences (`Apps/Shared/RecoveryEnergyPresentation.swift:17-27`): "Apple Health sleep is optional. While it is off, Iron Road counts a standard 8-hour night each morning." / "Apple Health is not available on this device. Passive recovery still works." / "No sleep contribution is available yet. This never reduces Energy or XP." / "Sleep duration is reconciled on this iPhone and raw samples stay on-device." / "Sleep could not be refreshed. Existing Energy and passive recovery are unchanged." When on, underlined "Review Apple Health access". Red error, for example "Your change couldn't be saved, so Sleep recovery is still on. Try again." The switch is disabled until the saved setting has loaded and while a tap is pending.
- **Mindfulness from Health** (`Apps/iOS/SettingsPrayerSection.swift:8-73`, id `phone.settings.prayer.toggle`). When on: "Today" "N of 75 minutes credited"; "Last recorded" "Prayer +N base XP · N min"; "Minutes asleep are not credited" (only with sleep on). Fold "How Prayer XP is counted": "The first 60 minutes a day count in full, the next 30 at half, nothing beyond 90. The server applies your Prayer level's multiplier." Red error line.
- **Pause decay** (`Apps/iOS/SettingsDecayPauseSection.swift:5-75`, `Apps/iOS/PhoneDecayPauseStore.swift`, ids `phone.settings.decay.toggle`, `.remaining`, `.since`, `.ends`). When paused: "Paused since <date>", then a line that refreshes every second: "Skill decay paused until <d Month, time>." / "Last known pause until <…>." / "Pause protection ended at <…>. Connect to check your allowance." Fold "About decay pauses": "Pausing stops every skill's decay clock, for injury, illness or a planned deload. Four weeks a year. Workouts and rewards continue." Also "Showing the last known pause. Connect to confirm its status." Errors: "Connect Ironroad in Settings to read your decay pause.", "No pause allowance remains this year.", "Couldn't reach the server. Try again.", "To pause decay, reconnect with a full setup code in Settings → Connection." Starting or ending a pause also plays the pause curtain over the world.
- **Sound** (`CelebrationSoundsRow`, `SettingsScreen.swift:816-834`, id `phone.settings.celebration-sounds`).

Heading **"CONNECTION & SUPPORT"**, second card:

| Title | Detail | Kind |
|---|---|---|
| "Connection" | "Not connected" / "Read access ready" / "Connected" | opens a page |
| "Workout diagnostics" | "Sync status & last update" | opens a page |
| "What's new" | newest date, now "26 December 2026"; "Nothing recorded yet" if empty | opens a page |
| "See the welcome" | "What the game is about" | covers the window |

DEBUG builds add "DEVELOPMENT" with "Avatar lab — live 3D proof" / "Explore body shape, equipment and motion".

Foot, muted: "IRONROAD" 17, "0.1.0 (build)" 16, "Build <hash or Local Xcode build>" 14.

A row is left out when its store is missing. There is no loading or empty state for the page itself.

**3. What makes it an iPhone screen.**
- `:259` one column capped at 520: on 13" landscape it would float in 750 pt of nothing.
- `:168`, `:285-293` its own NavigationStack with closure-style links and no path, so the open page cannot be read, set or carried across a resize. Only Connection has a switch (`:58`, `:265`).
- Explanations folded for room.
- `:23-58` typed setup code, keys, chosen world and open folds are view state, thrown away whenever `.id(settingsPresentationID)` changes (`PhoneRootScreen.swift:1180`).
- `:711` `closeScreen` ends in `shell.dismiss()` (`PhoneRootScreen.swift:1164-1166`), which shows the bare world gate.

**4. iPad layout.** Two panes, always both visible.

| Page | List | Gap | Detail |
|---|---|---|---|
| 13" landscape 1270 | 420 | 14 | ~810 |
| 11" landscape 1100 | 380 | 14 | ~680 |
| mini landscape 1030 | 360 | 14 | ~630 |
| 13" portrait 930 | 360 | 14 | ~530 |
| 11" portrait 730 | 310 | 12 | ~384 |
| mini portrait 640 | 288 | 12 | ~320 |

- **List pane.** Both headings, both cards, every row in today's order and words, then the foot. Its own scroll. Selected row: selected-tile fill with a bronze edge, the same as a lit tab. A 288 list card is as wide as today's card on a 375-pt iPhone (293).
- **Switch rows stay switches in the list.** The switch acts without changing selection. The row also carries its state title and any red error, so a failure is never hidden in another pane. Tapping the words selects the row and opens its details on the right.
- **Detail pane for a switch row.** Its title, then everything that hangs under it today, with the "About…" / "How…" text open and no fold. Sleep: state, sentence, "Sleep restores Energy…", "Review Apple Health access". Prayer: today's minutes, last recorded, the counting rule. Decay: days left, paused since, until, the explanation. Sound has nothing more to say, so its row is a switch only and cannot be selected.
- **Detail pane for a page row.** The page described below. Reading width capped at ~640 inside the pane, left-aligned, never centred in the page.
- **Height.** Eleven rows at ~75 plus headings and foot is roughly 1050 pt, more where a detail wraps. So expect the list to scroll in every landscape size and to fit whole only in 13" portrait.
- **First selection.** Connection when not connected, otherwise Body weight. CONNECT anywhere selects Connection. Afterwards keep the last selection.
- **"See the welcome"** covers the whole window and returns to Settings with that row still in view.
- **Keyboard and pointer.** Up/Down moves the selection, hover lifts a row's fill. Escape does nothing here.
- **Simpler version** if the switch details prove too much for one pass: keep the switch sections exactly as they are in the list with the folds open. More list scrolling, no new selection for switch rows.

**5. Code.** L. New `SettingsRoute` enum and an observable settings model held by the root (selection, setup code, keys, chosen world, open folds, pending replacement), so a resize or tab change keeps them. The iPhone path is driven from the same route through `NavigationStack(path:)`. Pull each page out of the private vars at `:304`, `:568`, `:596` into its own view. Reusable as is: `settingsRow`, `settingsSurface`, `SettingsPreferenceLabel`, all section views, all stores. `settingsPresentationID` becomes "reset the model". New row ids must not be `phone.settings.sleep`, `.prayer` or `.decay`: `Tests/iOSUITests/IronroadNativeReviewTests.swift:24` and `:439-441` assert those buttons do not exist on iPhone.

**6. Demo.**
- `--ironroad-ui-smoke`, then tap Settings: not connected, in-memory data.
- `--ironroad-pause-curtain-shell-proof`, then tap Settings: connected read-only, live pause, "27 days left this year". Add `--pause-shell-fail-resume` for the error.
- No argument opens Settings directly. Worth adding a DEBUG-only `--ironroad-demo-settings=<page>` for screenshots.

---

## 2. The settings pages: shared frame

`PhoneSettingsPage`, `SettingsScreen.swift:1029-1096`. Header row: "Back" (chevron, 18, `phone.panel.back`) and the title in capitals at 21. Below it a `Form`, body 17 cream, clear background, inset rows, 14 between sections.

**iPhone-shaped.** Back and the pushed-depth preference (`:1088`). No maximum width. Its own keyboard sums (`:1038-1041`, `:1067-1072`, `:1090-1095`): it compares the keyboard frame, given in **screen** coordinates, with the page's frame in **window** coordinates. That is right only when the window fills the screen. In Stage Manager or Split View the overlap is wrong; with a floating keyboard it adds blank room. The iPhone shell ignores the keyboard (`PhoneRootScreen.swift:469`), which is why the sums exist.

**iPad.** Title at the top of the detail pane, no Back. Cap 640. An inset-grouped `Form` adds its own wide side margins on iPad, so set `.contentMargins(.horizontal, …, for: .scrollContent)`. In the iPad shell let the system move the scroll view for the keyboard, or convert the keyboard frame to window coordinates first. Effort S once panes exist. The rail and strip must not move when the keyboard opens, as `Tests/iOSUITests/IronroadFloatingResourceTests.swift` asserts on iPhone.

**One width rule for all pages:** two columns when the detail pane is 660 or wider (13" and 11" landscape), otherwise one.

---

## 3. Body weight

**1.** `PhoneBodyMassScreen`, `Apps/iOS/PhoneBodyMassScreen.swift:4`, id `phone.body-mass.screen`. From the "Body weight" row. Also used bare by the refused proof.

**2. Top to bottom.**
1. Result, only when there is one: "Weight recorded."; or "Waiting for confirmation", "82.4 kg · <date>", "Retry keeps this same measurement."; "Sending reading…"; the error; "Retry"; "Discard pending attempt" with "This removes the retry on this phone. It does not delete a recorded measurement."
2. "Current average": "82 kg" large, then "7-day average" / "Server default" / "Using your last recorded weight.", then "Last saved <date>" or "Waiting for your recorded weight."
3. "Latest measurement": weight and "Measured <date>", or "No measurement used yet."
4. "From Apple Health" (`Apps/iOS/SettingsBodyMassHealthSyncSection.swift:11`): switch "Weigh-ins from Health" with "Off" / "Waiting for a weigh-in" / "Syncing weigh-ins" / "Needs attention" / "Apple Health unavailable"; "Last synced" "N kg · <date>"; "N weigh-in(s) waiting to reach the server."; foot "Weigh-ins recorded in Apple Health are sent automatically, the same way a manual entry is. Enter a weight below any time to add another reading for the day."
5. "Record a measurement": "Weight (kg)" field, placeholder "e.g. 82.4", decimal keyboard; "Measured at" date picker; "Record weight"; foot "Enter 40–250 kg. Recorded measurements help calculate workout XP."
6. Status: "Last updated …", "Showing saved values.", "Updating…", "Couldn't reach the server. Try again later." or another error, for example "Connect Ironroad in Settings to read your recorded weight.", and "Retry".

Keyboard toolbar "Done". Pull to refresh.

**3.** Single long form; the decimal keyboard needs its "Done" bar only because iPhone has no Return key there.

**4. iPad.** Two columns at 660+: left (~45%) result, Current average, Latest measurement, status; right (~55%) From Apple Health, then Record a measurement **under it**, so "Enter a weight below" stays true. One column in portrait, today's order. The left column does not scroll away from the entry form. Return records the weight, Command-R refreshes. Keep "Done" for the on-screen keyboard.

**5.** M: sections become separate views placed by one arrangement. Store reusable as is. The typed weight and date are view state and should move to the settings model.

**6.** `--ironroad-ui-smoke --ironroad-body-weight-refused-proof`: a bare page, "82 kg", "Server default", a refused 82.4 kg waiting with Retry and Discard. Not-connected state: `--ironroad-ui-smoke`, Settings, Body weight.

---

## 4. Workouts from Health

**1.** Page at `SettingsScreen.swift:185-189`, content `SettingsCardioSection` `:836-998`. From its row.

**2.** Header "Cardio". Switch "Recorded workouts", 30-pt heart, state "Off" / "Waiting for a recorded workout" / "Scoring recorded workouts" / "Needs attention" / "Apple Health unavailable". When on:
- "Maximum heart rate" "N bpm, <source>" or "Not read yet". Sources: "held in a recorded workout this year", "from your age, no workout heart rate in Health", "set by you". Field "Set a maximum in bpm" with "Use"; "Use Health's figure instead".
- "Resting heart rate". Sources: "Health's resting rate over the last fortnight", "assumed, no resting rate in Health", "set by you". Field "Set a resting rate in bpm" with "Use"; "Use Health's resting rate instead".
- "Last recorded" "<Skill> +N base XP", then "N min scored · N points · median N% of reserve (rest N, max N bpm) · bands 1 to 5: a / b / c / d / e min · N min below band 1".
- "Waiting" N. "Review Apple Health access".

Foot: the state's sentence (`Apps/iOS/CardioAwardPersistence.swift:22-34`), for example "Workouts recorded in Apple Health are not read." or "Heart-rate readings stay on this iPhone. Your server gets the type, times, distance, climb and power, plus one XP figure if heart rate is used."; then "A workout recorded in Apple Health earns XP from its distance, power, heart rate or time, depending on the workout. Its page in your Log shows which."; then "When heart rate is used, effort is measured on heart-rate reserve, as Fitness measures its zones: how far each reading sits between your resting and maximum heart rate. Bands two to five match the Apple Fitness app's zones two to five."; red error.

**3.** Three paragraphs of explanation sit under every control, so on iPhone you scroll past the controls to read them.

**4. iPad.** At 660+: switch, heart rates and last recorded on the left (~55%), the explanations on the right (~300), both visible together. Otherwise one column as now. Number fields stay ~120 wide with "Use" beside them, not stretched.

**5.** S for one column, M for two. The bpm fields' text is view state to lift.

**6.** Off state: `--ironroad-ui-smoke`, Settings, Workouts from Health. Filled: none. A DEBUG fixture for `CardioAwardStore` would be needed.

---

## 5. Notifications (settings page)

**1.** `notificationPage`, `SettingsScreen.swift:596-692`, id `phone.settings.notifications.screen`. From its row. Not the bell's inbox.

**2.** "Apple permission": "Not enabled" / "Denied" / "Allowed" / "Delivered quietly" / "Temporarily allowed". "This iPhone": "Not started" / "Waiting for Apple" / "Registering" / "Registered" / "Disabled" / "Unavailable in this build" / "Registration needs retry". If undecided: "Get an alert when your workout rewards are ready." and "Enable workout notifications". "Open System Settings". "Retry device registration". Six switches: "Workout summaries", "Level ups", "Loot ready", "Zero XP diagnostics", "Decay warnings", "Bonus events", disabled until loaded. "Save notification preferences". Header "Workout alerts". Foot "Choose which alerts you receive. Apple permissions and Focus still apply." plus one of: "Apple is delivering notifications quietly. Open System Settings to allow prominent alerts." / "Apple granted temporary delivery. Open System Settings to review it." / "Notifications are denied. Ironroad will not ask again inside the app; change permission in System Settings." Then registration or saving messages, for example "Notification preferences saved."

**3.** `:604` "This iPhone" is a fixed label.

**4. iPad.** At 660+: permission, device state and their buttons left; six switches and Save right. Otherwise one column. The device label must read "This iPad" on an iPad.

**5.** S. `PhoneNotificationCoordinator` reusable. An iPad registers as a second device, so expect every alert on both; check that is what the server does before turning it on.

**6.** `--ironroad-notification-retry-proof` (a bare Settings screen with no shell: allowed, registered, preferences loaded), then tap Notifications. Add `--retry-proof-denied` or `--retry-proof-lost`.

---

## 6. Connection and setup code

**1.** `connectionPage`, `SettingsScreen.swift:304-529`, id `phone.settings.connection.screen`. Logic `applySetupCode` `:131-165`, `connectBundledWorld` `:540`. Words in `Apps/Shared/Orchestration/ConnectionCopy.swift`. From its row or any CONNECT.

**2.**
1. Status: "Not connected yet." / "Connected to Ironroad." / "Connected to the test world." / "Connected to your server."
2. "Setup code": field "Paste a setup code" with "Paste"; one result line with a green tick or red triangle, for example "There is nothing on the clipboard.", "That does not look like a setup code. One starts with IRONROAD1.", "That setup code is incomplete. Copy the whole thing and paste it again.", or for a read-only code "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Ask for a full setup code to unlock them."; "Connect" once something is typed; foot "Paste the setup code you were given. It starts with IRONROAD1."
3. When already connected and a new code is applied: "Replace your current connection?", "Your current connection stays in place until you confirm.", "Replace connection", "Cancel".
4. Builds with keys inside: segmented "Ironroad | Test world" and "Connect to Ironroad" / "Connect to the test world".
5. "Developer settings", folded: segmented "Prod | Dev"; "Your training. Written once and never rewritten." / "A test copy that can be reset at any time."; "Access is included in this build."; address field, placeholder "https://example.com"; "Access details" / "Hide access details" fold with "Access key", "App write key", "Notification write key"; foot "Choose a world, then save to connect. Keys are stored securely on this device."; saving error; "Save connection".

Return connects. A full code goes to Home. A read-only code stays here.

**3.** "Save connection" closes Settings (`:711`), which on iPad would leave the page area showing only the gate.

**4. iPad.** One column, up to 640, in the detail pane at every size. **Keep both folds folded.** They hide keys nobody should need to see (comments at `:47-49`), not for want of room. The setup-code card may accept dropped text, handled exactly like a paste. After "Save connection" stay here with the new status. After a full code go Home as now, with the list beside showing "Connected".

**5.** S once panes exist, plus one new route for "saved". The typed code and keys move to the settings model in memory only, never to scene storage or a saved restoration state, because they are credentials. Leave out of screenshots.

**6.** `--ironroad-ui-smoke` (not connected); `--ironroad-ui-smoke --ironroad-demo-bundled-worlds` (both worlds); `--ironroad-ui-smoke --ironroad-demo-bundled-worlds=dev --ironroad-demo-connection-backlog` (one world, twenty results waiting). Then Settings, Connection.

---

## 7. Workout diagnostics

**1.** `SettingsScreen.swift:216-227`, `PhoneWorkoutDiagnostics` `:1016`, id `phone.settings.diagnostics.screen`. Uses `PhoneReadStatusView` and `PhoneWorkoutSyncStatusView`.

**2.** "WORKOUT DIAGNOSTICS" 22. "Last updated <date>" or "Waiting for your workout progress."; "Updating…" / "Update unavailable" / "Waiting for progress" / "Up to date"; errors. Stone card "HEVY STATUS": "Showing saved source status."; "Hevy isn't connected to this server."; "Waiting for the first Hevy check." / "Hevy check complete"; "Checking for missed workouts."; "Last source contact: …"; "Last completed check: …"; "Last workout import: …" / "No workout import recorded yet."; "N queued · N processing · N waiting to retry"; "Some workouts couldn't be imported. Ironroad will retry."; "Status last read …"; "Reading source status…" / "No source status loaded" / "Source status loaded" / "Waiting for source status."; "Connect Ironroad in Settings to read source status."

**3.** Pushed page; card text is 12-pt system type.

**4. iPad.** Detail pane, one column up to 640. Nothing to split.

**5.** S. **6.** `--ironroad-ui-smoke` shows only the not-connected state. Filled: none.

---

## 8. What's new

**1.** `whatsNewPage`, `SettingsScreen.swift:568-594`, id `phone.settings.whats-new.screen`. Data `Apps/Shared/ReleaseLog.swift` and `Apps/Shared/releases.json`.

**2.** Thirty releases, newest first, back to 13 September 2026. Each is a section headed "26 December 2026 · Welcome", "25 December 2026 · Server v40" and so on, one row per note, notes 100 characters or fewer. Counts vary widely: 1, 16, 31, 45. Empty: "Nothing recorded yet."

**3.** Notes wrap to three or four lines; dates scroll out of sight.

**4. iPad.** At 660+: date and label in a ~190 column that stays pinned while its notes scroll past in a ~450-560 column. Otherwise today's stacked sections with the header pinned. No filter, search or index: nothing new is being asked for.

**5.** S stacked, M with the pinned column. **6.** `--ironroad-ui-smoke`, Settings, What's new. Real bundled data.

---

## 9. Not-connected prompt

**1.** `PhoneConnectPrompt`, `Apps/iOS/PhoneConnectPrompt.swift:7`, button `phone.connect-prompt.action`. Used by Log (`:275`), Challenges (`PhoneDiaryViews:143`), Equipment (`:69`, `:133`), Home (`:65`), Inventory (`:154`) and Skills (`PhoneSkillGridScreen:20`). The resources pill shows a "NOT CONNECTED" button instead of four figures (`PhoneRootScreen.swift:1900-1908`, `phone.resources.connect`).

**2.** 64-pt pixel padlock, "NOT CONNECTED" 18, "CONNECT", on an inset card, radius 8.

**3.** Fills its column.

**4. iPad.** One prompt per page, about 360 wide, never one in each pane. Where a page keeps something to look at without a connection (the empty skills grid, equipment slots), the prompt sits at the top of the main pane as today. The strip shows "NOT CONNECTED" where the four resources would be. Both open Settings with Connection selected.

**5.** S. Each page family must route its panes through one shared "not connected" check. **6.** `--ironroad-ui-smoke`, any tab.

---

## 10. Stone two-way switch

**1.** `StoneTwoWaySwitch`, `Apps/Shared/StoneTwoWaySwitch.swift:8-45`. "Workouts | Lifts | Collections" on Log, "Board | Achievements" on Challenges. The Watch shares the file.

**2.** Equal stone segments, 32 high, label 14, lit segment in selected-tile brown with yellow words.

**3.** `:33` each segment stretches to fill, so three segments on a 1270 page would be ~410 wide each.

**4. iPad.** 180-200 per segment, left-aligned at the head of the page or pane it controls, 40-44 high, hover fill. Whether Log and Challenges still need it when their parts can sit side by side is for those families' notes.

**5.** S: an optional segment width; default unchanged for iPhone and Watch. **6.** `--ironroad-ui-smoke --ironroad-demo-log`.

---

## 11. Wiki

**1.** `PhoneWikiScreen`, `Apps/iOS/PhoneWikiScreen.swift:39`, placed at `PhoneRootScreen.swift:1307-1309`. The open topic already lives in the root (`wikiTopic`, `:80`). Reached from the Wiki tab, or from "All routes & how it works", which opens Power & total level. `docs/product/2026-09-13-fitness-wiki.md` fixes it as a permanent tab, bundled so it works offline.

**2. Index** (`phone.wiki.index`). Book icon 49x43 and "A guide to Ironroad" 21, then rows (32-pt icon, title 21, subtitle 11):

| Title | Subtitle | Icon |
|---|---|---|
| "Power & total level" | "Why the two numbers are different" | EquipmentWeapon |
| "Skills & XP" | "Training, levels and progress" | SkillChest |
| "Kinetics" | "Forging Kinetics and filling your pouch" | KineticCoin |
| "Energy" | "Recovery, workout XP and Energy checks" | RecoveryEnergyBoot |
| "Move Points" | "Movement and your journey" | NavMap; only with the world preview, hidden in release |
| "Equipment" | "Your inventory, worn items and bonuses" | NavEquipment |

**Article** (`phone.wiki.article.<topic>`). "‹ Wiki" 16, title 27 yellow, headings 22 in header colour, paragraphs 13-pt system cream with 4 extra leading.

- **Power & total level** (`:86-123`). "Power combines your primary and ancillary skills. Primary skills contribute 70%; ancillary skills contribute 30%. Every skill counts, including skills still at level 1. Total level adds all fifteen levels together." Two large figures, "Total level" and "Power level" (31). "How your Power is calculated": each group "<group> · 70%" or "30%" with its skills; the averaging rule; "Power ranges from 1 to 99. It describes your skill progression; it does not change the XP you earn or your combat stats." Then "Reach Power level N" with an explanation and rows (icon 25, skill, "N XP", "from → to"); or "No single skill can reach the next Power level alone. Keep building several skills together."; or "Power level 99" / "You have reached the highest Power level."
- **Skills & XP**: adds "Levels 1–99". **Kinetics**: adds "Kinetics and pouches".
- **Energy**: "How Energy changes workout XP" table (100 · Fresh legs 110%; 30–99 · Normal 100%; 10–29 · Low Energy 75%; 0–9 · Exhausted 25%), "Restoring your Energy", "XP straight away", "Why XP can change later".
- **Move Points**: "The road ahead". **Equipment**: "Arrange your inventory", "Lifting outfits" when there are any, "Mixing" with recipes "A + B → C", "Drinks".

**3.** Index and article swap places (`:51-79`). No maximum width, so lines would run ~1240 pt. Body text is 13 pt (`:180`), labels 11 (`:185`). One screen id covers either state (`:83`).

**4. iPad.** Topics on the left, article on the right, both always visible.

| Page | Topics | Article |
|---|---|---|
| 13" landscape | 340 | ~890, text to 640 |
| 11" landscape | 320 | ~740, text to 640 |
| 13" portrait | 300 | ~590 |
| 11" portrait | 270 | ~424 |
| mini portrait | 250 | ~358 |

- Keep the book and "A guide to Ironroad" at the head of the topic list. No "‹ Wiki" button.
- First topic: Power & total level. Selected row in the lit-tab brown. Up/Down moves, hover lifts.
- **Power article in landscape:** explanation left (~420-540), "Total level", "Power level" and the "Reach Power level N" rows in a ~300 column on the right that stays put while the text scrolls.
- **Equipment article in landscape:** recipes and drinks can take the right-hand column the same way.
- Text in the house body face at 16-17, not 13-pt system type. The words stay exactly the same.
- Subtitles at 250 wide wrap to two lines; let them.

**5.** M. Topic state already lifted; article builders reusable once they are not private. Give list and article their own ids at the same time: `IronroadNativeReviewTests` waits for `phone.wiki.article.fitness` after "All routes & how it works". `nil` topic on iPhone means the index; on iPad treat it as Power without writing it back, so shrinking the window returns the player to the index they left.

**6.** `--ironroad-ui-smoke --ironroad-inventory-review`, then Wiki: sample levels. Add `--ironroad-mixing-review` for Mixing and Drinks, `--ironroad-demo-world` for Move Points.

---

## 12. Power level pop-up

**1.** `PhoneFitnessGuide`, `Apps/iOS/PhoneFitnessGuide.swift:27`, id `phone.fitness.guide`. Opens from Power level on the resources pill or the Skills heading.

**2.** 264-wide dark panel: "NEXT POWER LEVEL" or "POWER LEVEL"; "9 → 10"; "Suggested routes · choose any one"; up to three routes "N XP +n levels"; "All routes & how it works" (`phone.fitness.read-guide`). Otherwise "Train several skills together to reach your next Power level." or "You have reached the highest Power level."

**3.** Placed by `FloatingResourcePosition.guideFrame` against a pill the player can drag.

**4. iPad.** Same panel, same size, dropping from the Power level figure in the strip, edge-aligned so it stays in the window. Click outside or Escape closes it. On the Skills page it may instead sit open in a side column; that is the Skills family's call.

**5.** S: reuse the panel, replace the placing. **6.** `--ironroad-ui-smoke --ironroad-inventory-review`, then tap Power level.

---

## 13. The first run (welcome)

Approved and merged 26 Dec 2026. Authority: `design/concepts/welcome/README.md` and `approved-screens.png` (17 frames); they win over `docs/superpowers/specs/2026-10-04-welcome-frames-design.md`. That spec's rules still bind an iPad version: **show, don't tell; one idea per screen; no paragraphs; no small text; pictures approved by Ollie before they are built.**

**1. Where.** `Apps/iOS/FirstRun/`: `PhoneFirstRunHost`, `Screen`, `Pieces`, `TourPages`, `SetupPages`, `Services`, `ReviewScreen`. Words and order in `Apps/Shared/Orchestration/FirstRunContent.swift`, `FirstRunFlow.swift`, `FirstRunHealthChoice.swift`. `FirstRunLaunchPolicy.isOpen` is false, so in today's app players see only gate, lift, loot and rest, from Settings, "See the welcome". It covers the whole window with the game hidden behind (Host `:25-48`). The rest waits for sign-in.

**Shared look, exactly.**
- Background 0x141109. One column, maximum 520, side padding 24, top 16, bottom 12, at least window-high, scrolls only when short (`PhoneFirstRunPieces.swift:33-51`).
- Heading 46 yellow, hard 2,2 black shadow, centred. Lines 25 cream.
- Main button: full column width, 56 high, 29 yellow on 0x77502B, stone bevel 0xA9794A / 0x4A3018, 2-pt outline 0x171109, radius 5, id `phone.firstRun.primary`.
- Stone button: 0x7E7E78 / 0x2E2E2C bevel. Quiet link: 24 underlined, 0xC9BE9C.
- Three 10-pt square pips on lift, loot, rest.
- Cards 0x1D1910, radius 6, 2-pt bronze edge; green when on or connected, red when refused. Picture frame: well with 3-pt bronze.
- Steps fade in 0.2 s. Below 700 high, pictures shrink (`firstRunIsShort`, `PhoneFirstRunScreen.swift:29`).

**2. The thirteen screens.**

1. **gate.** `WorldClosedGate` (995x1580 px) fills the window; dark rises over the lowest 47% to 0.94 of 0x0C0A06. "IRONROAD" 70, "Your gym is the controller." 29, "BEGIN".
2. **levelUp.** "Lift. Level up." Framed bench press, 214 in a 230 frame (164 in 180 when short), is the button and dips 5 pt. Three set marks 62x14 turn green. Hint: "Tap the bar", "And again", "That was one session". Chest tile 214x128: icon 80, "Chest" 22, level 52, going 1, 9, 13, 17, green 5-pt bar, gold edge when done. Parchment drops from the top: "Congratulations!" / "Your Chest level is now 17." Pips. "NEXT". A tap after the third set starts again.
3. **loot.** "Training drops loot." "XP lamp", "Potion", "Fragment" (84 each, names 23) rise one after another from the lit casket (up to 310, 250 when short). Warm glow 0x4A3310 behind. Pips. "NEXT".
4. **rest.** "Rest refills you." Ring 208 with an 18 stroke round the Energy boot 112 (156 and 84 when short). "18" 54 in red text, "Worn out"; tap the framed moon button 120x104 "Sleep"; over 1 s it becomes green "100", "Ready for the gym", button "Again". Pips. "NEXT".
5. **signIn.** Gate dimmed 0.5. "Save your progress" 43. "We never ask for your name or email." 23. Apple's own white button, up to 375x56. "Privacy policy" when there is a link. Error in red above the button.
6. **waiting.** Gate dimmed 0.35. Parchment: "Tell Ollie these words" 32 blue, two words at 62. "SEND TO OLLIE" (share sheet, "Let me into Ironroad: …"). "The gate opens when Ollie lets you in." "Ollie let me in".
7. **weight.** "You're in!" 53. "What do you weigh?" 30. Card: "78.0" 88 "kg", slider 40-160 in halves, stone "-" and "+" 76 high (40-250). "Your lifts are scored against it." "THAT'S ME".
8. **hevy.** "Connect Hevy". "Do this once. Then just train." Three cards: 1 "Open your key page in Hevy" [OPEN]; 2 "Make a key and copy it"; 3 "Come back and paste it" [PASTE]. "I don't have Hevy Pro". "Hevy refused my key". Connected: green-edged card "Hevy connected", bench press 72, "Full Body", "Yesterday", "CONTINUE".
9. **hevyRefused.** "That key didn't work". Red-edged card, pixel cross 70, "Copy the whole key from Hevy, then paste it again." "TRY AGAIN". "I don't have Hevy Pro".
10. **noHevyPro.** "Lifts need Hevy Pro". "Hevy only gives keys to Pro members." Two cards: grey chest "Lifts" "Not yet" in red text; "Runs and rides" "Count now" in green. "USE APPLE HEALTH". "I have Pro after all". Since `sh-train-friends` nobody needs Hevy Pro to lift: "Log lifts in Ironroad", and both cards say "Count now" in green.
11. **health.** "What else counts?" "Pick from Apple Health." Four switch cards, all off to begin with: "Runs and rides" / "Endurance XP"; "Mindful minutes" / "Prayer XP"; "Sleep" / "Refills Energy"; "Weigh-ins" / "Updates your weight". "NOT NOW", which becomes "CONTINUE" once one is on.
12. **alerts.** "Hear it before you leave the gym". The top of a locked iPhone, 316 wide, "18:42" 80, the alert slides in: "Congratulations!" / "Your Chest level is now 18." "TURN ON ALERTS". "Not now".
13. **firstSession.** "Yesterday's session counts" 43 (or Today's, a weekday's, "Your last"). "Full Body, 18,303 XP" 27 green. Eight tiles in two columns, 92 high, "1 to 18" and so on: Quads 18, Chest 17, Shoulders 17, Back 16, Triceps 13, Glutes 10, Hamstrings 10, Biceps 9. "ENTER IRONROAD".

App and approved picture already differ in four agreed ways (README): the "Ollie let me in" link, weight floor 40, clock and alert in the game face, smaller pictures on an iPhone SE.

**3. What makes it an iPhone.**
- `PhoneFirstRunPieces.swift:44` one 520 column with nothing either side.
- `:195-200` the gate fills and crops: at 1376x1032 only ~47% of its height shows, losing the arch and hammers. Portrait keeps 84-96%.
- `PhoneFirstRunScreen.swift:29` size judged by height alone.
- `PhoneFirstRunScreen.swift:45-46` loot glow at a fixed centre and 330 radius: a small spot in a large dark window, and not behind the casket once it moves left.
- Spacers share out spare height, so on 1376-high portrait the pieces drift ~300 pt apart.
- Fixed picture sizes (`PhoneFirstRunTourPages.swift:31-32`, `:112`, `:123`, `:152-154`); two-column tiles (`PhoneFirstRunSetupPages.swift:522`).
- The bench press is a 64-px sprite drawn at 214, 164 and 72 pt: not whole multiples.

**4. iPad version that keeps the approved look.** Whole window, no rail or strip. Same words, order, colours, buttons and movement. Only placing and picture size change.

*Landscape (900 or wider, and wider than tall).* **Picture on the left, words and controls on the right.** Right column up to 480, centred in the right half, main button at the same spot at its foot on every screen, so BEGIN, NEXT, NEXT, NEXT can be tapped without moving the hand. Left half holds one large picture.

| Screen | Left | Right |
|---|---|---|
| gate, signIn, waiting | The whole gate, uncropped, full height: 650 wide on 13", 525 on 11", 469 on mini; its right edge fades into 0x0C0A06 over ~120 | Title, line, buttons; for waiting, the parchment |
| levelUp | Framed bench press 384 (320 on 11", 256 on mini), set marks under it | Heading, hint, Chest tile, pips, NEXT. Parchment drops from the top centre, up to 520 |
| loot | Casket ~480 (400 on 11") with the three prizes above it at 112; glow centred on the casket, radius ~45% of the window width | Heading, pips, NEXT |
| rest | Ring ~320, boot 160 | Heading, figure, words, Sleep button, pips, NEXT |
| weight | "You're in!", "What do you weigh?", "Your lifts are scored against it." | Weight card, THAT'S ME |
| hevy | Heading, line, two quiet links | Three step cards; connected card and CONTINUE |
| hevyRefused, noHevyPro | Heading and line | Card or two cards, buttons |
| health | Heading and line | Four switch cards in one column, button |
| alerts | The iPhone drawing, 316 wide | Heading, TURN ON ALERTS, Not now |
| firstSession | Heading and XP line across the top, both halves | Eight tiles 4x2 across the full ~900, ENTER IRONROAD centred under them |

Keep an **iPhone** in the alerts drawing: the alert reaches the phone in the gym bag. Setup screens 7-11 have no large picture, so left is words only; do not invent art to fill it.

*Portrait and any other window from 730 up.* The approved single column, up to 600 wide, spare height gathered above and below as one block instead of between pieces. Bench press 320, casket 480, ring 288. Gate full-bleed as approved. Tiles 4x2.

*Short windows.* Below 700 high keep today's shrink rule. Mini landscape (744 high) fits every row of the table: the tallest is health, four 86 cards plus button at about 470.

*Whole multiples.* On an iPad (2x) the 64-px bench press is exact at any multiple of 32 pt, so use 256, 320, 384. Everything drawn from 256- to 1024-px art is not pixel-grid bound.

*Keyboard and pointer.* Return presses the main button. Space does a set or Sleep. Left and right arrows nudge weight by half a kilogram. Step 3 may accept a dropped key. No other shortcuts.

*Needs Ollie's eye first.* The approved pictures are portrait. The spec says frames are approved before they are built, so the landscape set is a design to show, not one to build straight away.

**5. Code.** M. Add a `firstRunArrangement` environment value beside `firstRunIsShort`, worked out from width and height together. `FirstRunPage` takes two parts, picture and words, and places them with `AnyLayout` so the views keep their identity: the sets done, the sleep state, the chosen weight, the Health choices and the loot animation (`onAppear`) must not restart when the window turns or resizes. `FirstRunFlow`, all words, buttons, cards, services and `FirstRunSkillTile` are reusable as is. `FirstRunGate` needs a fit-to-height version. `Tests/iOSUITests/IronroadFirstRunTests.swift` requires the main button hittable and fully on screen at every step, and the Settings tour to return with its row hittable; run it at iPad sizes too.

**6. Demo.** `--ironroad-first-run` for the whole flow with sample data. `--ironroad-first-run --ironroad-first-run-step=<gate|levelUp|loot|rest|signIn|waiting|weight|hevy|hevyRefused|noHevyPro|health|alerts|firstSession>` for one screen. Hevy connected: step `hevy`, tap PASTE. Live tour: `--ironroad-ui-smoke`, Settings, See the welcome.

---

## 14. Would break or mislead on iPad

1. `project.yml:101-102`: iPhone-only, portrait-only. Extensions `:183`, `:221`.
2. `SettingsScreen.swift:23-58` and `PhoneRootScreen.swift:1180`: a half-typed setup code, keys and the open page are lost if the shell changes at the threshold.
3. `SettingsScreen.swift:1038-1041`, `:1090-1095`: keyboard room measured in the wrong coordinates when the window is not full screen.
4. `SettingsScreen.swift:711` with `PhoneRootScreen.swift:1164-1166`: "Save connection" leaves the bare gate. The iPhone habit of tapping the lit tab to shut the page has no meaning on iPad either.
5. Words that say iPhone or phone: `SettingsScreen.swift:604`; `PhoneBodyMassScreen.swift:160`; `PhoneBodyMassIntentPersistence.swift:17`; `CardioAwardPersistence.swift:29`; `RecoveryEnergyPresentation.swift:25`; and, in the Log family, `PhoneMindfulAwardDetailScreen.swift:11-19`, `:156`. On an iPad these are untrue. Swapping the device's name is a correction, not a rewording.
6. "below": `SettingsBodyMassHealthSyncSection.swift:59`, `BodyMassHealthSyncPersistence.swift:27`. Keep the entry form under the Health section.
7. `SettingsScreen.swift:1029-1096`, `PhoneWikiScreen.swift:79`, `:180`: no maximum line length; 13-pt wiki text.
8. `PhoneFirstRunPieces.swift:195-200`: gate cropped by half in landscape. `PhoneFirstRunScreen.swift:29`, `:45-46`: height-only sizing, fixed glow.
9. `StoneTwoWaySwitch.swift:33`: segments stretch to ~410 pt.
10. **Two devices keeping Energy.** Each install keeps its own Energy ledger with its own `storeInstanceID` (`Apps/iOS/RecoveryEnergyPersistence.swift:11`, `:62`) and uploads readings. The server keeps one timeline per player and uses the newest reading before a workout (`Sources/IronroadPersistence/SQLiteRecoveryEnergySnapshotStore.swift`). `docs/superpowers/specs/2026-10-05-en-multiplier-on.md:410` says so plainly: "Two iPhones on one account would upload two ledgers; the newest snapshot before the start wins. Not supported, not prevented." An iPad running the same code is that second device, so it could change the Energy a workout is scored at, and so its XP. **This must be settled before an iPad build connects to the real server.**
11. **Two devices reading Health.** The Health stores ask only whether Health is available, which it is on iPads with iPadOS 17 or later. Workout and Prayer claims are keyed by the Health record's own id (`Sources/IronroadCore/CardioWorkoutScoring.swift:244`, `Apps/iOS/PrayerAwardStore.swift:261`), and weigh-ins likewise (`Apps/iOS/BodyMassHealthSyncStore.swift:239`), so the same record sent twice should count once if the id matches on both devices. Not checked: whether ids do match, and what happens when the two devices work out different XP for the same id.

## 15. For Ollie

Should the iPad read Apple Health and keep Energy itself, or show what the iPhone has worked out? Recommended: the iPhone stays the only one that reads Health and uploads Energy, and the iPad shows the results. The four Health switches then need wording on iPad saying where they are set, which does not exist today.

## 16. Not read

`docs/superpowers/specs/2026-12-22-sign-in-design.md`, the whole of `Apps/Shared/ConnectionSettings.swift`, the DEBUG avatar lab screen, and the server's handling of two registered notification devices.
