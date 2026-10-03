# Capture runbook: the 3 October app audit

This is the procedure that produced the "before" captures in `before/`. Every
punchcard runs it again for its own screens and saves the results to
`after/<card>/`. The last card runs it for all 29 screens. Follow it exactly,
so the "after" capture differs from its "before" only in the fix.

The register, `docs/product/2026-10-03-app-audit-register.json`, records the
original conditions in its `audit` block:

| | |
|---|---|
| Build | Debug, from master (the "before" set used `1aca6919`; recapture from the master that holds your fix) |
| Simulator | iPhone 17 Pro, iOS 26.5 |
| Server | the local QA rig (`ironroad-qa-server`) at `https://localhost:8443` |
| Data | `full-body-a` replayed 60 times, every 2 days, from total level 15 to 683 |
| World gate | shut, by decision; nothing behind it is captured |

The rig itself is documented in `docs/operations/qa-rig.md`. This runbook
uses only the commands that document describes and links to it for detail.
Steps marked *(unverified — confirm on the Mac)* could not be checked from
the code. The first person to run one should confirm it and delete the mark,
or correct the step.

## 0. Where things go

Follow the storage rules in `CLAUDE.md`. On the SSD machine, build output
goes under `MacOffload/Development/Scratch/ironroad/<node-id>/`. On the
laptop, use a local scratch directory. The commands below use two
variables. Set them once per terminal:

```sh
export CAPTURE_SCRATCH=<scratch>/app-audit-capture   # DerivedData and raw PNGs; never committed
export QA_PHONE=<udid>                               # from step 2; never "booted"
```

Run everything from the repository root of the checkout that holds your fix.

## 1. Build and start the QA rig with the sample history

These are steps 1, 2, 4, 5 and 9 of the walkthrough in
`docs/operations/qa-rig.md`.

```sh
./scripts/test.sh
swift build --product ironroad-qa-server
swift build --product ironroad-qa

./scripts/make-qa-certificate.sh              # only if qa/certs/ is empty or expired

xcrun simctl shutdown all                     # see "Why no simulator is booted" below
scripts/qa-teardown.sh --keep-docker          # stops a QA server left running earlier
BODY_MASS_KG=<kg> swift run ironroad-qa reset # empties the rig; writes qa/data/qa.env if missing
```

In a second terminal:

```sh
swift run ironroad-qa-server
```

Wait for the `Listening` line (`url=https://localhost:8443`). Back in the
first terminal:

```sh
curl --cacert qa/certs/localhost.crt https://localhost:8443/health -o /dev/null -w '%{http_code}\n'   # 200
swift run ironroad-qa send full-body-a --repeat 60 --every 2d
swift run ironroad-qa clock advance 1d
swift run ironroad-qa clock
```

`send` prints `Total level before: 15` and a `Total level after:` line. The
"before" set was taken at 683 under scoring version 6. Write down your
figure. If it differs, the scoring changed since 3 October. That is not a
capture fault, but say so beside the captures. `clock advance 1d` settles
the last replay's Energy outcome as neutral. Log dates after this step are
about four months ahead of the Mac's calendar (the "before" Log shows
29 Jan 2027). That is the QA clock, not a fault.

**If the server will not start** and logs `the current scoring version
carries activity rules but ACTIVITY_SCORING_ENABLED is false`, something in
your environment or in `qa/data/qa.env` sets `ACTIVITY_SCORING_ENABLED=false`.
Remove it. The QA server defaults to on, as production does
(`QAServerConfigurationTests.activityScoringGate`).

**Why no simulator is booted.** `ironroad-qa reset` takes no device
argument. Its last step looks for Ironroad's Energy documents on whichever
simulator `simctl` calls `booted`
(`Sources/ironroad-qa/ResetCommand.swift`). With several devices up, it
could touch the wrong one. Run `reset` with every simulator shut down. Step
2 then erases the capture phone outright, which removes those documents
anyway. `ironroad-qa push` does take a device: always pass
`--device "$QA_PHONE"`, never `booted`.

## 2. A clean iPhone 17 Pro on iOS 26.5

Keep one simulator for audit captures only, named so it cannot be mistaken
for anything else. The first time:

