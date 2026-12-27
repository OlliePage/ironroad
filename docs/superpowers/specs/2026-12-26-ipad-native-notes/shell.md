# The shell and everything that floats over it

Family: the frame of the app (tabs, page, gate, resource pill), the things that float over it (guide, notifications, banners, toasts, visitor notice), the sheets and covers the root mounts, the pause curtain, and the developer-only map and walk. Read at repo `cb8044f44`. All paths are under `/Users/olliepage/Developer/ironroad/`. `Root` below means `Apps/iOS/PhoneRootScreen.swift` (1,952 lines).

Read-only survey. Nothing was built or run for it, so anything about how iPadOS behaves is marked "not checked". Sizes are worked out from the code.

Contents: 1 Verdict on the frame, 2 Page sizes, 3 One shell for both layouts, 4 Every route in, 5 Screens (S1 to S20), 6 Tests that pin this code, 7 Problems, 8 Owner questions, 9 Build order.

---

## 1. Verdict on the frame

The proposed frame (side rail, one big page, slim strip) works, and the code already leans that way: the bronze outline is one shape with a neck to a tab, the panel's title row is already 44 pt with an empty right half, and the four resources are one self-contained view. Five corrections the screens force:

1. **There is a state with no page.** Tapping the open tab folds the page away and shows the gate (`ShellOverlayPresentation.select`, `selectTab` Root:1055). The resources must still be on screen then. So the strip's resources and bell are drawn by the shell, above the page, at the place the page's title row will be. They must not live inside the page's own title row, or they fade out with it.
2. **The bell is on Home and Adventure Log only.** That is a recorded decision (`docs/product/2026-09-13-phone-feedback.md`, `2026-09-13-inventory-notifications.md`; Root:447) and a UI test asserts there is no bell in Inventory. The drawings should follow it unless Ollie changes it (section 8).
3. **The narrowest iPad page is tight.** On iPad mini in portrait the page is about 622 pt wide, 598 inside its padding. "WORN EQUIPMENT" at 23 pt game font plus the four resources fits only if the resources sit at their natural width (about 300 to 330), not the 370 the pill reserves today. Put the resources at the trailing end, let them size to their content, and let the title be the one line that gives way.
4. **In a fight the frame changes** (developer builds only): resources hidden, tabs become Inventory, Home, Log, Settings. The rail has to handle four tabs as well as nine.
5. **The first page is Home.** A player launch opens Home (`ShellLaunchPolicy.opensHome`), so the first thing an iPad player sees is a full page, not the gate.

---

## 2. Page sizes

Phone today: the shell is inset 7 pt each side and 3 pt at the foot (Root:466-467). Top bar 79, bottom bar 85, side pillars 4, panel inset 4 across and 8 up and down, content padding 12, title row 44, gap 8 (`Apps/iOS/WorldMap/PhoneShellOverlay.swift:4-27`, `:201-232`). On a 393 x 852 phone the page's content is roughly 347 pt wide.

iPad arithmetic: keep the outer 7 and 3; rail 92; trailing pillar 4; 8 pt between rail and page for the neck; 4 pt trailing inset; 8 pt top and bottom; the same 12 pt content padding; title row 44 + 8 gap. So page width = window - 14 - 92 - 4 - 12 = **window - 122**, content width = **window - 146**. Page height = window - safe areas - 3 - 16, content height = page - 76. Safe areas assumed 24 top and 20 bottom (not checked; windowed apps on current iPadOS differ).

| Window | Page (outline) | Content area under the strip |
|---|---|---|
| 13" landscape 1376 x 1032 | 1254 x 969 | 1230 x 893 |
| 11" landscape 1210 x 834 | 1088 x 771 | 1064 x 695 |
| mini landscape 1133 x 744 | 1011 x 681 | 987 x 605 |
| 13" portrait 1032 x 1376 | 910 x 1313 | 886 x 1237 |
| 11" portrait 834 x 1210 | 712 x 1147 | 688 x 1071 |
| mini portrait 744 x 1133 | 622 x 1070 | 598 x 994 |
| narrowest rail layout 700 wide | 578 | 554 |

Two consequences for every other family of screens:

- Short landscape is the hard case. Mini landscape gives 605 pt of content height, about the same as a phone. Two columns must scroll separately there.
- Below about 640 pt of content width a list and a detail side by side do not both fit at phone sizes. Suggested rule for all families: split when content is 660 or wider (list 260 to 320, detail the rest); below that, one pane at a time with Back, as on the phone. That puts mini portrait (598) and the 700 pt window (554) on one pane, and 11" portrait (688) on a narrow split. The choice must be made from the measured page, never from the device or orientation.

---

## 3. One shell for both layouts

### 3.1 The rule

**Never write `if wide { PadShell(...) } else { PhoneShell(...) }` around the pages.** SwiftUI treats the two branches as different views. Crossing 700 pt (rotating a mini is not enough, but Split View, Stage Manager and resizing are) would throw away every retained page: navigation stacks, scroll positions, an unsaved setup code in Settings, the map's zoom, an open item in Inventory.

Keep one `PhoneRootScreen`, one `PhoneShellOverlay`, and one `ForEach(shell.retainedDestinations)` at one fixed place in the tree. Only numbers change with width, plus the tab bars, which hold no state.

What already survives a resize, because it is in the root and not in a layout: all stores and routers (Root:5-126), `shell`, `wikiTopic`, `challengesPresentation`, `settingsPresentationID`, `skillsPresentationID`, all covers and tasks. That is most of it.

### 3.2 The new value: `ShellLayout`

A small `Equatable` struct in `Apps/Shared/Orchestration/` (that folder is a Swift package target without SwiftUI, so use a small enum of its own for the edge, not `SwiftUI.Edge`), computed from the `GeometryProxy` size and `inFight` inside `shellPresentation` (Root:297), so it can be unit tested without a simulator.

