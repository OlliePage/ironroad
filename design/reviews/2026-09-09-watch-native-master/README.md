# Native Watch review — 2026-09-09

[Open the native gallery](index.html) and compare it with the
[approved master](../../concepts/watch/watch-master.html). Every gallery image is
an unaltered `simctl` PNG from the real SwiftUI screen. Numbers are explicitly
injected DEBUG read fixtures, not Ollie's account or a live server capture.

**Accepted for this increment:** Ollie reviewed the corrected gallery and said
“good enough, lets continue”. See [AD-018 acceptance](acceptance.md) for the exact
scope and the subsequent integration with master PR #61's push packaging fix.

There are 29 captures per size: 18 standard screens, five bottom-of-scroll views,
five larger-text views and a reduced-motion celebration. The notification image
hosts the real notification card with validated frozen preview content; it is
not evidence of OS notification delivery.

Recovery, Resources and Move Points include Ollie's follow-up: smaller moon/map
artwork, one recovery source label and equal-height resource cards. Their captures
were refreshed on both sizes; unchanged screens retain their earlier native
captures. `capture_watch_master.py --screens recovery resources move` supports
this focused update without replacing unrelated capture records.

| Gate | Result |
|---|---|
| Full Swift server/core/persistence suite | 2,082 tests / 238 suites pass on the merged formula-preserving baseline |
| Normally signed Watch Simulator tests | 76 tests / 7 suites pass, including canonical receipt, render ownership, independent/scoped reads, equipment, companion identity and new resource/artwork checks |
| iPhone Simulator build | Debug compile passes; final Release compile recorded in `verification.json` |
| Native captures | 40 mm SE 3 and 46 mm Series 11; watchOS 26.5; Xcode 26.6 (17F113) |
| Visual master | Reproducible; all 20 supplied-reference hashes validate; no embedded art changed in this implementation |
| Art validation | Fails with exactly the same 16 baseline breaches; zero new breaches (`art-validation.json`) |
| Project and roadmap generation | Recorded in `verification.json`; generated files travel with the implementation |
| Independent art critique | Partial first-round assessment archived in `critique-round-1`; not a full shipping pass |

Watch default Dynamic Type resolves to `.xLarge` in this runtime. The larger-text
captures deliberately inject `.xxxLarge`; reduced motion uses a DEBUG display
fixture while shipping code reads the system accessibility setting. Bottom
captures scroll actual native content through a DEBUG anchor. These prove layout
states, not physical setting changes, taps, gestures or VoiceOver traversal.

`captures.json` in each size folder gives image hashes and simulator identities.
Each image has a capture-provenance sidecar. `asset-manifest.json` connects source
art, exact prompts, exported sizes/hashes and native call sites. The black field
on the character is intentional; no clean-alpha export is claimed. HP uses screen
blending on the dark rail. `source-manifest.json` records the source used to build
these captures. `test-results.txt` preserves concise raw verification excerpts.

Reproduce from this checkout with a normally signed simulator app:

```sh
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Debug -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath /tmp/ironroad-watch-review build
python3 tools/design/capture_watch_master.py \
  --app /tmp/ironroad-watch-review/Build/Products/Debug-watchsimulator/Ironroad.app \
  --device <dedicated-Watch-simulator-UUID> --size 46mm
# Repeat with a dedicated 40 mm simulator and --size 40mm.
python3 tools/design/build_watch_native_review.py
```

The capture script verifies signing before installation, uses dedicated fixture
settings and skips WatchConnectivity activation. It reads no real credentials and
writes no account/server state. Raw PNGs remain next to the self-contained HTML.

See the [native implementation record](../../../docs/product/2026-09-09-watch-native-implementation.md)
for feature coverage and remaining body-growth, complete-history, inventory and
physical-release boundaries. The current presentation is accepted; those separate
data and physical checks remain open.