```sh
xcrun simctl list runtimes | grep 'iOS 26.5'
xcrun simctl create "Ironroad audit capture" \
    com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro \
    com.apple.CoreSimulator.SimRuntime.iOS-26-5
```

*(unverified — confirm on the Mac: the runtime identifier is spelled the way
`simctl list runtimes` prints it.)* `create` prints the new UDID. Put it in
`QA_PHONE`. Afterwards, find it with
`xcrun simctl list devices | grep 'Ironroad audit capture'`.

Before every capture run, start the phone from nothing. The 00 and 01
screens are a fresh install, and uninstalling the app alone keeps its
Keychain, and therefore its saved keys:

```sh
xcrun simctl shutdown "$QA_PHONE" 2>/dev/null || true
xcrun simctl erase "$QA_PHONE"
xcrun simctl boot "$QA_PHONE"
xcrun simctl keychain "$QA_PHONE" add-root-cert qa/certs/localhost.crt
open -a Simulator --args -CurrentDeviceUDID "$QA_PHONE"
```

*(unverified — confirm on the Mac: the `-CurrentDeviceUDID` argument brings
this device's window forward. If not, choose it from Simulator → File → Open
Simulator.)*

Leave the status bar as it is. The "before" set shows the real time, Wi-Fi
and battery, so an overridden status bar would be one more difference.

## 3. Build and install the Debug app

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
    -destination "platform=iOS Simulator,id=$QA_PHONE" \
    -derivedDataPath "$CAPTURE_SCRATCH/DerivedData" build