```swift
struct ShellLayout: Equatable {
    enum Style { case phone, pad }          // pad when size.width >= 700
    let style: Style
    let well: CGRect                        // the world, and where pages may go
    let panel: CGRect                       // the outline of the open page
    let rail: CGRect?                       // pad only
    let resources: CGRect?                  // pad: fixed. phone: from the saved drag position
    let bell: CGPoint                       // centre of the bell
    let noticeFrame: CGRect                 // banners and toasts: centred, capped
    let pageBottomMargin: CGFloat           // phone 68, pad 16
    func sourceEdge(for: ShellDestination) -> ShellEdge   // phone .top/.bottom, pad .leading
    static func make(size: CGSize, inFight: Bool) -> ShellLayout
}
```

Put it in the environment (`\.shellLayout`) so pages can read the style and the bottom margin without new parameters. Phone values must equal today's numbers exactly; a unit test should assert that for 375, 393, 402, 430 and 440 wide.

Give the threshold a little slack while a window is being dragged: go to the rail at 700, back to bars below 690. Otherwise the shell flickers at the boundary.

### 3.3 The tree, before and after

Today (Root:297-470): background; `GeometryReader`; world between two pillars; `PhoneShellOverlay` with the retained pages; an invisible boundary used by tests; the floating pill; top bar, spacer, bottom bar; then overlays for the guide, notifications, equipment toast and the bronze boundary.

After, same order and same identities:

1. World, at `layout.well`. Unchanged content.
2. `PhoneShellOverlay(layout: ...)`. Same view, frames from the layout.
3. The resource strip: the same `PhoneResourceIsland`, positioned at `layout.resources`. On the phone that is the dragged position; on iPad it is fixed and the drag gesture is off. Keeping one view keeps its anchor for the guide.
4. Tabs. This is the only `if`: `if layout.style == .pad { rail } else { top bar; spacer; bottom bar }`. The bars hold no state, so losing their identity costs nothing.
5. The same overlays, positioned from the layout.

`PhoneShellTabFrames` is reported by each tab button in the `"phone.shell"` coordinate space (Root:1724-1729). The rail reports the same key, so the neck finds its tab with no other change. During a switch the old frames may be missing for one pass; `PhoneShellOverlay.source` already falls back to `.zero`, which would draw the neck at the top left for a frame. Keep the last known frame instead.

### 3.4 What must be split out of the root

| Piece | Today | Change |
|---|---|---|
| `PhoneFrameNavigationBar`, `PhoneNavigationIcon` | private, Root:1671-1743, 1842 | Move to `Apps/iOS/WorldMap/PhoneShellTabs.swift`. Pull the button out as `PhoneShellTabButton` with an axis. Two containers: `HStack` bar and `VStack` rail. |
| Frame numbers | `PhoneShellOverlayLayout.wellFrame` (`PhoneShellOverlay.swift:20`) | Move into `ShellLayout`; keep the constants. |
| Outline shape | `PhoneConnectedPanelShape(source,panel,fromTop:)` (`PhoneShellOverlay.swift:91-139`) | Replace the Bool with an `Edge`. For `.leading`, swap x and y of both rectangles, build the existing top path, and transform it back with `CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)`. No new drawing. |
| Page title row | `PhoneShellOverlay.swift:205-213` | Give it a trailing inset equal to the strip's width on iPad so a long title stops before the resources. |
| Bottom scroll margin | `.contentMargins(.bottom, 16 + 52)` (`PhoneShellOverlay.swift:217`) | From the layout. The 52 exists only because the pill covers the foot of the page. |
| Pill position and drag | `floatingResources(in:)` Root:704-732 | Phone only. Leave the two saved fractions (`ironroad.shell.resource.horizontal` / `.vertical`, Root:81-82) alone on iPad, so a phone-width window still opens with the player's own placement. |
| Overlays | Root:418-456, 472-491, 639 | Frames from `layout.noticeFrame`, with width caps. |
| Fight and journey cards | Root:1336-1463 | Leave. Developer only. |
| Lifecycle, routers, covers | Root:494-935 | Leave where they are. Three scan tests look for some of these lines in this file (section 6). |

`opensFromTop` has two jobs: it picks the edge of the neck, and it decides which pages close when a fight begins (Root:524-530). Only the first changes. Keep the property for the second.

### 3.5 Selections that must be lifted

The rest of the "never loses its place" rule is about pushed pages. Today these live inside the pages:

| Page | State today | File |
|---|---|---|
| Home | unnamed `NavigationLink`s; the forecast's `nudgeDestination` is already in its store | `PhoneHomeScreen.swift:186, 305`, `XPForecast/…HomeBlock` |
| Skills | one `NavigationLink` per tile | `PhoneSkillGridScreen.swift` (about line 33) |
| Adventure Log | `logTab`, `selectedLift`, `drop`, `collectionDetail`; workout link | `PhoneAdventureLogScreen.swift:39-42, 311` |
| Challenges | `achievementsPath`; the section is already lifted | `PhoneDiaryViews.swift:34` |
| Inventory | `examinedCopyID` and the sheet items | `PhoneInventoryScreen.swift` |
| Worn Equipment | a link | `PhoneEquipmentScreen.swift:141` |
| Settings | links, `showsConnection`, unsaved connection fields | `SettingsScreen.swift:23-55, 58, 265, 287` |
| Wiki | already a binding (`wikiTopic`, Root:80) | |

Recommended: one root-owned `@StateObject ShellPlace` holding a selection per page (skill, workout, lift, diary, log tab, collection item, settings page, inventory item, home page). Each page gets a binding. The page itself then decides, from its own measured width, whether to show one pane or two:

- **One pane:** `NavigationStack(path:)` whose path is derived from the selection.
- **Two panes:** the list, and beside it the detail for the selection.

So that the list keeps its scroll position across the change, the list must stay at one place in the tree. The simplest shape that does this is an `HStack` that always contains the list and a detail column, where the detail column covers the whole width in one-pane mode (offset over the list) and sits beside it in two-pane mode. `inFrameDetail` (`PhoneShellNavigationDepth.swift`) already draws a detail over a page with a Back row, so the one-pane case has an existing component. Pages that push several levels (forecast, skill to workout to exercise) keep a `NavigationStack` inside the detail column only.

Rules:

