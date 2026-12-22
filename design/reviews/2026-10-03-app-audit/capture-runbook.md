# Capture runbook, app audit of 3 October 2026

How the 29 "before" captures were taken, so each punchcard can retake its own screens the same way and save them under `after/<card>/`. Start from a clean checkout of this repository. Every build and scratch output goes on the 2 TB SSD, never the internal disk. Below, `<scratch>` is the run folder printed in step 2 and `<udid>` is the simulator created in step 4.

1. Verify the SSD. `diskutil info /Volumes/2TB_SSD_Storage` must show UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. If it does not, stop.

2. Build the two rig tools. Get a scratch run folder with `python3 -m foundry teardown new-run --repo ironroad --branch <branch> <topic>`, run from `/Users/olliepage/Developer/fleet-foundry`; it prints the folder to use as `<scratch>`. Then, from the repository root:
   `TMPDIR=<scratch>/tmp swift build --scratch-path <scratch>/swift --product ironroad-qa-server`
   `TMPDIR=<scratch>/tmp swift build --scratch-path <scratch>/swift --product ironroad-qa`

3. Create the local certificate: `./scripts/make-qa-certificate.sh`. It writes `qa/certs/localhost.crt`.

4. Create a dedicated simulator and trust the certificate in it.
   `xcrun simctl create "Ironroad QA audit" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-5` prints the `<udid>`.
   `xcrun simctl boot <udid>`, then `xcrun simctl keychain <udid> add-root-cert qa/certs/localhost.crt`.
   Warning: `ironroad-qa reset` acts on the `booted` simulator. On 3 October it wiped the Energy documents of a different booted simulator. Shut down every other simulator (`xcrun simctl shutdown all`, then boot only `<udid>`) before running `reset`. Pass `<udid>` explicitly to every other `simctl` command; never use `booted`.

5. Reset the rig: `BODY_MASS_KG=82 <scratch>/swift/debug/ironroad-qa reset`. It writes `qa/data/qa.env`.

6. Start the server: `ROADWARDEN_ENABLED=true PUSH_ENABLED=false <scratch>/swift/debug/ironroad-qa-server`. Check it with `curl --cacert qa/certs/localhost.crt https://localhost:8443/health`, which must return 200. (On master before this card it exited 74 at boot with `activityScoringVersionAheadOfFlag`; the fix is node `qa-rig-activity-flag`.)

7. Load the sample history: `<scratch>/swift/debug/ironroad-qa send full-body-a --repeat 60 --every 2d`. Total level goes from 15 to about 683. Then `<scratch>/swift/debug/ironroad-qa clock advance 1d`.

8. Build and install the app.
   `xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug -destination 'platform=iOS Simulator,id=<udid>' -derivedDataPath <scratch>/DerivedData -clonedSourcePackagesDirPath <scratch>/SourcePackages -packageCachePath <scratch>/PackageCache build`
   Never share `clonedSourcePackagesDirPath` with a concurrent build; it deadlocks.
   `xcrun simctl install <udid> <scratch>/DerivedData/Build/Products/Debug-iphonesimulator/Ironroad.app`
   `xcrun simctl launch <udid> uk.co.ollie.ironroad`

9. Before connecting, capture `00-first-launch-gate`, then Home (`01-home-fresh-install`) and Settings (`02-settings-top`, `03-settings-lower`).

10. Connect the app. In Settings, open Connection (`04-settings-connection`), choose Dev, replace the address with `https://localhost:8443`, and capture `05-settings-connection-keyboard` while the keyboard is up. Open Access details (`06-settings-access-details`) and enter `READ_API_KEY` and `APP_WRITE_API_KEY` from `qa/data/qa.env`.
    - If iOS shows "Use Strong Password?" (finding F11), capture it as `07-settings-strong-password-sheet`, dismiss it with the cross, and type again.
    - Tap Save connection, then capture the notifications panel (`08-notifications-after-connect`) and the three diary celebration pages (`09-diary-visit-1of3`, `10-diary-visit-2of3`, `11-diary-visit-3of3`). Capture the screen left after the diary closes as `12-after-diary`.

