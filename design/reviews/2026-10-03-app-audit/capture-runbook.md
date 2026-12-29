# Capture runbook, app audit of 3 October 2026

How to take the 29 pictures again, in one go, from one build. Rewritten on 28 December 2026. The first run,
on 3 October, tapped through a connected app by screen coordinates; the screens have moved since, and that way
is in this file's history before that date.

Every picture now starts from its own launch arguments, which show made-up data. No server is needed, no key is
typed, and nothing waits for anything else. The list below is `tools/qa/capture_audit.py`, which also takes the
pictures; `tools/qa/test_capture_audit.py` fails if the two differ or if the app stops reading an argument.

Nothing here has been run yet: it was written on a Mac that may not compile. Expect to mend a row or two.

## The run

The arguments exist only in a Debug build, and a TestFlight build installs only on a device. So the pictures come
from a Debug build of **the commit that TestFlight's build was made from**, which the release receipt names.

1. Check out that commit, in a worktree of its own. It must contain `tools/qa/capture_audit.py`.
2. Make an iPhone 17 Pro simulator on iOS 27 named `qa-audit-closeout iPhone`, and boot it. Its identifier is
   `<udid>` below. Never use `booted`.
3. Build, and run the three journeys that keep pictures. Compile on the Mac's own disk:

   ```sh
   xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
     -destination 'platform=iOS Simulator,id=<udid>' \
     -derivedDataPath ~/Library/Caches/ironroad-qa-audit-closeout/DerivedData \
     -clonedSourcePackagesDirPath ~/Library/Caches/ironroad-qa-audit-closeout/SourcePackages \
     -packageCachePath ~/Library/Caches/ironroad-qa-audit-closeout/PackageCache \
     -resultBundlePath <scratch>/audit.xcresult \
     -only-testing:IronroadUITests/IronroadJourneyTests/testFirstSignInAndSetUp \
     -only-testing:IronroadUITests/IronroadJourneyTests/testTheMapAFightAndSettings \
     -only-testing:IronroadUITests/IronroadJourneyTests/testTheDiariesAndAVisitor test
   python3 tools/qa/capture_audit.py gather <scratch>/audit.xcresult
   ```

   The first two are the journeys that every release runs, so the release's own result bundle holds their
   pictures as well. Name it to `gather` instead, and only the third has to be run.
4. The app is on the simulator now. If it is not:
   `xcrun simctl install <udid> ~/Library/Caches/ironroad-qa-audit-closeout/DerivedData/Build/Products/Debug-iphonesimulator/Ironroad.app`
5. Take everything that a launch alone reaches:
   `python3 tools/qa/capture_audit.py take --simulator <udid>`
6. For each of the 5 rows that need a touch, open it, make the touch, and take it:

   ```sh
   python3 tools/qa/capture_audit.py open 07 --simulator <udid>
   python3 tools/qa/capture_audit.py shoot 07 --simulator <udid>
   ```

   A picture goes by its whole name, or by its number where only one has it.
7. The pictures are in `after/final/`, as JPEGs of the same size as those in `before/`. Look at every one beside
   its old one, and check that it shows what its findings say. One taken too early is taken again by its name.
8. In `docs/product/2026-10-03-app-audit-register.json`, point each finding's `after` at its new picture. Close F18
   with the build's number, once `15-skills` shows a whole bar on every tile. Then no finding is open, and
   `AppAuditRegisterTests` can be told to refuse one that is.
9. Shut the simulator down, and clear the build with `python3 tools/roadmap/claim.py qa-audit-closeout --teardown`.

Never keep a frame that shows `READ_API_KEY`, `APP_WRITE_API_KEY` or a setup code. None of these launches has one:
the key fields are empty, and what is typed into the setup code field is "not a setup".

## The pictures

The names are those of the first run. A second picture of the same number is there because its findings no longer
fit on one screen. An argument of two words, such as `--ironroad-train-state LogRow`, is two arguments.

