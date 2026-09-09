# Accepted Watch design — physical device acceptance

The [design entry point](../../design/concepts/watch/README.md) links the visual
master, native gallery, binding contracts and completion tracker. All original
Watch design and implementation files were already on `master` through
[PR #62](https://github.com/OlliePage/ironroad/pull/62). A comparison against
fetched `origin/master` confirmed identical content before this follow-up.

Ollie then authorised physical checks and merging the confirmed work so it can
be released. This record distinguishes actual hardware evidence from Simulator
coverage and operator checks still awaiting observation.

## Hardware and installed build

- iPhone 17 Pro, paired Apple Watch Ultra running watchOS 26.6 (23U67), developer
  mode enabled. Existing app containers and Keychain state were preserved.
- Normal signed Debug phone and embedded Watch built successfully from the
  `master` application sources at `c57b5fd` (roadmap-only claim on `caabb48`).
  Both use the existing `0.1.0 (1)` version; executable and artwork hashes in
  the evidence distinguish the build rather than that unchanged version string.
- APNs metadata equals the development signature on both apps. Bundle IDs,
  phone/Watch version parity, independent-Watch flag, companion identity and
  phone HealthKit declarations pass the actual-product audit.
- Phone installed/launched at 22:48 UTC; normal Watch installed/launched at
  22:48/22:49 UTC on September 9. These are developer builds connected to the
  existing production world; they are not a TestFlight distribution.
- The repaired normal phone and Watch products at `a3d0b8d` were rebuilt and
  installed at 22:57 UTC after the physical tests. Their phone bundle contains
  no `.xctest` bundles. The later merge of master at `d7f8adc` changes no app,
  Core, test or project inputs from that qualified source.
- Both repaired normal apps launched at 22:58 UTC. Full post-merge Swift
  qualification passes **2,082 tests / 238 suites**. Both Release compile gates
  and deterministic project regeneration pass.
- The normal Watch process was still present at 23:04 UTC, more than five minutes
  after launch, with no matching crash report in that inspection. Cached data
  survived reinstallation. The final cache timestamps precede that last launch;
  they are not claimed as a fresh read after it. Fresh network-read proof belongs
  to the initial normal launch at 22:50 UTC.

## Observed checks

| Check | Result and evidence |
|---|---|
| Designs and tracker preserved on master | Pass. PR #62 and an exact content comparison; permanent entry point also linked from the repository README. |
| Signed phone/Watch build and APNs metadata | Pass. Actual built products, matching signatures/metadata and product hashes. |
| Physical installation and ordinary launch | Pass on both devices using CoreDevice; no fixture launch arguments or injected configuration. |
| Existing configuration survives the update | Pass. Watch retains its committed profile and successfully reads the same production scope after installation. |
| Automatic companion exchange | Pass. Watch persisted a fresh successful phone sync at **22:50:05.831 UTC**, followed by fresh direct reads. This does not certify a user tap on the manual sync button. |
| Watch live Skills/History/Results/source status | Pass. Saved snapshots advance at **22:50:06 UTC**, total level **126**, configured source status. |
| New Journey and Quest reads on physical Watch | Pass. New scoped snapshots saved at **22:50:06 UTC**. |
| New character/HP server read | Pending compatible server deployment. No character snapshot is present; the old server does not contain PR #62's `/watch/character` route. Unknown HP must remain unknown. |
| Earlier real APNs delivery | Pass for transport/reception on the previous physical build: [PR #63's real workout proof](2026-09-09-real-workout-push-proof.md). It does not certify this increment's celebration art or taps. |
| Physical Watch unit suite | **Pass: 77 tests / 7 suites**, zero failures/skips, on the actual Ultra after the search-path repair at `a3d0b8d`. The initial runner failure is retained separately. |
| Home/resource taps, Inventory Crown scrolling, manual sync and readability | Awaiting Ollie's hands-on result for the installed build. |
| VoiceOver, system large text/Reduce Motion, phone-away relaunch | Not performed on physical hardware. Earlier controlled Simulator evidence remains separate. |

The Watch developer tunnel intermittently timed out; retrying the read-only
container copy succeeded. Xcode's Take Screenshot control remained disabled,
so this record does not claim a captured physical screen. The 58-image gallery
continues to identify its actual Simulator origin.

## Test-host packaging repair

The initial physical test session recorded zero executed test cases and one
runner-launch failure. Its device crash report identifies `DYLD: Library missing`
for `IronroadCore_…_PackageProduct.framework`. Xcode had already copied that
framework into the test host's `Frameworks` directory, but the app's runpaths
contained only the executable directory and a Mac build-product path.

`project.yml` now explicitly inherits existing runpaths and adds
`@executable_path/Frameworks` to the Watch app. Regenerating the project changes
only that setting in Debug and Release. An explicit second embed step was
rejected during investigation because Xcode already embeds the framework; the
final change adds no duplicate copy phase. The rebuilt test host now contains
the correct runpath. Normal app content and data behavior are unchanged.

Local raw execution receipts are under `/tmp/ironroad-watch-device-acceptance/`.
The [checked-in evidence](../../design/reviews/2026-09-09-watch-native-master/physical-device-acceptance.json)
retains sanitized outcomes, exact source/product
hashes and commands. Raw app preferences, credential-bearing read scope values
and the device's broad diagnostics do not belong in Git.

The successful physical run used the existing Watch suite, with no new tests,
no skipped tests and no changes to the test implementations:

```sh
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Debug -destination 'generic/platform=watchOS' \
  -derivedDataPath /tmp/ironroad-watch-device-acceptance/build \
  -allowProvisioningUpdates build-for-testing
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Debug -destination 'platform=watchOS,id=<connected-Watch-UDID>' \
  -derivedDataPath /tmp/ironroad-watch-device-acceptance/build \
  -resultBundlePath /tmp/ironroad-watch-device-acceptance/watch-runpath-tests.xcresult \
  -allowProvisioningUpdates -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 45 \
  -maximum-test-execution-time-allowance 60 test-without-building
```

Use a new result-bundle path for a subsequent run. Reinstall the normally built
phone/embedded Watch products afterwards, as performed in this record.

## Release boundary and next work

The packaging repair, permanent design entry point and acceptance evidence form
the qualified follow-up for merging. The current visual acceptance remains AD-018.
Deploying the compatible server and observing the remaining physical interactions
are distinct release gates; installation alone does not close them.

After those release gates, the next feature dependency is the complete dated XP
read: define timezone/day boundaries, correction handling and completeness once,
then use it for both Today XP and weekly summaries. Training-driven body art,
broader inventory stacks and canonical next-unlock lookup remain the other
unfinished feature rows in the completion tracker.