- Clear every selection when `settings.configurationVersion` changes. Home, Skills and others are keyed on it today so that a page never resolves an old account's row (comment at Root:1220-1222). The lifted store would silently break that if not cleared.
- `PhoneShellNavigationDepth` adds the "Back" row to any page at depth 2 or more (`PhonePanelNavigation`). The first level of a detail pane must not show it. Add an environment flag, for example `isDetailPane`, that subtracts one level.
- Tapping the Skills tab makes a fresh stack so the grid shows (Root:1060-1063, `skillsPresentationID`). In two panes the grid is always visible, so do not reset there; the player's chosen skill should stay.
- Settings drafts stay as `@State` in `SettingsScreen`. They survive because the view's identity does not change. Do not move keys into a shared store.

### 3.6 Several windows

`INFOPLIST_KEY_UIApplicationSceneManifest_Generation: true` (`project.yml:100`). An app that supports several scenes on iPad would build a second `PhoneRootScreen` with its own copy of every store, while both windows share one inbox and the same singleton routers (`PhoneDiaryPushRouter.shared`, `PhoneBonusWeekendRouter.shared`, `PhoneForecastNudgeRouter.shared`, `EquipmentDiscoveryNotificationSelection.shared`). Two windows would race for the same push and could both open a cover. Set `UIApplicationSupportsMultipleScenes` to false for the first iPad release and check it in the built Info.plist (not checked here: no iOS plist was available, only the Watch's).

### 3.7 Project settings this family needs

`project.yml`: `TARGETED_DEVICE_FAMILY: 1` for the app (line 102) to `"1,2"`; the notification service (183) and notification content (221) extensions to match, or rich notifications will be missing on iPad; test targets (245, 260). Add `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad` with all four; line 101 (iPhone portrait) stays. The widget is already `"1,2"` (152).

---

## 4. Every route in

Where each one lands today and where it must land on iPad. "Page" means select that tab and open the page if it was folded. In two-pane pages the right-hand pane shows the named thing and the list highlights it.

| From | Code | Lands today | iPad |
|---|---|---|---|
| Widget tap `ironroad://widget/skills` | `PhoneSkillsWidgetPublisher.swift:111`, Root:494 | Skills; closes guide, result, notifications, visitor | Skills page. Keep the chosen skill |
| Push: workout result | `RemoteNotificationRouting.swift`, `PhoneOutcomeInbox` | Result cover. If the payload cannot be read, the notifications panel | Same cover (S16). Panel under the bell |
| Push: progress update | same | Nothing to open | Same |
| Push: achievement diary | `PhoneDiaryPushRouter`, Root:608-622 | Celebration cover if there is one, else Challenges, Achievements, that diary | Challenges page, Achievements, diary open in the right pane |
| Push: bonus weekend | `PhoneBonusWeekendRouter`, Root:629 | Home | Home, top of page |
| Push: plan nudge, week ahead | `PhoneForecastNudgeRouter`, Root:634 | Home, forecast block | Home; forecast block in view |
| Push: plan nudge, training day or power day | same | Home, pushed session page | Home with the session in the right pane |
| Push: plan nudge, session slipped | same | Home, pushed plan day | Home with the plan in the right pane, that day selected |
| Push: equipment found | `EquipmentDiscoveryNotificationSelection` (`EquipmentDiscoveryClient.swift:49`), `PhoneDiscoveryNoticeModifier` | "Item found" sheet | Same, centred (S11) |
| Result arrives while the app is open | `PhoneOutcomeInbox` | Banner (S6), or small XP toast (S7) | Same, capped width |
| Results waiting at launch | `launchRule` | 0 nothing, 1 the result cover, 2 or 3 the waiting banner (S8), 4 or more the notifications panel. After a change of connection, always waiting | Same rule |
| Result's own button | `routeStoredAction` Root:1098 | view workout: Log. view levels or skill: Skills. open loot or equipment: Inventory. visitor or diary: Challenges. bonus weekend or plan: Home | Same pages. The action carries no identity today beyond the outcome, so the right pane shows its normal default; for "view workout" the outcome has a workout ID and the Log should select it |
| Result's "Adventure Log" button | Root:544 | Log | Log |
| Notification row | `PhoneNotificationOverlay` | Marks read, opens the result cover | Same |
| Visitor: "Continue" | `advanceRandomEvent` Root:1019 | Challenges, Visitors | Challenges page, visitor pane |
| Visitor: finished | same | The page the player was on, or the gate | Same |
| Hitpoints or Energy in the strip | Root:714 | Home | Home |
| Power level in the strip | Root:704-732 | Guide popover (S4) | Guide under the figure |
| Kinetics in the strip | same | Inventory | Inventory |
| Guide: "All routes & how it works" | Root:431 | Wiki, "Power & total level" | Wiki page, topic in the right pane |
| Home's Power level help | Root:1199 | same | same |
| CONNECT or NOT CONNECTED | `openConnection` Root:1070 | Settings, fresh, at Connection | Settings with Connection in the right pane |
| Settings: connected with a full code | Root:1167 | Home | Home |
| Settings: "See the welcome" | `PhoneFirstRunHost` | The welcome tour over everything | Same |
| Settings: close | Root:1164 | Folds the page to the gate | Same |
| Fight begins (developer) | Root:524 | Closes any page opened from the top row, or Map | Same rule |
| Fight ends (developer) | Root:524 | Closes the fight bag | Same |

There is no Handoff, Spotlight, Siri or universal link route in the app.

`openDestination` never folds an open page; only `selectTab` toggles. Keep that split on iPad.

---

## 5. Screens

### S1. The shell (tabs and page frame)

**Name and view.** No player-facing name. `PhoneRootScreen.shellPresentation`, Root:297-702; `PhoneShellOverlay`, `Apps/iOS/WorldMap/PhoneShellOverlay.swift:162`. Always present.

**Shows, top to bottom.**
1. Top bar, 79 pt, stone: SKILLS, CHALLENGES, INVENTORY, EQUIPMENT, WIKI. Icon 38 pt over a 12 pt game-font label. Challenges has a 9 pt dot when a visitor is present.
2. The world behind: in release the closed gate (S2), darkened by 0.55 black when a page is open.
3. The open page: dark green slate at 68 per cent over the gate, 1.5 pt bronze outline, 14 pt corners, a 36 pt neck to the chosen tab. Title in capitals, 23 pt yellow game font: HOME, SKILLS, ADVENTURE LOG, CHALLENGES, INVENTORY, WORN EQUIPMENT, SETTINGS, WIKI. Pushed pages add "‹ Back" under the title.
4. The resource pill (S3), over the foot of the page.
5. Bottom bar, 85 pt: MAP (greyed, cannot be tapped in release), HOME, LOG, SETTINGS. Icon 50 pt, label 13 pt.

Selected tab: yellow label on bronze at 22 per cent. Others muted. In a fight: no top bar; the bottom bar becomes INVENTORY, HOME, LOG, SETTINGS.

**What makes it iPhone-shaped.**
- Five tabs across the top and four across the bottom, each stretched to fill (Root:1705, 1723, `frame(maxWidth: .infinity)`). At 1376 wide the top tabs would be 270 pt each with a 38 pt icon.
- `wellFrame` takes 164 pt of height for bars (`PhoneShellOverlay.swift:20-26`). In 834 pt landscape that is a fifth of the screen.
- The outline only knows top and bottom (`fromTop`, `PhoneShellOverlay.swift:91`).
- 68 pt spare at the foot of every page for the pill (`:217`).
- Portrait only, iPhone only (`project.yml:101-102`).

**iPad, landscape.** Stone rail 92 pt on the left, full height, same stone surface and 1 pt bronze edges. From the top: SKILLS, CHALLENGES, INVENTORY, EQUIPMENT, WIKI; at the foot: MAP (greyed), HOME, LOG, SETTINGS. This keeps the settled order and grouping (top row above, bottom row below). Any spare height is plain stone between the two groups; no headings. Tile height is the rail height divided by nine, held between 56 and 92 pt: 92 on 13", about 87 on 11", about 77 on mini. Icons 50 pt in every tile (the top row's 38 was only for lack of width), labels 12 pt, 1 pt bronze line between tiles. Selected tile: today's bronze tint and yellow label, with the 36 pt neck leaving its trailing edge and joining the page outline. One page fills the rest (section 2). Page title at the left of the strip; resources and bell at the right.

**iPad, portrait.** The same, with a wide stone gap between the two groups. No change of structure.

**Always visible.** Rail, strip. **Scrolls.** The page only. If the window is shorter than nine 56 pt tiles (504 pt), the rail scrolls.

**Taps.** A tab opens its page. The open tab folds the page away to the gate, as today. Nothing chosen: a player launch opens Home.

**Pointer and keys.** Hover: the same bronze tint at about half strength, with `.hoverEffect`. Command 1 to 9 pick the tabs in rail order (Map does nothing while locked), Command comma opens Settings, Escape closes whichever floating thing is open. Do not add focus handling or labels; the repo's no-accessibility scan would fail on those, and does not catch `keyboardShortcut` or `hoverEffect`.

**Code.** L. Everything in section 3. Reusable as is: tab button body, stone surface, `PhonePanelReveal` (works for any edge), the retained pages, page fade.

**Launch arguments.** Shell with real figures: `--ironroad-ui-smoke --ironroad-demo-activity-receipts --ironroad-home-first`. Other pages: replace the last with `--ironroad-demo-skills`, `--ironroad-demo-log`, `--ironroad-demo-inventory` or `--ironroad-demo-equipment`. Without one of these the app opens on the gate.

---

### S2. The closed gate

**Name and view.** No name on screen; it is what is behind every page. `PhoneClosedWorldView`, Root:1828. Reached by tapping the open tab, or Settings' close.

**Shows.** One picture: a studded double door in a stone arch, two torches, two blue banners, steps below. No text. The pill floats over it. When a page is open it is dimmed and shows through the page faintly.

**iPhone-shaped.** The art is 995 x 1580 pixels, portrait. `scaledToFill` (Root:1834) in a landscape well of about 1266 x 985 scales it by 1.27 and cuts off half its height; the crop is centred, so it shows the middle of the doors with no arch top and no steps. 1.27 is not a whole number, so the pixels are uneven. In a 13" portrait well (922 wide) it fits at 1.0 with the sides trimmed slightly.

**iPad, landscape.** The picture at exactly 1 point per pixel, centred, with its keystone near the top (align to the top, not the centre), and plain stone wall either side to the edges of the well. The side walls can be the outer 40 to 45 px column of the art, which is plain wall, mirrored and repeated; that needs no new art but the seam should be looked at. New wide art would be better (section 8).
**iPad, portrait.** The picture at 1 to 1, aligned to the top; 13" shows nearly all of it.

It matters more than it seems: on the phone the gate is mostly hidden, but at 68 per cent opacity it is the texture behind every iPad page, across 1250 pt.

**Code.** S. One view. Pages do not know about it.

**Launch arguments.** `--ironroad-ui-smoke` (not connected) or `--ironroad-ui-smoke --ironroad-demo-activity-receipts` (with figures).

---

### S3. The resource pill, and its "NOT CONNECTED" state

**Name and view.** No name. `PhoneResourceIsland` Root:1863, `PhoneResourceCapsule` Root:1886, placed by `floatingResources(in:)` Root:704. On every page except in a fight.

**Shows, left to right.** Heart and Hitpoints; sword and Power level; boot and Energy; coin and Kinetics. Icons 21 pt, numbers 17 to 18 pt game font with thousands commas; "—" when unknown. Not connected: one button, "NOT CONNECTED".

**Taps.** Hitpoints and Energy: Home. Power level: the guide (S4). Kinetics: Inventory. NOT CONNECTED: Settings, Connection. The whole pill can be dragged anywhere in the well, and the place is remembered.

**iPhone-shaped.** Width `min(370, well - 44)`, floating over content because there was no room for a fixed place (Root:704-732). Pages pay 68 pt at the foot for it.

**iPad, both ways up.** The same capsule, fixed in the strip at the trailing end, sized to its contents, vertically centred on the title. When a page is folded it stays exactly there, over the gate. The bell sits to its right on Home and Log; on other pages the resources move to the edge or, better, keep a constant position with the bell's 44 pt left empty so they never shift between tabs. Not draggable. Same taps. Hover highlights one fact at a time. NOT CONNECTED appears in the same place.

**Code.** S. Position and gesture only. `PhoneResourceCapsule` is reusable unchanged. Check that the tap areas are full height in the narrower fit.

**Launch arguments.** Figures: `--ironroad-ui-smoke --ironroad-demo-activity-receipts`. Not connected: `--ironroad-ui-smoke`.

---

### S4. The Power level guide

**Name and view.** "NEXT POWER LEVEL" (or "POWER LEVEL" at the top level). `PhoneFitnessGuide`, `Apps/iOS/PhoneFitnessGuide.swift`; placed at Root:418-443. Reached from Power level in the pill, or "Power level {n}" on Skills.

**Shows.** Sword icon; "NEXT POWER LEVEL"; "{current} → {next}"; "Suggested routes · choose any one"; up to three rows of skill icon, name, "{n} XP", "+{gain} level(s)"; button "All routes & how it works".
Other states: "You have reached the highest Power level."; "Train several skills together to reach your next Power level."

**iPhone-shaped.** Fixed 264 pt wide (`PhoneFitnessGuide.swift:71`). Already a popover, so little is wrong. It covers the well with an invisible button to catch taps outside (Root:420).

**iPad, both ways up.** The same card, 300 pt wide, hung under the Power level figure in the strip, or under "Power level {n}" on Skills. `FloatingResourcePosition.guideFrame` already places it below when there is room and keeps it on screen. The page stays readable around it. Tap outside or Escape closes it. "All routes & how it works" opens the Wiki page with that topic in the right pane.

**Code.** S. Width from the layout; the fallback anchor at Root:424 should use the layout.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-skills`, then tap "Power level". No argument opens it directly.

---

### S5. The bell and Notifications

**Name and view.** "NOTIFICATIONS". `PhoneNotificationOverlay`, `Apps/iOS/PhoneNotificationOverlay.swift`; mounted at Root:446-450. The bell is on Home and Adventure Log. The panel also opens from the waiting banner, from four or more waiting results at launch, and from a push that cannot be read; the bell then shows while the panel is open whatever the page.

**Shows.** Bell, 23 pt in 44, with a red count ("99+" at most); filled when open. Panel: "NOTIFICATIONS"; "Up to date" or "{n} unread"; "Mark all as read" and "Clear all"; then rows. A level-up row: "Congratulations!", a two-column grid of skill tiles, and a "Power level" row. Other rows: 40 pt icon, title, body. Each has a date and a chevron, and a dot when unread.
Empty: a bell and "All clear". Just cleared: "Notifications cleared" and "Undo". Errors: "Notifications couldn't be loaded. Try again shortly." and "Notifications couldn't be saved. Try again shortly."

**iPhone-shaped.** The panel is nearly full width on a phone (`maxWidth: 390`, line 23), so it dims everything to 45 per cent black, including the tabs (line 18). Its height limit is the well minus 76 (Root:450). `topInset` is the well's top plus 16 because the bell shares the title row by overlap, not by layout.

**iPad, both ways up.** The same panel, 400 pt wide, dropped from the bell at the top right of the page, growing to at most the height of the page. The page behind stays visible and only lightly dimmed (about 0.2), and the rail is not dimmed. Level tiles stay two across. A tap outside or Escape closes it; there is no close cross (settled). A row opens the result cover. Two panes (list and the result beside it) would need the result to stop being a cover; that is the workout-result family's call, and it is not needed for this panel to work.

**Code.** S. Position, width, dim. The long-history branch (more than eight rows, line 90) uses the full height limit and will be very tall in portrait; cap it at about 720 pt.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-demo-bundled-worlds=dev --ironroad-demo-connection-backlog`, then connect in Settings: 20 results arrive. Then open the bell on Home.

---

### S6. The result banner

**Name and view.** Titled by the result. `PhoneOutcomeBanner`, `Apps/iOS/PhoneOutcomeBanner.swift`; mounted at Root:472-479. Slides from the top when a result arrives while the app is open.

**Shows.** 48 pt round icon; title, one line, 21 pt game font; body, up to two lines, 13 pt; the action in small capitals ("Connect to view the full result" when the key cannot fetch it); a chevron; a close cross. When levels went up it is instead a parchment notice with a ring and rays. Tap opens the result cover; the cross dismisses.

**iPhone-shaped.** Full width less 15 pt each side (Root:475), over the top tab bar on purpose. It is laid out by `GeometryReader` and contains a `Spacer`, so at 1376 it would be a 1346 pt strip with its text at one end and its cross at the other.

**iPad, both ways up.** The same banner, 480 pt wide at most, centred over the page (not over the window, or it would sit off-centre against the outline), 8 pt below the top. It covers the title strip for as long as it is up, which is the phone's behaviour with the tabs. The rail stays clear.

**Code.** S. `noticeFrame` in the layout. The transition is `offset(y: -160)` (Root:478) and is still right.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-demo-forge` for the result itself; for the banner while the app is open use the small toast's argument (S7) or the backlog in S5.

---

### S7. The small XP toast

**Name and view.** "{Skill} +{xp} XP". `PhoneSmallCelebrationToast` and `PhoneWorkoutOutcomeBanner`, `Apps/iOS/PhoneSmallCelebrationToast.swift`. Replaces the banner for a small gain, not in a fight, when its text fits in two lines.

**Shows.** Skill icon 29 pt, one line of text, a few drawn sparkles. Two seconds. Tap opens the full result.

**iPhone-shaped.** Stretches to full width (`:24`), padded down by the height of the top tab bar (`:154`, `topRailHeight`), and asks whether the text fits using the full width (`:151`). On iPad there is no top bar, so it would hang 79 pt too low.

**iPad, both ways up.** 360 pt wide, centred on the page, just under the strip so the resources stay readable. Pass the capped width to `PhoneWorkoutXPToastLayout.fits`, or long texts will pass the test and then be cut.

**Code.** S.

**Launch arguments.** `--ironroad-demo-workout-xp`; it appears after about three seconds and lasts two. Set the environment variable `IRONROAD_XP_TOAST_REVIEW_SECONDS=60` to hold it.

---

### S8. The "workout updates" banner

**Name and view.** "{n} WORKOUT UPDATES". `PhoneOutcomeWaitingBanner`, Root:1760. At launch with two or three unseen results, or after connecting.

**Shows.** Log icon 45 pt; "{n} WORKOUT UPDATES"; "Your workout results are ready."; button "Oldest"; a bell button that opens Notifications.

**iPhone-shaped.** Full width, same place as S6.

**iPad.** Same frame as S6: at most 480 pt, centred over the page. "Oldest" opens that result; the bell opens the panel at the page's top right.

**Code.** S. Same change as S6.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-demo-bundled-worlds=dev --ironroad-demo-connection-backlog`, then connect in Settings.

---

### S9. The equipment toast

**Name and view.** "Equipped: {item}" (also "Found: {item}"). `PhoneEquipmentToastOverlay`, `Apps/iOS/PhoneSmallCelebrationToast.swift`; mounted at Root:451-456. After putting something on.

**Shows.** Item art, one line, two seconds. Not shown with a banner, a celebration or a fight.

**iPhone-shaped.** Padded 25 pt each side of a full-width toast (Root:454).

**iPad.** Same as S7: 360 pt, under the strip, centred on the page.

**Code.** S. **Launch arguments.** None that is reliable. `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory`, then equip an item, should show it (not checked).

---

### S10. A visitor arrives, and the visitor's cover

**Name and view.** "A visitor has arrived", then the visitor's name (default "The Roadwarden"). `PhoneRandomEventArrivalBanner`, `Apps/iOS/PhoneRandomEventViews.swift:101`, mounted at Root:639. After 700 ms it opens `PhoneRandomEventEncounter` as a full-screen cover (Root:562). It only happens on the gate, Home, Skills, Challenges, Wiki or Map, with no keyboard and nothing else in front (Root:943-952).

**Shows.** Banner: the two lines on cream with a bronze edge. Cover: "IRONROAD", "Skip", the scene, and a button that is "Continue", "Open casket" or "Return" by stage. The Challenges family owns the cover's contents.

**iPhone-shaped.** The banner is full width (`:107`). The cover's scene is at most 350 pt tall (57 per cent of the height), so on a 1032 pt tall iPad it leaves a large empty foot.

**iPad.** Banner: 480 pt, centred over the page, same frame as S6. Cover: keep it full window, because it is meant to interrupt. Centre a stage about 560 pt wide with the scene above the text and button. In landscape under 800 pt tall, put scene left and text right.

**Code.** Banner S. Cover M, with the Challenges family. The shell's gating rules do not change.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-visitor-qualification`. A single stage: `--ironroad-roadwarden-proof --roadwarden-beat=<stage> --roadwarden-grade=greater`.

---

### S11. Item found

**Name and view.** "Item found". `PhoneEquipmentDiscoveryScreen`, `Apps/iOS/PhoneEquipmentDiscovery.swift`; presented as a sheet at `:147` by `PhoneDiscoveryNoticeModifier` (Root:552). From an "equipment found" push, or at once if the app is open.

**Shows.** Title "Item found" and "Done". "EQUIPMENT FOUND"; art 210 pt; COMMON, UNCOMMON or RARE; the item's name; what it does, one line each; "{n} in inventory", "Equipped · {n} in inventory" or "No longer in inventory · Saved find"; a warning ("Replaces {item}.", "Replaces a two-handed weapon.", "Replaces any worn weapon."); buttons "Equip" and "Keep in inventory"; "Reward recorded" afterwards. Loading: a spinner. Failure: the error in words.

**iPhone-shaped.** One centred column (`:53-101`). The content already stops at 620 pt (`:24`), and iPadOS shows a sheet as a centred card, so it works today without a change.

**iPad, both ways up.** The same centred sheet, about 620 x 460 (`.presentationSizing(.form)` or a fixed frame), in two columns: art at 210 on the left with the rarity under it; name, facts, ownership, warning and the two buttons on the right. The page and rail stay visible, dimmed, behind. On a phone-width window it is today's column.

**Code.** M: one `HStack` or `VStack` choice by width. It must stay the same `.sheet(` line, or `presentation-allowlist.txt` needs changing. The name uses the system serif font; leave it.

**Launch arguments.** `--ironroad-equipment-discovery-proof` (environment `IRONROAD_FIND_ID` picks the item). This shows it as a page, not as a sheet over the shell.

---

### S12. Not connected

**Name and view.** "NOT CONNECTED". `PhoneConnectPrompt`, `Apps/iOS/PhoneConnectPrompt.swift`. At the top of Home, Skills and other pages with no server set.

**Shows.** A pixel padlock, 64 pt; "NOT CONNECTED"; button "CONNECT". It goes to Settings, Connection, at the setup code.

**iPhone-shaped.** The card is full width (`:22`), which gives a 1230 pt slab holding one small padlock.

**iPad.** The same card at 360 pt, centred in the page. If the page would otherwise have two panes, show the card alone in the whole page, not in one pane with an empty one beside it. The same button also stands in the strip (S3), in the same words.

**Code.** S. One `maxWidth`. Each page family decides what else shows with it; this family recommends nothing else.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-home-first`.

---

### S13. The pause curtain

**Name and view.** "Your place is kept". `PhonePauseCurtain`, `Apps/iOS/PhonePauseCurtain.swift`; Root:353. Drawn over the world, under the pages, while skill decay is paused. So it is seen with the page folded.

**Shows.** Two velvet curtains with a celestial pattern, and a tag in the middle. Titles: "Your place is kept", "Welcome back", "Checking your pause", "Pause status unconfirmed". Details: "Until {day month}", "Last checked: until {date}", "Connect to check your pause.", "Skill decay resumed.", or an error. Button "Resume", then "Resuming…". On Resume the curtains gather and draw aside.

**iPhone-shaped.** Each curtain is half the width at full height (`:251-253`). The 1024 x 1536 texture is stretched to fill `2 x leaf width` by the height with no regard for its shape. On a phone that is close to right; in a 1266 x 985 well it is squashed to about half height, so the stars become ovals and pixels are uneven. The fold maths is in fractions of the leaf with two broad folds each (`PhoneCurtainFoldMath.h`, `PhoneCurtainFold.metal`), so on iPad each fold is over 300 pt wide: heavier cloth, not broken. The tag stops at 236 pt (`:83`).

**iPad, landscape and portrait.** The curtain fills the well to the right of the rail; the rail stays in use, as the tabs do today. Draw the texture at a whole-number scale and repeat it, or fill by its own shape and crop; never stretch it. Tag 300 pt, centred. The resources stay at the top right over the curtain, as the pill does now.

**Code.** M, for the texture. The tag is S. Look at the fold count on a real iPad before touching the shader.

**Launch arguments.** Alone: `--ironroad-pause-curtain-proof`, with `--pause-curtain-sequence`, `--pause-curtain-error`, `--pause-curtain-saving` or `--pause-curtain-open`. In the real shell: `--ironroad-pause-curtain-shell-proof` (add `--pause-shell-fail-resume` for the error).

---

### S14. The map page (developer builds only)

**Name and view.** "MAP". `PhoneParchmentMapScreen`, `Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift`. **Locked in release:** the tab is greyed and cannot be tapped (Root:1057, 1720).

**Shows.** A parchment chart (900 x 1200 units) with a dashed route, landmarks, "THE MOOR", "WOODLAND", "YOU ARE HERE"; controls "−", "+", "Fit", "You"; under it the chosen landmark and a line such as "You are here · Lowlands", "Campfire · 2 legs ahead" or "Position unavailable"; "Tap Map again to fold away".

**iPhone-shaped.** A 3:4 chart fitted into a tall page, with the words beneath (`:32-60`). Zoom, pan and the chosen landmark are `@State` and survive if the page keeps its identity.

**iPad, landscape.** Chart on the left at its own shape, as tall as the page (about 670 x 893 on 13"); on the right a column of about 400 with the chosen landmark and its line, and the controls beneath. Nothing chosen: where the player is. **Portrait:** chart full width, words below, as now. Trackpad pinch zooms; drag pans.

**Code.** M. Low priority, since no player can open it. For the release design, draw the tab greyed and nothing else.

**Launch arguments.** `--ironroad-ui-smoke --ironroad-demo-world --ironroad-demo-map --ironroad-demo-journey-leg=8`.

---

### S15. The world, walking and fighting (developer builds only)

**Name and view.** `WorldMapView` (`Apps/iOS/WorldMap/WorldMapView.swift`), the walk cards (`journeyOverlay` Root:1382), the fight cards (`fightOverlay` Root:1336), `FightScreen` and `FightBagScreen` (`Apps/iOS/Fight/`). Only with `--ironroad-demo-world` or `--ironroad-demo-fight`; players see the gate.

**Shows.** The painted region with route markers and the traveller. Walk cards: "Walk to {place}?", "{n} legs · {n} Move Points", "Not now", "Walk"; "Carry on"; "Try again"; "Dismiss"; and the messages in `JourneyWalkCopy` (`Apps/Shared/Orchestration/JourneyWalk.swift:342`). Fight: enemy plate, stage with "TURN {n}", a line of what the enemy will do, cards in hand, actions, prayers. Bag: "BAG", "Food and potions. A play takes one and ends nothing.", or "Nothing to eat or drink."

**iPhone-shaped.** The region is 1024 x 1536 points (`WorldMapRegion.swift`). A landscape well of 1266 is wider than it, and `WorldMapCamera.clamp` answers 0 when the content is narrower than the view, so the map sticks to the left with a blank strip at the right. The fight was drawn for 348 x 675 (preview in `FightScreen.swift`). Walk cards stop at 300 (Root:1441) and are fine.

**iPad.** Do not design now. The least that must be right: centre the map when it is narrower than the view, and hold the fight to a centred column about 560 wide. `design/style/fight.png` fixes how a fight is framed (traveller bottom left, enemy further off to the upper right), so any wide version is a separate art decision.

**Code.** S for centring; L for real layouts.

**Launch arguments.** World: `--ironroad-ui-smoke --ironroad-demo-world --ironroad-demo-journey-leg=8`. Fight: `--ironroad-ui-smoke --ironroad-demo-fight`.

---

### S16. Full-screen covers the shell mounts

Their contents belong to other families. What the shell must do:

| Cover | Mounted | On iPad |
|---|---|---|
| Workout result, `PhoneWorkoutOutcomeScreen` | Root:531 | A full-screen cover fills the whole iPad window. Its phone column would be lost in it. Recommended: keep the cover, two columns inside |
| Visitor, `PhoneRandomEventEncounter` | Root:562 | S10 |
| Diary celebration, `PhoneDiaryCelebrationView` | Root:577 | Built on a 390 x 844 stage; keep full window and centre the stage at a whole-number scale |

A cover survives a resize because its item is in the root. `UIApplication.shared.eventHasSystemPresentation` (`PhoneRandomEventViews.swift:502`) stops two covers meeting; it asks whether the window's root has anything presented, so an iPad popover made with `.popover` would count and hold back a visitor. That is one more reason to draw the guide and Notifications in the shell, as now, and not as system popovers.

**Effort in this family:** none. **Launch arguments:** result `--ironroad-ui-smoke --ironroad-demo-forge`; common drop `--ironroad-ui-smoke --ironroad-common-drop-proof --common-drop-mode <mode>`; diary `--ironroad-ui-smoke --ironroad-diary-celebration-review`.

---

### S17. The welcome, as the shell sees it

`PhoneFirstRunHost` (`Apps/iOS/FirstRun/PhoneFirstRunHost.swift`, applied at Root:744) hides the whole shell and draws the welcome over it, on first launch and from "See the welcome" in Settings. The shell needs no change: it is above both layouts and keeps its own step, so a resize does not restart it. Its gate backdrop is the same portrait art as S2 and has the same landscape crop. The welcome's own pages belong to their own family. **Effort:** none here. **Launch arguments:** `--ironroad-first-run --ironroad-first-run-step=<n>`.

---

### S18. The bonus weekend on Home

Only a route here: a push opens Home (section 4). To see it: `--ironroad-bonus-weekend-proof`. The Home family owns it. **Effort:** none here.

---

### S19. The forecast's alert

A system alert whose text is `xpForecast.actionMessage`, with "OK" (Root:1205). It is on the root because the plan is changed on pages above Home. System alerts are centred on iPad and need nothing. If the plan opens in a right-hand pane the alert still shows. **Effort:** none. **Launch arguments:** none.

---

### S20. Things that look like shell but are not shown

- `connectionState` is worked out (Root:1465) and passed to the bottom bar, which never draws it. Do not design a connection badge from it.
- `unseenOutcomeCount` is always 0 (Root:401, 413), so the count badge on Home and Log tabs never appears. Do not draw one on the rail.
- The visitor dot on Challenges is real; keep it, on the rail icon's top right.

---

## 6. Tests that pin this code

- `Tests/IronroadCoreTests/XPForecastScreenScanTests.swift` looks in `PhoneRootScreen.swift` for `xpForecast.follow(workoutCoordinator)`, the refresh on return from the background, the calendar-day-changed block and Home's `refreshWorkoutProgress` closure. Leave those in the root.
- `HouseNumberCommaScanTests.swift:267` looks there for `IronroadStyle.numberText(value,`. If `PhoneResourceCapsule` moves out, update the path in the same change.
- `presentation-allowlist.txt` lists the root's three covers and the discovery sheet by file and exact line. Moving them needs new paths; adding one "needs the owner's decision". This design adds none. The scan matches `.sheet(` and `.fullScreenCover(` only, not `.popover(`.
- `typography-allowlist.txt` pins system fonts by file and line, including the waiting banner's in the root.
- `NoAccessibilityScanTests.swift` fails on any word containing "accessibility" other than an identifier.
- `AppsTests/iOS/PhoneWorkoutPresentationTests.swift` builds `PhoneRootScreen(...)` directly; keep the initialiser. It also checks that a connection change clears old rows, which is the test that would catch an uncleared `ShellPlace`.
- UI tests rely on phone geometry: the pill being draggable, `phone.shell.resource-boundary`, panel heights, and no bell in Inventory (`IronroadInventoryNotificationTests`). They should keep running on iPhone; iPad needs its own small set.
- Keep every identifier: `phone.navigation.<map|home|skills|adventure-log|quests|inventory|worn-equipment|bag|settings|wiki>`, `phone.shell.overlay`, `phone.shell.overlay.hidden`, `phone.resources.*`, `phone.notifications.*`, `phone.outcome.*`, `phone.panel.back`.

New tests worth having: `ShellLayout` equals today's numbers at phone widths; the rail appears at 700 and no page falls outside the window from 700 to 1400; the neck stays within its tile for every tab; a resize across 700 keeps an open skill, a half-typed setup code and a scroll position.

---

## 7. Problems

1. A plain `if wide` around the shell would lose the player's place (3.1).
2. Several windows would share one inbox and one set of push routers (3.6).
3. Window controls: on current iPadOS a windowed app has its close and resize buttons at the top left, which is where the rail's first tab is. The rail must start below them when windowed (not checked on a device).
4. Banner, waiting banner, small toast, equipment toast, visitor notice and connect card all stretch to full width: Root:475, 486; `PhoneSmallCelebrationToast.swift:24`; `PhoneRandomEventViews.swift:107`; `PhoneConnectPrompt.swift:22`.
5. The small toast is pushed down by the height of a bar that will not exist: `PhoneSmallCelebrationToast.swift:154`.
6. `PhoneSealedRewardPanel.swift:142` adds the pill's overlap to its own foot; on iPad that is a gap for nothing.
7. The gate and curtain art are portrait: Root:1834; `PhonePauseCurtain.swift:251`.
8. The neck knows only top and bottom: `PhoneShellOverlay.swift:91`.
9. A detail pane would show "‹ Back" with nothing to go back to: `PhoneShellNavigationDepth.swift`, `PhonePanelNavigation`.
10. Tapping Skills makes a new stack and would drop the chosen skill: Root:1060.
11. Pages keep a phone column inside: Settings, Home at 520 pt (`SettingsScreen.swift`, `PhoneHomeScreen.swift`); Skills has three fixed columns whose height comes from the page (`PhoneSkillGridScreen.swift`). Widening the page alone changes nothing on these; each needs its own layout.
12. Keyboard: the shell ignores the keyboard's safe area (Root:469) and Settings makes its own room (`SettingsScreen.swift:1034-1036`). A floating or split iPad keyboard reports a different frame. Also, `keyboardVisible` (Root:644) holds back visitors and celebrations; with a hardware keyboard only the shortcut bar shows, and whether that counts was not checked.
13. The phone link to the Watch (`WCSession`) does not exist on iPad. `ConnectionSettings.swift:916` guards it, but Settings copy that mentions the Watch will be wrong there; the Settings family should check.
14. The world map sticks to the left when the well is wider than the art (developer only): `WorldMapView.swift:64`, `WorldMapCamera.clamp`.
15. The page is 68 per cent see-through over a detailed picture. Behind 350 pt of text that is quiet; across 1250 pt it will be busier. Judge it on the drawings before changing `surfaceOpacity`.

---

## 8. Owner questions

1. **Bell.** On iPad there is room for the bell on every page. Today it is on Home and Adventure Log only, by decision. Keep that, or show it everywhere on iPad? Recommended: keep it as decided until Ollie says otherwise.
2. **Gate art.** The gate and the curtain are portrait pictures. Frame the existing gate with plain wall in landscape, or commission wide versions? Recommended: frame it now, wide art later.

Not questions: tapping the open tab still folds the page to the gate (settled, 8 September 2026); Map stays locked and greyed; tab order is settled; one window only at first is a technical choice.

---

## 9. Build order

1. `project.yml` to iPad, one window, all four orientations. S.
2. `ShellLayout` with tests, phone numbers unchanged. S.
3. Tabs out of the root, rail added, neck from the left. M.
4. Resources and bell in the strip; notices capped; guide and Notifications placed. S to M.
5. Gate and curtain in landscape. S and M.
6. `ShellPlace`, the detail-pane flag, and the first two-pane page (Skills is the simplest: one kind of item, one list). L, then each family follows the same pattern.
7. Pointer, keys, iPad UI tests. S.

Steps 1 to 4 already give a usable iPad app with phone-shaped pages in it, so they can land first behind the width check without touching any iPhone.
