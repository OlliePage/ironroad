# Live-avatar proof — signed iPhone evidence

2026-09-08 · `ch-runtime-proof` / VS-01 · branch `codex/avatar-runtime-proof`.

**Result:** the existing technical body imports into RealityKit, skins while all
five growth weights remain applied, wears separately converted armour/weapon,
and switches map/fight treatment without changing its appearance key. Proven
in an isolated Debug lab on Ollie's iPhone 17 Pro, iOS 26.6.1. This is **not**
production character art, the finished map, or the finished fight renderer.

## Try it

The signed build is installed on the phone. Unlock it, open Ironroad, then
**Settings → Development → Avatar lab — live 3D proof**. The tests close the app
afterwards; a final automatic foreground launch was refused because the phone
had locked again. Installation and the successful on-device test run are not
in doubt, but the lab was not left open in front of the user.

For a fully isolated launch from Xcode, use the Debug `Ironroad` scheme with
`--ironroad-avatar-proof`. Remove that argument to return to the game. This
worktree does not embed server keys. The lab's sample controls cannot write XP,
Move Points, inventory, combat state or a route. Existing connection settings are
not replaced. The Settings entry retains the normal app's background services;
the dedicated launch skips connection, refresh, HealthKit and notification work.

See [conversion and runtime notes](../../tools/character/runtime/README.md) for
the reproducible commands, clip extraction, material mapping and lifecycle policy.

## Evidence

[Phone captures and measured components](../../design/reviews/2026-09-08-runtime-proof/README.md)
contain untrained/trained map views, trained/asymmetric armoured fight views and
the still Reduce Motion path. These are actual XCTest phone screenshots, not
generated concepts or composited app mockups.

The final device tests exercised:

- Untrained → trained → asymmetric presets; equipped iron cuirass and ash spear.
- Imported walking while body and armour retain all five requested growth values.
- The same appearance key across perspective map / orthographic fight switching.
- Pause, home/background, foreground resume and a sampled still-pose check.
- Reduce Motion with Walk selected and growth controls still usable.

An independent-clock attempt failed the kit-alignment check on both simulator
and phone (maximum quaternion/translation component difference ≈0.068 on phone).
The shared-clock version measured **0** in the enabled kit's corresponding
joint components during the recorded moving check. The final threshold is
0.0001, not a loosened allowance. Sampling proves that particular runtime check;
it is not a sustained timing/thermal benchmark.

## Verification record

Xcode 26.6 (17F113), iOS/watchOS 26.5 SDKs; Metal Toolchain 17F109.

| Check | Result |
|---|---|
| USDZ source-fidelity and reproducible rebuild suite | 5 tests pass |
| Signed simulator iOS unit suite | 123 tests in 20 suites pass, including 7 new proof tests |
| Simulator UI | 2 avatar tests + primary-shell navigation smoke test pass |
| Signed physical iPhone UI | 2 avatar tests pass; 35.7 seconds of test execution |
| Debug iPhone + embedded Watch build | Pass, signed |
| Release iPhone + embedded Watch build | Pass; compile check without signing |
| Release exclusion | No AvatarProof USDZ/manifest/metallib; executable contains no lab label/launch flag |
| Art entry-point validator / generated roadmap / whitespace | Pass |

The first broad simulator run used `CODE_SIGNING_ALLOWED=NO`; three existing
Keychain-backed tests reported eight assertion issues. Rebuilding with Xcode's
normal simulator signing made all 123 tests pass. No credential test or production
storage code was changed to accommodate that verification mistake.

The authoritative GLBs under `design/assets/character/` are unchanged. This work tests
their USDZ derivatives; it does not claim a fresh production-art conformance or
independent art review. The Watch companion compiled, but this task neither adds
a Watch avatar lab nor claims a newly verified Watch installation.

Local detailed results (not uploaded, and not prerequisites for viewing the
committed evidence) are in `/tmp/ironroad-avatar-runtime.zreiCj/`:
`phone-final.xcresult`, `simulator-signed.xcresult`, `test-phone-final.log`,
`test-simulator-signed.log`, and `build-release.log`.

Signed phone build fingerprints:

```text
Ironroad:             e53ab7f152d66582eaf68bb7909f3365871d653b5022b4513cccb5f893a3a029
Ironroad.debug.dylib: fb796a3876dbae659a392bf4b10136cf438327517adfc3b271a4abc7c306fb24
```

## Next milestone, not silently completed here

`ch-body-script`: produce the realistic human geometry, face, UVs, skin/cloth/
leather/metal textures and growth shapes against the approved standard. Then
freeze that body before fitting `ch-garments`, improve the registered clips under
`ch-animation`, and run conformance plus independent visual sign-off.

The lab's A-pose arms, simple gait and featureless mannequin are remaining source
art work, not the new artistic standard. Full outline/grain treatment, hero/enemy
composition, route stones/MP spending, combat-event sequencing and sustained
rendering budgets remain on their existing nodes. No production server or combat
rule was changed. PR #48's approved standards remain a prerequisite for merging
this implementation into master.
