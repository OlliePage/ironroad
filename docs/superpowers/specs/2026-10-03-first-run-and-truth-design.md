# A first run without a dead end, and screens that tell the truth

**Date:** 2026-10-03. **Status:** proposed; Ollie commissioned it on 3 October 2026 ("write context
and a plan spec for fixing the first run dead end and the untrue screens and detail exactly what
needs to be fixed … definitely fix the things that aren't true and work on the onboarding so that
new players don't hit a dead end").
**Roadmap:** `sh-first-run-truth` (Shell). It feeds the companions gate; the larger `sh-onboarding`
and `sh-prologue` nodes remain for the story-led prologue and per-user Hevy, which need accounts.
**Plan:** `docs/superpowers/plans/2026-10-03-first-run-and-truth.md`.
**Evidence:** the 3 October design review
(`/Users/olliepage/vault-agents/ironroad/2026-10-03-design-review-and-options.md`) and a code survey
of this branch's base, `1628842d`. Every file and line below was read on that commit.

## Context: what a new player meets today

A TestFlight build can never carry connection keys. Both release scripts refuse a bundled
`BundledWorlds.json` (`scripts/prepare_testflight.py:113-116`, `scripts/update_apps.py:341-342`),
deliberately, because anyone holding the app would hold the keys. So every fresh install starts
unconnected, and this is what happens:

1. The app opens on a wordless picture of a closed iron gate (`PhoneClosedWorldView`,
   `Apps/iOS/PhoneRootScreen.swift:1585-1599`), with no panel open. Tapping the gate does nothing.
   The Map tab is dimmed.
2. The resource bar shows dashes. The Skills tab shows fifteen level-1 tiles and "Total level: 15"
   with no hint that nothing is connected: the view model sets an error
   (`SkillGridViewModel.swift:96`) that the grid never draws.
3. Home says "CONNECT IRONROAD" and "Add an HTTPS server address and access key in the iPhone app's
   Settings." (`PhoneHomeScreen.swift:213-218`, from `SkillsAPIClient.swift:24-25`). Inventory and
   Equipment show the same sentence as bare text with no button.
4. In Settings → Connection the player meets a Prod/Dev picker ("A copy you can break. Wipe it,
   wind its clock, start again."), an address field, and a folded "Access details" button. Only
   inside that fold is the setup-code field, then three password fields named Access key, App
   write key and Notification write key. Pasting a code only fills the fields; "Save connection"
   is a second step.
5. Nothing ever asks for notification permission except a button inside Settings →
   Notifications (`SettingsScreen.swift:495`), so the level-up alert the game is built around never
   arrives unless the player goes looking. Each Apple Health permission (recorded workouts, sleep,
   mindful minutes, weigh-ins) is a separate Settings toggle, all off by default, and the Roadwarden
   visitor silently depends on the workouts toggle.
6. Hevy cannot be connected from the app at all; it is a secret on the server. The app does not
   say whether the world it joined has Hevy linked.

Separately, several screens claim things the shipped build does not do. They teach a player to
distrust the screen:

- The Energy card forecasts "FRESH LEGS · 1.10× XP", "LOW ENERGY · 0.75× XP" and "EXHAUSTED ·
  0.25× XP" for the next workout (`RecoveryEnergyPresentation.swift:159-166`), while production
  awards every workout at 1.00× (`fly.toml:18`, `WORKOUT_XP_FINALIZATION_POLICY =
  "immediateNeutral"`). The receipt afterwards is truthful; the forecast is not.
- What's New tells players they can walk the map with Move Points and that fight damage comes from
  their weapon (`Apps/Shared/releases.json:51, 67, 90, 110`). Neither can be reached in a release
  build (`PhoneRootScreen.swift:55-62`).
- The Wiki teaches Move Points, a currency that cannot be earned or spent.
- The Watch says "Earn a clue on your journey" when clues come from reward drops.
- Developer words reach players: "XP LEDGER", "Server-approved boosts", "Server state", "on this
  server", "app write key", "Atrophy" beside "decay", "Bag" titles despite the inventory rule, and
  a shipped sentence admitting placeholder pet art.

## Goals

1. A fresh install never leaves the player wondering what to do. Within the first screen they know
   what Ironroad is and what it needs; within one paste they are connected; within two taps each
   they have granted, or knowingly skipped, alerts and Apple Health.
2. Every reachable screen claims only what the build they hold does.
3. Nothing about credentials changes: the setup-code format, its validation, Keychain storage and
   the server stay exactly as they are. The first run reuses the existing decode and save paths.

## Non-goals

- Accounts, sign-in, per-user Hevy or a second user (`pl-accounts`, `pl-auth`, `pl-hevy-per-user`).
- The story prologue of decision 7 (`sh-prologue`).
- Opening the map, fights or the shop.
- A QR code or link that carries a setup code. A setup code is a credential, and the standing rule
  is that credential flows change only with Ollie's explicit approval; this is listed under
  decisions for Ollie.
- Changing which headline number leads Home (Power today, Total level in the spec); see decisions.
- Switching the Energy multiplier on in production; see decisions.

## Design

### 1. The welcome (first run)

A full-screen welcome is presented over the shell the first time the app opens, and again from a
new Settings row, "Show the welcome again". It is skipped for installs that are already connected
when this version first launches, so Ollie's phone is not interrupted; it is also skipped whenever
a development or UI-test launch argument is present (any argument beginning `--ironroad-`,
`--roadwarden-` or `--pause-curtain`), except `--ironroad-first-run`, which forces it for its own
test. Completion is stored in `UserDefaults` under `ironroad.firstRun.completedVersion` with the
value `1`.

The welcome is five steps, drawn in the shell's own stone-and-bronze style over the gate art, one
plate per step, with a progress mark of five pips. Every step can be left with a secondary button,
and leaving early never blocks the game.

| Step | Shown when | Title | Body | Primary | Secondary |
|---|---|---|---|---|---|
| Welcome | always | IRONROAD | Every level here is earned in real life. Ironroad reads what you record in Hevy and Apple Health and turns it into fifteen skills, rewards and collections. | BEGIN | — |
| Connect | always | CONNECT YOUR WORLD | Paste the setup code you were given. It starts with IRONROAD1. | PASTE CODE (system paste button) | I don't have a code |
| Alerts | connected | LEVEL-UP ALERTS | May Ironroad tell you when a skill levels up? Never reminders, and never between 10pm and 6am. | ALLOW ALERTS | Not now |
| Apple Health | connected | APPLE HEALTH | Choose what Ironroad may read. Raw Health data stays on this iPhone. | ASK APPLE HEALTH | Not now |
| Ready | always | YOU'RE READY | Your levels arrive with your next recorded lift, run or mindful minute. Everything here can be changed in Settings. | ENTER | — |

**Connect.** The paste uses SwiftUI's `PasteButton`, which reads the clipboard without iOS's paste
prompt. A text field beside it accepts a typed or dragged code. A valid code is decoded with
`SetupCode.decode` and saved at once through the same `ConnectionSettings.save` and `remember`
calls the Settings screen uses; there is no second "save" step. On success the plate shows:

- "Connected to Ironroad." (or "Connected to the test world." for Dev, or "Connected to your
  server." for any other address);
- a Hevy line read from the existing source-status call: "Lifting: Hevy is linked, so recorded
  lifts arrive by themselves." when the server reports Hevy configured, or "Lifting: this world has
  no Hevy link yet, so lifting levels stay still until its owner adds one." when it reports not
  configured, and nothing when the status cannot be read;
- when the code carries no app write key: "This code can show your progress but cannot change
  anything, so lamps, drops and Health XP stay locked. Ask for a full setup code to unlock them."

A bad code shows the existing `SetupCode.DecodingError.description` text under the field. "I don't
have a code" replaces the body with "Ironroad is in private testing. The person who invited you can
send a setup code. You can connect any time from Settings → Connection." and offers CONTINUE, which
skips Alerts and Apple Health (both are useless unconnected) and goes to Ready.

**Alerts.** ALLOW ALERTS calls the existing `PhoneNotificationCoordinator.requestPermissionFromUser()`.
When permission is already decided the step is skipped. Quiet hours (22:00–06:00 in the phone's own
time zone) are live (`nt-quiet-hours`), which is why the body can promise them.

**Apple Health.** Four switches, all on by default:

| Switch | What it says | Store enabled | Needs the app write key |
|---|---|---|---|
| Recorded activity | Runs, rides, swims and other recorded activity earn Endurance and Conditioning XP. | `CardioAwardStore.setEnabled(true)` | yes |
| Mindful minutes | Mindful minutes earn Prayer XP. | `PrayerAwardStore.enable()` | yes |
| Sleep | Sleep restores Energy. It never earns XP. | `RecoveryEnergyStore.setSleepRecoveryEnabled(true)` | no |
| Weigh-ins | Your recorded weight keeps strength fair to your size. | `BodyMassHealthSyncStore.setEnabled(true)` | yes |

Without a write key the three that need it are shown switched off and disabled, with the caption
"Needs a full setup code." ASK APPLE HEALTH first makes one combined HealthKit read request for the
union of the chosen types, so Apple shows a single permission sheet, then enables each chosen store
in the order above. Each store's own request then returns without a second sheet, because HealthKit
only prompts for types not yet decided. HealthKit never reveals whether reading was refused, so the
stores behave exactly as they do when switched on from Settings today.

**After the welcome.** ENTER dismisses the cover and opens the Home panel.

### 2. The launch view

The app now opens with the Home panel open instead of the bare gate. The gate stays text-free as
approved (`sh-phone-gate-release`) and remains visible whenever no panel is open. A launch with an
explicit initial destination or a development argument keeps its current behaviour.

### 3. One "not connected" prompt everywhere

A shared `PhoneConnectPrompt` replaces every unconnected dead end. It reads "NOT CONNECTED YET" and
"Ironroad needs your setup code before it can show your progress." with a CONNECT button that opens
the welcome at its Connect step. It appears:

| Where | Today | After |
|---|---|---|
| Home, latest-workout panel | "CONNECT IRONROAD" / HTTPS sentence, no button | prompt |
| Skills grid | silent level-1 seed | prompt above the grid; tiles stay as the seed |
| Adventure Log | "LOG UNAVAILABLE" with TRY AGAIN | prompt when the error is "not configured"; real failures keep TRY AGAIN |
| Inventory | bare HTTPS sentence | prompt |
| Equipment | bare HTTPS sentence | prompt |
| Challenges | "Connect to your server in Settings to see your diaries." | "Connect Ironroad to see your diaries." plus prompt |
| Strength standards | "Connect to your server in Settings to see your strength standards." | "Connect Ironroad to see your strength standards." |

`SkillsAPIError.notConfigured.errorDescription` becomes "Ironroad isn't connected yet. Add your
setup code in Settings → Connection." so any place that still shows the raw message tells the truth
in plain words.

### 4. The Energy forecast follows what the server does

The app cannot read the server's policy before a workout, but every stored workout carries the
policy it was finalised under (`RecoveryEnergyXPOutcomePayload.finalizationPolicy`). The forecast
uses the newest stored workout's policy:

| Newest workout's policy | Forecast line | "How Energy works" paragraph |
|---|---|---|
| `immediateNeutral` | "NEXT WORKOUT · FULL XP" at every balance | "Energy is your recovery reserve. Workouts spend it; rest and sleep restore it. Energy bonuses are switched off, so every workout earns full XP. Energy never blocks a workout." |
| `energyEvidence` | today's tier lines | today's paragraph |
| none (no workouts yet) | no forecast line | today's paragraph, introduced by "When Energy bonuses are on:" |

If production is later switched to `energyEvidence`, the card shows multipliers again after the
first workout scored under it, with no app release.

### 5. Copy that tells the truth

Every change below is to a release-reachable string. Exact replacements:

| # | Where | Today | After |
|---|---|---|---|
| T1 | `releases.json:51` (28 Sep) | "Flee now shows your odds to escape a fight, and costs Stamina to try." | removed |
| T2 | `releases.json:67` (27 Sep) | "Fight damage now comes from your wielded weapon's lifting skills." | removed |
| T3 | `releases.json:90` (24 Sep) | "Walk the map on your phone with Move Points." | removed |
| T4 | `releases.json:110` (23 Sep) | "Fights stay open until you win, lose or flee." | removed |
| T5 | `PhoneWikiScreen.swift` Move Points topic | shown | hidden unless the world is previewed |
| T6 | `PhoneWikiScreen.swift:129` | "…separately from health, Kinetics and Move Points." | "…separately from health and Kinetics." |
| T7 | `PhoneRootScreen.swift:1470` and `:1482` | two hints; the second ("Opens Map") wins | one hint on the Map tab: "Locked. The road is not open yet." |
| T8 | `WatchQuestsScreen.swift:14` | "Earn a clue on your journey. Your next objective will appear here." | "Clue scrolls come in reward drops. Your next one will appear here." |
| T9 | `PhoneInventoryScreen.swift:209`, `PhoneBagItemDetail.swift:31` | title "Bag" | "Inventory" |
| T10 | `PhoneBagStore.swift:85`, `:112` | "Bag updated, but couldn't be saved…", "Saved bag items couldn't be read…" | "Inventory updated, but couldn't be saved for offline use.", "Saved inventory items couldn't be read. Connect to refresh them." |
| T11 | `PhoneSkillDetailScreen.swift:508` | "<SKILL> XP LEDGER" | "<SKILL> XP HISTORY" |
| T12 | `WatchSkillDetailScreen.swift:24`, `WatchSkillGridScreen.swift:522` | "XP ledger" | "XP history" |
| T13 | `PhoneSkillDetailScreen.swift:379` | "Base XP rates apply. Server-approved boosts will appear here when active." | "Base XP rates apply. Active boosts appear here." |
| T14 | `PhoneBodyMassScreen.swift:54` | "Server state <date>" | "Last saved <date>" |
| T15 | nine "on this server" messages (survey §6) | "…isn't available on this server yet." | "…isn't available yet." (same sentence, words "on this server" removed) |
| T16 | `PhonePetsScreen.swift:31` | "Placeholder art: each pet shows its skill's icon until it is drawn." | removed |
| T17 | `ServerWorld.swift:44` (Dev summary) | "A copy you can break. Wipe it, wind its clock, start again." | "A test copy that can be reset at any time." |
| T18 | Settings row, page title and header; skill-detail ledger kind | "Atrophy" / "ATROPHY" | "Decay" / "DECAY" |
| T19 | `DecayPauseClient.swift:10` | "Connect Ironroad in Settings to read Atrophy's pause." | "Connect Ironroad in Settings to read your decay pause." |
| T20 | twelve "app write key" messages (survey §6) | e.g. "Add the app write key in Settings to rub lamps." | one shared form: "To <action>, reconnect with a full setup code in Settings → Connection." |
| T21 | `PhoneInventoryScreen.swift:149`, `:163` | "Check unfinished lamp spend", "Lamp recovery" | "Finish an interrupted lamp rub", "Interrupted lamp" |
| T22 | cardio footer, `SettingsScreen.swift` ~812 | "Bands two to five are Fitness's zones two to five." | "Bands two to five match the Apple Fitness app's zones two to five." |
| T23 | `PhoneLockedDestinationScreen` | dead code with stale "not live yet" copy | deleted |
| T24 | `docs/operations/dev-server.md` | "under 'Enter the keys myself'" | "under 'Access details'" |

The four What's New removals use the rule's own exception ("never rewrite a past entry except to
fix a mistake in it"): each line announced a feature behind a switch that is off in every release
build, which the same rule forbids. Every affected entry keeps at least one note.

### 6. Vocabulary

The welcome's strings live in `Sources/IronroadCore/FirstRunCopy.swift` and are registered with
`DisplayCopyRegistry` under a new required context, `firstRun`, at the strict instruction tier, so
the scan holds them to the rule that no screen names a training action. None uses "workout",
"session", "training", "gym", "daily" or "weekly". The forecast line "NEXT WORKOUT · FULL XP" is an
existing SwiftUI literal outside the scan and is unchanged in wording.

## Testing

- Pure logic (welcome step sequence, launch policy, setup-code connect outcome, Health type union,
  Energy forecast by policy) is unit-tested in the orchestration and core test targets.
- The registry test requires the `firstRun` context and runs the vocabulary policy over it.
- Release-log tests keep passing after the removals.
- A new UI test launches with `--ironroad-first-run`, steps through Welcome, pastes a test setup code
  (the existing UI-test setup-code fixture), sees the connected line, skips Alerts and Health, and
  lands on Home.
- Existing UI tests that assert the launch gate or the Settings connection flow are updated for the
  Home-first launch; their accessibility identifiers for the Settings connection screen are kept.
- Copy changes that tests pin are updated in the same task as the change.

## Decisions for Ollie

1. **Energy multiplier in production.** Production awards every workout at 1.00×. Keep that (the
   card now says so), or switch `WORKOUT_XP_FINALIZATION_POLICY` to `energyEvidence` so Fresh legs
   1.10× and the lower tiers apply?
2. **A link or QR code for setup codes.** It would let a friend connect with one tap instead of a
   paste. It changes how a credential travels, so it needs your approval before it is designed.
3. **Headline number.** The phone's Home leads with Power level; the Watch, the widget and the spec
   lead with Total level. Which should lead everywhere?
4. **The Map tab.** It stays visible and locked. Hide it until the road opens instead?

## Release note

One line in today's entry: "New players get a welcome that connects them, and screens no longer
promise locked features." (92 characters).
