# Watch complications verification

**Physical follow-up:** PR #84 bounds the actual artwork passed to WidgetKit to
56 pixels. The earlier large Energy and Kinetics sources produced system
placeholders on the physical face even though these component exports passed.
The corrected **0.1.0 (1341)** build is installed and independently verified;
**88 native Watch tests / 8 suites** pass, including bitmap limits. See the
[device release record](../../../docs/operations/2026-09-13-watch-complication-release.md)
for the exact source, receipt and remaining face acceptance.

The first complication release adds selectable Fitness, Energy and Kinetics.
See the [product contract](../../../docs/product/2026-09-13-watch-complications.md)
and [native content gallery](index.html).

## Verified

- All **2,099 Swift tests / 241 suites** pass.
- All **87 native Watch tests / 8 suites** pass, including ten complication tests.
  These cover canonical Fitness/Kinetics projections, absent versus real zero
  Energy, offline cache timestamps, absent-wallet invalidation, held responses
  across connection changes, invalid payloads, exact deep links, context validation,
  seed suppression/connection clearing and native content exports.
- **33 updater/push tests** pass, including refusal to install when the embedded
  complication extension is absent or carries an older version.
- Eight unaltered native SwiftUI content exports cover colour/accented rendering,
  current/older/unavailable readings and a seven-digit Kinetics balance. The
  production views render at 52-point circular and 162-point rectangular widths,
  plus inline content. The text is legible at those sizes.
- All seven copied image exports match their original artwork bytes. The
  [hash manifest](artwork-hashes.json) names each source and copy.

These are native component exports, not screenshots of a chosen watch face.
watchOS supplies circular clipping, face tinting, corner-label geometry and
placement. Computer-use permissions were unavailable in this session, so direct
face-editor interaction is not claimed by the gallery. Manual face selection,
corner layout and VoiceOver traversal remain operator acceptance.

## Local evidence

- `/tmp/ironroad-watch-complications-final-tests.xcresult`
- `/tmp/ironroad-watch-complications-final-tests.log`
- `/tmp/ironroad-watch-complications-swift.log`
- `/tmp/ironroad-watch-complications-updater-tests.log`

## Release package

The Release iPhone, embedded Watch and complication extension all build for
**arm64 and x86_64 Simulator**, including both existing notification extensions.
[Architecture evidence](release-package.json) records the final binaries.
The normal signed physical build also passes: [signed-package.json](signed-package.json)
verifies embedding, bundle versions, WidgetKit registration metadata, shared
Keychain access and preservation of the Watch's original private access group.
No test host or bundled server-credential file is present in that installable build.

- `/tmp/ironroad-watch-complications-release.log`
- `/tmp/ironroad-watch-complications-signed.log`

The physical Watch preflight succeeded with its tunnel connected and Developer
Mode enabled. Exact installed build/source and per-device receipts follow the
normal merged-master updater; install success does not claim manual face selection.