| Picture | Findings | Reached by | Exactly | The touch |
|---|---|---|---|---|
| `00-first-launch-gate` | F01 F02 | launch | `--ironroad-first-run` |  |
| `01-home-fresh-install` | F01 F02 F04 F05 | launch | `--ironroad-ui-smoke --ironroad-home-first` |  |
| `02-settings-top` | none | launch | `--ironroad-ui-smoke --ironroad-open=settings` |  |
| `03-settings-lower` | none | journey | `testTheMapAFightAndSettings` |  |
| `04-settings-connection` | F08 F09 | launch | `--ironroad-ui-smoke --ironroad-open=settings/connection` |  |
| `05-settings-connection-keyboard` | F10 | journey | `testFirstSignInAndSetUp` |  |
| `06-settings-access-details` | F09 | launch | `--ironroad-ui-smoke --ironroad-open=settings/connection/developer --ironroad-train-foot` |  |
| `07-settings-strong-password-sheet` | F11 | launch, then a touch | `--ironroad-ui-smoke --ironroad-open=settings/connection/developer --ironroad-train-foot` | Tap the empty "Access key" field. The keyboard comes and no password offer does. |
| `08-notifications-after-connect` | F12 | launch | `--ironroad-ui-smoke --ironroad-open=banner/waiting` |  |
| `08-notifications-panel` | F13 F14 | launch | `--ironroad-ui-smoke --ironroad-open=bell` |  |
| `09-diary-visit-1of3` | F37 F38 | launch | `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND=session --ironroad-ui-smoke --ironroad-diary-celebration-review` |  |
| `10-diary-visit-2of3` | F37 F38 | launch | `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND=session IRONROAD_DIARY_CELEBRATION_REVIEW_STEPS=next@2 --ironroad-ui-smoke --ironroad-diary-celebration-review` |  |
| `11-diary-visit-3of3` | F37 F38 | launch | `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND=session IRONROAD_DIARY_CELEBRATION_REVIEW_STEPS=next@2,next@3 --ironroad-ui-smoke --ironroad-diary-celebration-review` |  |
| `12-after-diary` | none | journey | `testTheDiariesAndAVisitor` |  |
| `13-home` | F03 F06 F07 F16 | launch | `--ironroad-ui-smoke --ironroad-train-state LogRow --ironroad-open=home` |  |
| `14-home-scrolled` | F15 F17 | launch, then a touch | `--ironroad-ui-smoke --ironroad-train-state LogRow --ironroad-open=home` | Drag Home up slowly until the latest workout stands whole. |
| `15-skills` | F18 F19 | launch | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-open=skills` |  |
| `16-skill-chest` | F20 F21 F22 | launch | `--ironroad-ui-smoke --ironroad-train-state LogRow --ironroad-open=skills/chest` |  |
| `17-skill-xp-ledger` | F23 F24 F25 | launch | `--ironroad-ui-smoke --ironroad-train-state LogRow --ironroad-open=skills/chest/history` |  |
| `18-challenges` | none | launch | `--ironroad-ui-smoke --ironroad-diaries-review-shell` |  |
| `19-challenges-scrolled` | F47 | launch | `IRONROAD_DIARY_REVIEW_PUSH_ID=barbell IRONROAD_DIARY_REVIEW_SCROLL_ID=barbell.medium.standard-bench-100pc --ironroad-ui-smoke --ironroad-diaries-review-shell` |  |
| `19-challenges-task` | F48 | launch | `--ironroad-ui-smoke --ironroad-diaries-review-shell --ironroad-open=challenges/barbell/task/barbell.medium.standard-bench-100pc` |  |
| `20-inventory` | F26 F27 F28 | launch | `IRONROAD_REVIEW_BALANCE=12400 --ironroad-ui-smoke --ironroad-inventory-review --ironroad-mixing-review --ironroad-kit-review --ironroad-demo-inventory` |  |
| `21-inventory-barbell-menu` | F29 | launch, then a touch | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-mixing-review --ironroad-kit-review --ironroad-demo-inventory` | Tap the Barbell in the bag. Its menu opens. |
| `22-inventory-casket-menu` | F30 F33 | launch, then a touch | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-art-slots --ironroad-review-casket-opens --ironroad-demo-inventory` | Tap the casket in the bag. It comes up sealed inside the panel, and opens on the next tap. |
| `22-inventory-casket-open` | F31 | launch | `--ironroad-ui-smoke --ironroad-sealed-reward-review` |  |
| `23-equipment` | F34 F35 | launch | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-mixing-review --ironroad-kit-review --ironroad-demo-equipment` |  |
| `23-equipment-barbell` | F36 | launch | `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-mixing-review --ironroad-kit-review --ironroad-review-equipped --ironroad-demo-equipment` |  |
| `24-wiki` | none | launch | `--ironroad-ui-smoke --ironroad-open=wiki` |  |
| `25-log` | F39 F40 F41 F42 | launch | `--ironroad-ui-smoke --ironroad-train-state LogRow` |  |
| `25-log-workout` | F39 F40 F41 F42 | launch | `--ironroad-ui-smoke --ironroad-train-state LogDetail` |  |
| `26-log-lifts` | none | launch | `--ironroad-ui-smoke --ironroad-diaries-review-lifts` |  |
| `27-log-collections` | F43 F44 F45 | launch | `--ironroad-ui-smoke --ironroad-demo-item-log` |  |
| `28-item-collection` | F46 | launch, then a touch | `--ironroad-ui-smoke --ironroad-demo-item-log` | Tap the Barbell among the items. Its own page opens. |

What some of them show now:

- `03`, `05` and `12` are photographs inside journeys that check something else. They cannot fail a journey.
- `07`: iOS no longer offers a password, because no key field calls itself one. The picture is the field with its
  keyboard and nothing over it.
- `08`: results that were waiting give one banner; `08-notifications-panel` is the bell, opened by the player.
- `19`: the strength standards are tasks of the Barbell diary now, so the diary is opened at the first of them.
- `22`: a tap on the casket brings it up at once; it has no menu.
- `26`, `27` and `28` show the page's own contents without the Log's tabs above them. `25-log` shows the tabs.

## Without a picture

- **F49** (an upward swipe closed Settings) needs none. It is settled as not a fault: a tap on the lit tab closes its
  page, by design, and `testTheMapAFightAndSettings` drags Settings up and down and then closes it that way.
- **F32** and **F50** are Ollie's decisions, and nothing on a screen proves them.
- **Watch Home** (F03) keeps `after/PC1/watch-home-island.png`. No launch argument puts figures on Watch Home, so a newer
  picture needs a Watch simulator that is signed in to the test server: step 11 of `docs/operations/qa-rig.md`.

## The old pictures

`before/` has the 20 that the register names. The other nine (`02-settings-top`, `03-settings-lower`,
`06-settings-access-details`, `09-diary-visit-1of3`, `11-diary-visit-3of3`, `12-after-diary`, `18-challenges`, `24-wiki`
and `26-log-lifts`) exist only as PNGs on the 2 TB drive, in `Development/Scratch/ironroad/design-audit/captures/`. No
finding names one of them. To show those pairs, add them to `before/` with
`sips -s format jpeg -s formatOptions 85 -Z 1748 <file>.png --out <file>.jpg`.
