# Watch complication physical release, September 13

## Corrected release

[PR #84](https://github.com/OlliePage/ironroad/pull/84) merged at
`5f944bc4831bdd5e474b9d76d0da56329d173b57`. The corrected **0.1.0 (1341)** Watch
app then completed the normal `make update-watch` flow: build, all profile checks,
installation, independent version readback and an Apple-accepted update notice.
The run did not update the phone. Receipt:
`.git/ironroad-updates/runs/20260913T195808Z-dc994b3b/receipt.json`.
The [committed installation evidence](evidence/2026-09-13-watch-complication-install.json)
records the version and result without device identifiers or credentials.

Ollie subsequently confirmed that the icons and values render. His physical
screenshots show the Energy/Fitness selector previews and a Kinetics balance of
8 on the face. This proves the blank-placeholder fix. He rejected the visual
design: the coin becomes a white silhouette and repeated names waste the small
slots. That design revision is tracked separately by `sh-complication-art`;
functional acceptance does not claim acceptance of that appearance.

## Installed build and provisioning repair

The physical Watch accepted and independently reported **0.1.0 (1332)**, source
`027f8325116004f22df9e3f20899e296ed2b7e04`. The app contains the Fitness, Energy
and Kinetics WidgetKit extension from PR #82. The phone remains at build 1318;
this follow-up selects only the Watch.

The original complication wildcard profile was validly signed but omitted the
Watch. Only that stale cached profile was moved to the protected
`.git/ironroad-updates/profile-backups/` directory. Xcode automatic signing then
created a fresh wildcard profile on September 13 at 19:30:49 UTC with the Watch
included. Both app and extension passed signature, identity, source/version and
device-eligibility checks before installation. No certificate, pairing, connection
credentials or app data was reset.

Physical Xcode destinations repeatedly failed during debugger preparation even
with the developer disk image reporting usable and compatible. The updater now
builds for a generic platform and checks actual hardware membership in every
selected embedded profile before installing. A preliminary version query can
fail while installation succeeds; that query now serves only as an optimization.
Post-install version matching remains mandatory, with one read-only retry after
an interrupted connection. Installation itself is not automatically retried.

## Evidence and remaining face qualification

- Signed generic Watch build: `.git/ironroad-updates/runs/20260913T193017Z-02dbfd4f/`.
- Successful native install: September 13, 20:38 BST.
- Independent installed-app query: September 13, 20:40 BST, build 1332.
- Consolidated receipt and Apple-accepted update notice:
  `.git/ironroad-updates/runs/20260913T194548Z-complication-readback/receipt.json`.
- Updater/push regression suite: **43 tests passed**.
- Shared Swift suite: **2,099 tests / 241 suites passed**.
- Native Watch suite with the bitmap correction: **88 tests / 8 suites passed**,
  including nonempty bitmap pixel limits and production view exports in colour
  and accented modes. Result: `/tmp/ironroad-watch-complication-bitmap-tests.xcresult`.

Ollie's physical screenshots show Fitness's selector preview rendering a sword,
sample value and label, while Energy and Kinetics show system placeholder blocks.
The chosen circular Kinetics slot also shows those blocks. Therefore installation
alone did not complete the complication release.

The extension's network cache was present and updated on the Watch. Its shared
Keychain group matches the app's installed entitlements and expanded Info.plist
value. The image sources differ substantially: Fitness selects an 88-pixel 2x
image, Energy a 128-pixel 2x image, and Kinetics an unscaled 1,254-pixel image.
The correction rasterizes all three to a maximum of 56 pixels before SwiftUI
passes them to WidgetKit, retaining the existing artwork and face tinting.
The source art is unchanged. This bounds both the archived image and its bitmap
memory, unlike a small layout frame around a large source image.

The corrected candidate at `31edc93` also passed the normal signed Watch build,
signature and packaged metadata checks, plus explicit eligibility checks for the
physical Watch in both embedded profiles. Build receipt:
`.git/ironroad-updates/runs/20260913T195441Z-50ca86f6/receipt.json`.
The later physical screenshots above complete functional face acceptance for
this repair. They are also the starting evidence for the requested art redesign.
