# Health permission text names mindful minutes (greyed Allow was Apple's iOS 27 design)

Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a (origin/master, 10 October 2026).
Roadmap node: `tf-health-allow` (area ingest, size S).
Related PRs: #283 (draft, first-run welcome that asks for all four Health sources in one sheet). It changes when the system sheet appears, not its wording or its buttons, so there is no conflict. Health reading was introduced in #94 (workouts), #234 (body weight) and #260 (mindful minutes, prayer XP).

## Evidence

Submission marker and content hash: `testflight:local-apple:6817876444:AOAFp7XQE9T7C-igVRldsrA`, evidence_sha256 `968cc96c310ca4b979d401900e32c2070e51fc0b00cfeb41ec5b5b0ccf51f14e`.

Affected build, device, date, surface: build 3574 (about master dee1d3a8), iPhone on iOS 27.0.1, 5 October 2026 08:32 UK time. The app had been open for about an hour, so the request came from switching on a Health feature, not from first launch.

Observed symptom: the tester could not press Allow and suspected a missing App Store Connect permission. The screenshot shows Apple's own Health sheet, with the Health icon pointing to the Iron Road icon, headed "How much data would you like to share with 'Ironroad'?" and the subtitle "Choose how much historical data you'd like to include for the Health data you selected." It offers two cards, "Past 30 Days and Future Data" and "All Recorded Data and Future Data", neither of them selected. Allow is greyed out, Don't Allow is active, and a back chevron sits top-left.

Reproduction and diagnosis: Ollie re-ran the request on device on 10 October 2026. Allow became enabled as soon as one of the two history cards was tapped. The greyed button is iOS 27's design for its new historical-data step, not an Iron Road defect, and no App Store Connect setting is involved.

Coverage limitations: Apple has not documented this page; the only written description found is a developer-forum post (developer.apple.com/forums/thread/842499). The on-device check is the evidence relied on.

## Investigation and decision

Verified source at 9932471a:

- Every Health request is read-only (`toShare: []`): workouts with heart rate, active energy, resting heart rate and date of birth at `Apps/iOS/HealthKitWorkoutClient.swift:90-114`; sleep at `Apps/iOS/HealthKitSleepClient.swift:42-50`; mindful sessions at `Apps/iOS/HealthKitMindfulClient.swift:62-70`; body weight at `Apps/iOS/HealthKitBodyMassClient.swift:74-79`.
- Entitlements are correct (`Apps/iOS/Ironroad.entitlements:7-12`): HealthKit on, `healthkit.access` an empty array (it only needs `health-records` for clinical records, which Iron Road never requests), background delivery on. The sheet would not appear at all without them.
- The Health purpose string at `project.yml:96` describes sleep, workouts and body weight but never mentions mindful minutes, although `HealthKitMindfulClient` asks for them to score Prayer XP. This is the one change Ollie approved.

Decisions (Ollie, 10 October 2026):

- No change to the sheet or to any prompt around it, and no in-app hint about which history option to pick.
- No recommendation of one history option over the other.
- Fix the Health purpose string so it names mindful minutes.

Expected behaviour: the explanation iOS shows beside Iron Road's Health request names every kind of data the app reads, including mindful minutes for Prayer XP.

## Change steps

- [x] In `project.yml:96`, extend `INFOPLIST_KEY_NSHealthShareUsageDescription` to name mindful minutes and what they score. Suggested wording, keeping the rest of the sentence intact: "…reads the workouts you record there, with their heart rate and active energy, to score Endurance and Conditioning XP, reads your mindful minutes to score Prayer XP, and reads your recorded body weight to keep strength scoring current, all on this iPhone." Leave the closing privacy sentence as it is (only finished XP and recorded weight leave the phone, which stays true for prayer awards).
- [x] Run `scripts/regenerate-project.sh` so the committed `Ironroad.xcodeproj/project.pbxproj` carries the new string (it holds the `INFOPLIST_KEY_*` settings), then `scripts/regenerate-project.sh --check`.
- [x] Add one line to `Apps/Shared/releases.json` under today's London date, because the text appears on the Health permission sheet a player reads, for example "Apple Health's permission screen now mentions the mindful minutes used for Prayer XP." (100 characters or fewer, no PR or node references.)
- [x] No accessibility work (repository rule).
- [ ] Release the roadmap node with `claim.py tf-health-allow --release branch|merged --evidence <path>` as the evidence moves.

## Acceptance

- `scripts/regenerate-project.sh --check` passes, and `project.pbxproj` contains the new string in both configurations.
- `./scripts/test.sh` passes, including the `releases.json` shape checks; `scripts/tests/test_prepare_testflight.py` still passes (it only requires the string to be non-empty).
- On a TestFlight build, Settings → Privacy & Security → Health → Ironroad, or the system sheet when a Health feature is next enabled, shows the new wording that mentions mindful minutes.

## Open questions

None.

## Revision (10 October 2026, Ollie: string too long for a game)

`NSHealthShareUsageDescription` is replaced wholesale with: "Ironroad reads your workouts, sleep, mindful minutes and weight from Apple Health to earn XP and restore Energy. Only your XP and weight leave this iPhone." ("Ironroad" is the spelling used on screen.) `NSHealthUpdateUsageDescription` becomes: "Ironroad only reads the Health data you choose to share; it never changes your records." Release line: "Apple Health's permission screen is now shorter and mentions mindful minutes." There is no Watch-target Health string.
