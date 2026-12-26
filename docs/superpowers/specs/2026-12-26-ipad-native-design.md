# Ironroad on iPad: design

**Date:** 2026-12-26 · **Status:** direction settled by Ollie on 26 December 2026; being built ·
**Roadmap node:** `sh-ipad-native` ·
**Drawings:** [Ironroad on iPad](https://claude.ai/artifact/YPBx41tFjRGRr81hDqJduX), 117 pages, private to Ollie ·
**Drawing sources:** [`design/concepts/ipad/`](../../../design/concepts/ipad/README.md)

The first part is for Ollie. The appendix, and the [screen-by-screen notes](2026-12-26-ipad-native-notes/),
are for whoever builds it. Everything about today's app was read from the code at
`cb8044f44`. "To confirm" marks what could not be proved from here.

## What was asked for

> I'd like you to design screens on how we can make this work natively on the iPad, using the
> full real estate of the iPad rather than just retrofitting an iPhone and enlarging it. I want
> you to actually make the app completely feel like it was made for the iPad so that when the
> user opens the iPad or their iPhone, it is a best use of that surface.

Then, after the first version of this design made the iPad a second screen to the iPhone:

> iPad can do everything the iPhone can, and in actuality the iPhone never does the recording
> anyway. [...] if you're in the gym, sometimes you bring an iPad with you to see design, to follow a
> class along, and you shouldn't have to bring an iPhone as well, when it has all the ability to be
> its own complete isolated thing. So it should work in complementary as well as substitution. And
> to all your questions, the answer should be, the most empowering option, the least frustrating,
> the most native. And then once you have all that down, then you can build it.

So success is this: open Ironroad on an iPad and nothing looks like a phone. Lists stay in view
while you read what you tapped, there is no empty middle, and it is still plainly the same game. Leave
the iPhone at home and nothing is missing. Bring both and neither gets in the other's way.

## The design in short

1. **One stone rail down the left** carries all nine tabs, in today's order and two groups. The
   page fills everything else and is joined to its tab by the same bronze neck.
2. **What you tap opens beside what you tapped it in.** On iPhone, reading one set means going
   four pages deep and tapping Back four times. On iPad the list, the thing and its detail sit
   side by side.
3. **The four figures sit at the top of every page:** Hitpoints, Power level, Energy and
   Kinetics. They no longer float over the page, so there is nothing to drag out of the way.
4. **It answers to the size of the window,** not the model of iPad. Landscape gets two or three
   panes, portrait stacks them, and a narrow window beside another app gets today's iPhone
   layout. Turning the iPad or resizing never loses your place.
5. **An iPad is enough on its own, and works alongside an iPhone.** Everything the iPhone does, the iPad
   does: Energy, Apple Health, sleep, prayer, weigh-ins, visitors and Hevy. More on this below.

The art, the lettering, the words, the colours and the rules of the game do not change. Nothing about how
the iPhone looks changes.

## What is decided

- **Decided before, and kept.** Tab order; Map locked and greyed; tapping the open tab folds the
  page away to the gate; the bell on Home and the Log only; 15 skills in one fixed order with no
  group headings; one row per lift; XP adjustments closed by default; dashed gold for an estimate
  and a gold border for today; no new pop-up sheets; no accessibility work.
- **Decided by Ollie on 26 December.** The iPad is a complete Ironroad, alone or alongside. Every open
  question takes the most empowering, least frustrating, most native answer. The answers are listed near the end.
- **My calls.** Everything else here. Any of them can be changed.

## Approaches

1. **One app, with a page layout of its own on iPad (recommended).** The same screens, figures and
   rules, arranged for the space. The game keeps its own look, one release serves both devices, and
   a fix on one is a fix on both. The price: most pages need real layout work, and what is open on
   each page has to be remembered in one place instead of inside the page.
2. **Apple's standard iPad sidebar.** Quicker, because the system supplies the sidebar and columns.
   The price: it would look like the Settings app with game art inside, and the bronze-joined page,
   which is what makes Ironroad look like Ironroad, would go.
3. **A separate iPad app.** Complete freedom. The price: two apps to build, test, release and keep
   in step for one player, and every change made twice.

Simply allowing today's app to run on iPad was tried and ruled out. It opened, but Skills became
15 nearly empty boxes and Home a strip down the middle of a black page.

## How each page uses the iPad

Landscape on a 13-inch iPad unless it says otherwise. The drawings show each one, and their own
page "Other sizes" shows the 11-inch, the mini and portrait. The names, levels and XP in them are samples.

| Page | On iPad |
|---|---|
| **Home** | Progress, forecast, Energy, recent progress and the latest workout stay on the left. The right is a work area that opens on this week's forecast, day by day, with the chosen session's XP breakdown beside it. Energy, month and comparison open there too |
| **Plan your week** | The whole page: the week across the top, the chosen day on the left, your routines always open on the right. Totals and Save never scroll away |
| **Skills** | All 15 skills stay in view. The chosen skill sits in the middle, and its XP history or a lift's record on the right |
| **Log** | The list, the workout and one exercise's sets, side by side. Lifts and Collections work the same way |
| **Challenges** | The ten diaries on the left, the chosen one open like a book on the right. Visitors get the painting at full height with their words beside it |
| **Inventory and Equipment** | One page: the bag, the worn figure and the chosen item. Drag a piece onto the body to wear it, or use its buttons. Both tabs open this page |
| **Settings and Wiki** | The list on the left, the page on the right, at a width that is comfortable to read |
| **Rewards** | The workout result, chests, celebrations, the lamp and the Forge fill the window: picture on one side, words and choices on the other |
| **First run** | The approved words, with the picture large on the left and the words and buttons on the right. The Apple Health page is there, as on iPhone. Today only the four-page welcome in Settings can be reached, so only that is in this build; the rest waits for sign-in |
| **Fight** | Drawn so the direction is known. Players cannot reach it yet, so it is not in this build |

**On an 11-inch iPad** in landscape the same panes fit, drawn for that size rather than shrunk. Three
things give way: Challenges drops "Last finished", some routine folders start closed, and a long diary scrolls.

**Portrait** keeps the rail and stacks the panes: the list or summary on top, details below.
**A window under about 700 points wide** shows today's iPhone layout.

## An iPad on its own, or beside an iPhone

**On its own.** Workouts come from Hevy and from Apple Health, and neither needs an iPhone in the room. Apple
Health is on the iPad, and iCloud carries across what an Apple Watch or another fitness app saved. So the iPad
has every switch the iPhone has: Energy, workouts, sleep, prayer, weigh-ins, visitors and alerts.

**Beside an iPhone.** Open either one, in any order. Both show the same Energy, a workout pays once, and
nobody is asked which device is the main one.

Today's app was written for one device per player, so four things have to be made safe first:

| Today, with two devices | After |
|---|---|
| A second device starts its own Energy at 100 and sends it. A tired player could then be paid as if fresh | It carries on from the account's Energy. Only a brand new player starts at 100 |
| A device with workouts from Apple Health switched off tells the server that visits are off, for the other device too | A device only says "off" if the player turned it off there |
| One session read from Apple Health by two devices might pay twice | It pays once |
| A new device plays back every old visitor reward, one after another | Old rewards count as already seen |

These help more than the iPad. A new iPhone, or the app deleted and put back, also keeps its Energy instead of
starting again at 100.

One promise stays: **sleep details never leave the device that read them.** Only the Energy figure travels.
So if last night's sleep has reached the iPhone but not the iPad, the iPad shows the last known figure with its
time, for example "62, as of 07:10", and never a guess.

## Not in this design

- Two Ironroad windows at once on one iPad. One resizable window first.
- The first-run pages after the welcome, and one sign-in for each kind of device. Both belong to the sign-in work.
- A larger iPad widget, wide versions of the painted art, or a new map or fight.
- Anything new to earn, or any change to XP, levels, drops or prices.
- Accessibility work, which belongs to the separate app.

## What would make it a failure

- A page that is a phone column with empty space either side, or a phone page stretched.
- Losing your place, or a half-typed setup code, when the iPad is turned or the window resized.
- XP, Energy or a visit changing because a second device was opened.
- Anything that sends a player back to their iPhone to finish.
- Any visible change on the iPhone that was not asked for, or any change to the Energy of a player with one device.

## Building it

Each step is its own pull request. iPad is switched on last, so master can be released at any time.

| Step | What |
|---|---|
| 1 | One Energy per player: the server's rule and its one new read, then the app following it |
| 2 | Visits, mindful minutes, weigh-ins and outings made safe with two devices |
| 3 | The rail, page frame, figures and banners |
| 4 | Skills, then Home and planning, Log, Inventory and Equipment, Challenges, Settings and Wiki |
| 5 | Rewards, celebrations and the welcome |
| 6 | Drag, pointer and keyboard shortcuts, and the iPad's own screen tests |
| 7 | Switch iPad on and add the What's new line. TestFlight, on Ollie's word |

Before "sign in with Apple" is opened to players, it must allow an iPhone and an iPad together.
As designed today, signing in on the iPad would sign the iPhone out.

## The questions, and the answers

Ollie's rule for all of them: the most empowering, the least frustrating, the most native.

1. **Second screen, or complete?** Complete, alone or alongside.
2. **Inventory and Equipment** are one page, with both tabs kept. Tapping a worn piece selects it. A "Remove"
   button takes it off.
3. **A routine or a planned session can be dragged onto a day.** Tapping still works as it does now.
4. **Skills in portrait** are five across and three down: same skills, same order, no headings.
5. **A clue scroll opens beside the bag, and loot sits beside the workout it came from,** always in view. This
   changes two earlier decisions (14 September and 4 October) on iPad only.
6. **Whether Ironroad has ever been connected on an iPad** no longer matters. The Energy rule is safe either way.

**Settled unless Ollie says otherwise:**

- XP history opens beside a skill from the start.
- A diary is an open book, with paper and a centre fold. Claim collects on the spot, as on iPhone.
- Visitor rewards are shown as large pictures instead of small rows.
- The gate keeps its painting, with side walls built from the same stones, rather than a new wide painting.
- The pets group stays in the item collection even though Pets is now in view beside it.
- Alerts work on iPad as on iPhone: asked for at the same moments, with the six choices shared.
- Where the app says "this iPhone", an iPad says "this iPad".
- The More items list opens each item beside the bag, so it can be worn or used from there.
- The fight is drawn now and built later.

---

# Appendix, for the builder

The nine notes in [2026-12-26-ipad-native-notes](2026-12-26-ipad-native-notes/) list every screen with its
exact words, states, file and line, launch arguments, reusable parts and effort. This appendix holds the
rules that cut across them. Where a note and this document differ, this document wins.

## A1. The device rule

- One value, `recordsOnThisDevice`, read once, false on iPad. **Never decide it from width:** an iPad in a narrow
  window draws the iPhone layout and still must not record.
- **Do not rely on the interface idiom alone.** Until the device family changes, Ironroad on an iPad is an iPhone
  app in a small window, and such an app is reported to be given the phone idiom (to confirm). Use the hardware
  model, so step 1 protects those installs from the day it ships.
- `permitsRefresh` false covers the four stores (`Apps/iOS/IronroadApp.swift:132-142`): every start, refresh, Settings
  switch and Health callback in them checks it. **It is not a complete lock.** These go around it and each needs its
  own guard:
  - `PhoneRandomEventStore.swift:195-200`: a blocked cardio store reads as "off", so this would send "off" for the
    whole account. No capability call on iPad.
  - `HealthKitFirstRunAuthorizer` asks Apple Health directly. The iPad skips that page.
  - `IronroadAppDelegate.swift:21-24` restarts the Health observers. Not on iPad.
  - `PhoneMindfulAwardDetailScreen.swift:159` reads Health directly from a saved preference.
  - `PhoneDiaryStore.swift:360` sends outings (nothing while cardio is off; guard it anyway).
  - `PhoneRootScreen.swift:166-169` makes ungated stores if none are passed in. Only a debug screen does so today.
- Health, sleep, prayer and weigh-in rows in Settings say the iPhone records them, and show no switch. Typing in a
  weight by hand still works.
- The guard test, at any width: no Energy upload, Energy answer, Health request, outing upload or Roadwarden call.

**Energy on screen.** The new read returns the newest stored figure, its time and whether sleep is counted
(`recovery_energy_snapshot`: `balance`, `as_of`, `sleep_source`).

- Show the stored figure with its time. For the forecast, use the server's own rolled-forward estimate
  (`shadowEstimate`, `SQLiteRecoveryEnergyXPStore.swift:812`), so it agrees with the XP a workout would really be paid.
- No reading, or none for three days: a dash on the strip and card, and the forecast uses the neutral rate and says so.
  Three days is my call; it is easy to change.
- Workout costs come from `GET /energy/workout-debits`, which exists. The upload refuses extra health fields on purpose
  (`WebhookRouter.swift:1392`); leave that as it is.
- Readings carry `store_instance_id`. Before relying on "newest", check whether the live data holds more than one.
- `PhoneEnergyCard.swift:36, 48` and the forecast (`PhoneHomeScreen.swift:96, 114`) draw the store's starting 100 when
  it is blocked, so their fix belongs in step 1.

## A2. The shell

- Keep one `PhoneRootScreen`, one `PhoneShellOverlay` and one `ForEach` of retained pages at one place in the
  tree. Never `if wide { … } else { … }` around the pages: SwiftUI would discard every page's state on a resize.
- `ShellLayout`, a pure value made from the window size: style, page frame, rail, resources, bell, banner frame,
  bottom margin. Rail at 700 points and up; back to bars below 690, so it does not flicker at the edge. Its iPhone
  values must equal today's numbers exactly, asserted at 375, 393, 402, 430 and 440.
- The neck: give `PhoneConnectedPanelShape` an edge instead of `fromTop`, and transpose the existing path for the
  leading edge.
- Resources and bell are drawn by the shell above the page, so they stay when the page is folded away. Fixed on
  iPad; the saved drag position is left alone for narrow windows.
- One root-owned `ShellPlace` holds what is chosen on each page: skill, workout, lift, diary, log tab, collection
  item, settings page, bag item, home page. Pages get bindings. Clear all of it when
  `settings.configurationVersion` changes, or a page could show the last account's row.
- A page splits by its own measured width, not the device: list and detail side by side from about 660 points of
  content; three panes from about 1,000. The list stays at one place in the tree in both forms.
- The first level of a detail pane shows no Back row. Add an environment flag that subtracts one level from
  `PhoneShellNavigationDepth`.
- Banners and toasts are capped at about 440 to 480 points, over the page, never across the window.
- One window: a hand-written scene manifest with multiple scenes false. Two would race for the same inbox and routers.
- In a floating window iPadOS puts its window buttons at the top left. The rail starts below them (to confirm on a
  device).

| Window | Page | Content under the strip |
|---|---|---|
| 13-inch landscape, 1376 × 1032 | 1254 × 969 | 1230 × 893 |
| 11-inch landscape, 1210 × 834 | 1088 × 771 | 1064 × 695 |
| mini landscape, 1133 × 744 | 1011 × 681 | 987 × 605 |
| 13-inch portrait, 1032 × 1376 | 910 × 1313 | 886 × 1237 |
| 11-inch portrait, 834 × 1210 | 712 × 1147 | 688 × 1071 |
| mini portrait, 744 × 1133 | 622 × 1070 | 598 × 994 |

Mini landscape is the hard case: 605 points of height is about a phone's, so panes scroll separately there.

## A3. Drawing rules

- House font only. Body 18, small 16, captions 15, buttons 20, card titles 26, page titles 32.
- Pixel art at the sizes the notes give. Touch targets at least 44 points.
- The chosen row wears the bronze outline and is joined by a neck to the pane it opens. One chosen row per list.
- Hover brightens only what a tap would act on. Command 1 to 9 pick tabs in rail order, Command-comma opens
  Settings, Command-R refreshes, Escape closes a floating card.

## A4. Project, scripts and tests

- `project.yml`: device family "1,2" for the app, both notification extensions and the two test targets; iPad
  orientations, all four; a dark launch colour. Regenerate with `scripts/regenerate-project.sh`.
- `scripts/verify-push-build-metadata.py:66` insists on iPhone only and must change in the same pull request;
  `scripts/prepare_testflight.py` should check that iPad is present.
- `scripts/app_check.py` gains an iPad run in the full check, never in front of a release.
- Files read by name in scan tests need their paths updated if code moves: `XPForecastScreenScanTests`,
  `HouseNumberCommaScanTests`, `HomeHeadlineTests`, `LiftIconScanTests`, `DeadButtonAreaScanTests`.
  The presentation allow-list may only shrink.
- Keep every existing identifier. New tests: `ShellLayout` at 699, 700, 834, 1024, 1194 and 1376; the neck stays
  inside its tile for each tab; rotating and crossing 700 keeps an open skill, a half-typed setup code and a scroll
  position; an old visitor reward does not replay on a new device.

## A5. What drawing it taught

Where a drawing and the app's code disagree on a word or a rule, the code wins, unless this document names the change.

- **Room.** Inside its border the 13-inch landscape page measured about 1,201 × 905 as drawn. Panes that worked there:
  Home 420 and the rest; Skills three; Log three. At 11 inches: Home's left column 384; Log 314, 382 and 303;
  routines 386; bag slots 80. The mini in portrait needs 14-point side margins for Skills.
- **Log on 11-inch is the tightest page**, about 10 points to spare. A workout with more exercises scrolls.
- **The Workouts, Lifts and Collections switch, and Achievements and Visitors, sit in the title row** in landscape.
  In portrait they drop to their own line if they do not fit.
- **XP HISTORY stays fixed** at the foot of the skill column while the lifts scroll above it.
- **The joining line is drawn only between neighbours.** A chosen item in the middle of the bag, or on the body, gets
  the bronze outline alone; a line running through other items looked like a mistake.
- **"+ Add to day" shows only on an empty day**, as on iPhone.
- **Not connected** looks the same everywhere: the padlock card, and CONNECT opening Settings at Connection.
- **Dates.** The app labels a workout with its end time; the drawings show start times. Keep the app's.
- **A small fault found on the way:** the first-forecast card would print "+0" for a day that is mostly not estimated,
  where the week view shows "?". It should show "?" too.
- **Not drawn:** the visitor's shut casket, the rare keepsake and the farewell; 11-inch and mini versions of Settings,
  Wiki and the reward pages; mini versions of Log and Challenges. They follow the same rules.

## A6. Left to the builder

Exact pane widths within the ranges in the notes; animation when a pane changes; how `ShellPlace` is split into
types; whether step 5's pages land one by one behind the width check or together.

## A7. Not proved here

What idiom an iPhone-only app is given on an iPad; whether a Health record keeps the same id on two devices; window buttons over the rail; the launch flash,
notification banner and widget on a real iPad; whether the Mac's device list reports an iPad as iOS. No tests were
run for this document. The drawings are pictures, not the app: nothing here has run on an iPad.