xcrun simctl install "$QA_PHONE" "$CAPTURE_SCRATCH/DerivedData/Build/Products/Debug-iphonesimulator/Ironroad.app"
```

Do not regenerate the project. Build from a checkout that has no
`Secrets/worlds.json`, which is gitignored, so a fresh worktree never has
one. The "before" Connection page was built that way: it has no "Access is
included in this build" line. The build log should say
`note: no Secrets/worlds.json; building without stored server keys`. Only
PC9's "with bundled keys" capture differs. For it, rebuild with the file in
place and name the capture with a `-bundled` suffix.

Do not launch the app yet. The first capture is the first launch.

## 4. Capturing a screen

Each capture is an unaltered `simctl` screenshot, scaled to 2× and saved as a
JPEG beside the others for its card. The "before" JPEGs are 804 × 1748
pixels, which is the iPhone 17 Pro's 402 × 874-point screen at 2×.

```sh
capture() {  # capture <card> <name>
    mkdir -p "$CAPTURE_SCRATCH/png" "design/reviews/2026-10-03-app-audit/after/$1"
    xcrun simctl io "$QA_PHONE" screenshot "$CAPTURE_SCRATCH/png/$2.png"
    sips --resampleWidth 804 -s format jpeg -s formatOptions 85 \
        "$CAPTURE_SCRATCH/png/$2.png" \
        --out "design/reviews/2026-10-03-app-audit/after/$1/$2.jpg"
}
```

*(unverified — confirm on the Mac: `sips` resizes and converts in one call
with these flags, and the result is 804 × 1748.)*

**Name the file after the "before" capture,** for example
`after/PC4/16-skill-chest.jpg` beside `before/16-skill-chest.jpg`. The
register's `after` field points at that path, and `AppAuditRegisterTests`
fails a `closed` finding whose file does not exist. When a fix moves or
renames a screen, keep the before name so the pair still lines up. Note the
change in your report.

**Credentials never appear in a capture.** Screens 04 to 07 show the
Connection page. Capture them before pasting the setup code, or with the
access details folded away.

## 5. The screens, in order

Run the screens in this order. It is the order of the "before" run: the
fresh-install screens come before the connection, and the connection comes
before everything that needs the sample history.

The "before" set has 20 of the 29 screens: 00, 01, 04, 05, 07, 08, 10, 13,
14, 15, 16, 17, 19, 20, 21, 22, 23, 25, 27 and 28. The other nine (02, 03, 06,
09, 11, 12, 18, 24 and 26) were captured as full-resolution PNGs only. They
are on the build SSD under
`Development/Scratch/ironroad/design-audit/captures/` (see `README.md`).
Their names below are inferred from the gaps in the numbering and from the
plan's proof lists. *(unverified — confirm on the Mac: list that folder and
correct the nine names here.)*

"Cards" lists the punchcards whose findings cite the screen in the register.
Capture a screen only for the cards it lists, except in the final card's
full run.

| # | Capture | Cards | How to reach it |
|---|---|---|---|
| 00 | `00-first-launch-gate` | PC5, PC9 | Launch Ironroad for the first time (`xcrun simctl launch "$QA_PHONE" uk.co.ollie.ironroad`). It opens on the shut gate: the door, the top rail and the bottom bar. Do not tap anything first. Capture. |
| 01 | `01-home-fresh-install` | PC4, PC7, PC9 | Tap **HOME** in the bottom bar. Nothing is connected yet: total level 15, Energy 100. Capture. |
| 02 | `02-settings` *(inferred)* | — | Tap **SETTINGS** in the bottom bar. This is the Settings list. Capture. |
| 03 | `03-settings-…` *(inferred; unknown)* | — | *(unverified — confirm on the Mac: the "before" PNG names this screen.)* |
| 04 | `04-settings-connection` | PC9 | In Settings, tap **Connection**. The World picker shows **Prod / Dev**, then the summary, the address field and **Access details**, folded away. Capture. |
| 05 | `05-settings-connection-keyboard` | PC5 | Tap the address field (`https://ironroad.fly.dev` on Prod). The keyboard rises. If the software keyboard does not appear, press ⌘K in Simulator. Capture. Select the whole field and type `https://localhost:8443`. |
| 06 | `06-settings-key-entry` *(inferred)* | PC9 (proof list: "the key entry") | Tap **Access details**. The setup-code field, **Paste** and the three key fields open. Capture before anything is pasted. |
| 07 | `07-settings-strong-password-sheet` | PC9 | Tap the **Access key** field. iOS offers "Use Strong Password?" over it. Capture. *(unverified — confirm on the Mac: the sheet appears on a freshly erased simulator. It depends on iOS's AutoFill state.)* Dismiss the sheet without choosing a password. |
| — | *connect* | — | On the Mac, run `python3 tools/connection/setup_code.py --env qa/data/qa.env --url https://localhost:8443 --copy`. Simulator shares the Mac's clipboard. In the app, tap **Paste** beside the setup-code field. The address and all three keys fill in, and a tick says so. Tap **Save connection**. Never capture a frame that shows the code. *(unverified — confirm on the Mac: the clipboard reaches the simulator. If not, run `pbpaste \| xcrun simctl pbcopy "$QA_PHONE"` first.)* |
| 08 | `08-notifications-after-connect` | PC8, PC9 | Straight after saving, the Notifications panel opens on its own with "20 unread". Wait for the cards to load. Capture. Close the panel with the bell, top right. *(unverified — confirm on the Mac: the "before" run shows this panel and the diary visits within the same minute, and the order between them is not recorded.)* |
| 09 | `09-diary-visit-1of3` *(inferred)* | — | The diary celebration plays: "This visit · today", "1 of 3". Capture when it settles. Tap **Next**. |
| 10 | `10-diary-visit-2of3` | PC1 | The second visit, "2 of 3": the Dumbbell Diary, Medium. Capture. Tap **Next**. |
| 11 | `11-diary-visit-3of3` *(inferred)* | — | The third visit, "3 of 3". Capture. Tap through to close it. |
| 12 | `12-…` *(inferred; unknown)* | — | *(unverified — confirm on the Mac: probably the Home screen as the connection lands, before 13.)* |
| 13 | `13-home` | PC1, PC5, PC7 | Tap **HOME**. The Home screen shows Power level, the Energy card and Recent progress. The bell shows 20. Wait for the badge to read **UPDATED** or **LIVE**, not **CACHED** (`qa-rig.md`, step 7). Capture at the top of the page. |
| 14 | `14-home-scrolled` | PC2, PC7 | On Home, scroll down until **Latest workout** and its Energy line fill the panel. Capture. |
| 15 | `15-skills` | PC4, PC5 | Tap **SKILLS** in the top rail. This is the skills grid. Capture. |
| 16 | `16-skill-chest` | PC4, PC8 | Tap the **Chest** tile. This is the Chest page: the level, "Your Chest lifts" and the **XP LEDGER** link. Capture. |
| 17 | `17-skill-xp-ledger` | PC2, PC3, PC4 | On the Chest page, tap **XP LEDGER** (or whatever PC8 renames it to). This is the training history, newest first. Capture at the top. |
| 18 | `18-challenges` *(inferred)* | — | Tap **CHALLENGES** in the top rail. Capture at the top. |
| 19 | `19-challenges-scrolled` | PC6, PC7 | On Challenges, scroll down until **Strength standards** ("0 of 5 confirmed") and the first standard card fill the panel. Capture. |
| 20 | `20-inventory` | PC1, PC3, PC10 | Tap **INVENTORY** in the top rail. This is the coin pouch, the barbells, the caskets and the footer with **Finds**. Capture. |
| 21 | `21-inventory-barbell-menu` | none (F29 is not a fault) | In Inventory, tap the first barbell (the second slot in the top row). The item menu opens: **Equip**, **Drop**, **Examine**, **Cancel**. Capture. Tap **Cancel**. |
| 22 | `22-inventory-casket-menu` | PC6, PC8, PC10 | In Inventory, tap a clue casket (second row), then **Open**. The casket's contents appear ("Session drop" in the "before" set; PC6 moves this into the frame). Capture. **This uses up the casket.** A recapture needs a new one: go back to step 1 and start from `reset`. *(unverified — confirm on the Mac: the casket's own menu reads Open, as `PhoneInventoryScreen`'s accessibility action does.)* |
| 23 | `23-equipment` | PC5, PC7, PC10 | Tap **EQUIPMENT** in the top rail. Capture at the top. |
| 24 | `24-wiki` *(inferred)* | — | Tap **WIKI** in the top rail. Capture. |
| 25 | `25-log` | PC2, PC3, PC7 | Tap **LOG** in the bottom bar. On the **WORKOUTS** tab, the newest receipt is at the top. Capture. |
| 26 | `26-log-lifts` *(inferred)* | — | On the Log, tap **LIFTS**. Capture. |
| 27 | `27-log-collections` | PC1, PC4, PC6 | On the Log, tap **COLLECTIONS**. This shows **Item collection** and **Pets**. Capture. |
| 28 | `28-item-collection` | PC10 | On Collections, tap **Item collection**. Capture at the top. |

Screens the register cites with no "before" capture:

- **F49** (PC5): an upward swipe closed the Settings panel. It has never been
  reproduced. Open Settings → a long page such as **What's new**, then swipe
  up from the lower half of the panel five times. If the panel closes,
  record the screen as `after/PC5/49-settings-swipe.mp4` with
  `xcrun simctl io "$QA_PHONE" recordVideo …`. If it does not, say so in
  your report. The finding stays `unproven` until then.
- **F50** (PC1): the font licence. This is not a screen; no capture is
  needed.
- **Watch Home** (PC4's proof list): boot the paired watch only for this
  shot, as in step 11 of `qa-rig.md`. Capture with
  `xcrun simctl io <watch-udid> screenshot <file>.png`. Save it unscaled
  as `after/PC4/watch-home.png`, because the 804-pixel scaling is for the
  phone only. Shut the watch down afterwards.
  *(unverified — confirm on the Mac: the audit simulator needs a paired
  watch for this, so pair one with `xcrun simctl pair` first.)*

## 6. After the run

```sh
scripts/qa-teardown.sh                    # stops the QA server; deletes nothing
xcrun simctl shutdown "$QA_PHONE"
git status --porcelain                    # nothing under qa/data/ or qa/certs/
```

Commit only the JPEGs under `after/<card>/`. Then, in the register, set each
finding the capture proves to `closed`, with `guard` (the test file) and
`after` (the JPEG path). `./scripts/test.sh` must stay green:
`AppAuditRegisterTests` checks both paths exist. Add each after-capture
beside its before on the audit canvas
(<https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES>).