11. Capture each screen with `xcrun simctl io <udid> screenshot <file>.png`. simctl cannot write to the SSD directly, so write to a folder it can reach and copy the file across to `<scratch>/captures/`.
    - Screen points are 402 by 874 on iPhone 17 Pro.
    - Bottom rail at y of about 800: Map x 48, Home x 152, Log x 248, Settings x 343.
    - Top rail at y of about 100: Skills x 48, Challenges x 124, Inventory x 200, Equipment x 276, Wiki x 352.
    - Scroll with a slow drag, not a fast swipe (finding F49): a fast swipe is dropped.

    Credentials never appear in a capture. Screens 04 to 06 show the Connection page: capture them before the keys are typed. Screen 07 (the Strong Password sheet) is taken after the keys are typed, so the key fields must be empty or hidden behind the sheet; if a key is visible in it, clear the field and retake. Never keep a frame that shows `READ_API_KEY`, `APP_WRITE_API_KEY` or a setup code.

12. Capture the main screens in this order, with these names (they match `before/`):

    | File | Tap sequence |
    |---|---|
    | `13-home` | Bottom rail Home (152, 800) |
    | `14-home-scrolled` | On Home, slow drag upwards one screen |
    | `15-skills` | Top rail Skills (48, 100) |
    | `16-skill-chest` | On Skills, tap the Chest tile |
    | `17-skill-xp-ledger` | On the Chest skill page, tap the XP LEDGER row (200, 561). If a card renames the row, tap the same row |
    | `18-challenges` | Top rail Challenges (124, 100) |
    | `19-challenges-scrolled` | On Challenges, slow drag upwards one screen |
    | `20-inventory` | Top rail Inventory (200, 100) |
    | `21-inventory-barbell-menu` | Tap the first barbell slot (156, 240) to open its menu |
    | `22-inventory-casket-menu` | Dismiss the menu, tap the casket slot (156, 487), then Open. The casket stands sealed on the panel; tap it for the reveal, and wait for the items to settle |
    | `23-equipment` | Top rail Equipment (276, 100) |
    | `24-wiki` | Top rail Wiki (352, 100) |
    | `25-log` | Bottom rail Log (248, 800) |
    | `26-log-lifts` | Bottom rail Log (248, 800), then LIFTS (200, 237) |
    | `27-log-collections` | In the Log, tap COLLECTIONS (317, 237) |
    | `28-item-collection` | On Collections, tap a collected item. Its details open inside the panel; Back returns to the page. Scroll to the end for Pets |

    Nine of the 29 captures exist only as full-resolution PNGs on the SSD, in `Development/Scratch/ironroad/design-audit/captures/`, and have no JPEG in `before/`: `02-settings-top`, `03-settings-lower`, `06-settings-access-details`, `09-diary-visit-1of3`, `11-diary-visit-3of3`, `12-after-diary`, `18-challenges`, `24-wiki` and `26-log-lifts`. The register cites none of them as a capture today. A card that needs one as its "before" reads the PNG from that folder.

    Two screens the register cites have no capture at all:
    - F49 (the Settings panel closed by an upward swipe, never reproduced). Open Settings, then a long page such as What's new. Swipe up from the lower half of the panel five times, slowly and then fast. If the panel closes, record it with `xcrun simctl io <udid> recordVideo <scratch>/captures/49-settings-swipe.mp4`; if it does not, say so in the card's report. The finding stays `unproven` until it is reproduced.
    - Watch Home (PC4's proof list). Boot the paired watch only for this shot, as in step 11 of `docs/operations/qa-rig.md`, then `xcrun simctl io <watch-udid> screenshot <scratch>/captures/watch-home.png`, and shut the watch down afterwards. Keep it unscaled; the 1748-pixel scaling in step 13 is for the phone only. Pair one first with `xcrun simctl pair` if the audit simulator has none.

13. Store after-captures as 2× JPEG: `sips -s format jpeg -s formatOptions 85 -Z 1748 <file>.png --out <file>.jpg`, under `design/reviews/2026-10-03-app-audit/after/<card>/` with the same names. The full-resolution PNGs of the original run stay in the SSD scratch under `Development/Scratch/ironroad/design-audit/captures/`.

14. Stop the server (Ctrl-C in its terminal, or end its process by pid), and shut down the audit simulator with `xcrun simctl shutdown <udid>`. Remove the scratch run with the foundry teardown once the card merges: `python3 -m foundry teardown branch --repo ironroad --branch <branch> --apply`, run from `/Users/olliepage/Developer/fleet-foundry`.
