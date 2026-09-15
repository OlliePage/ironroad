# Plan B: the app shows the baked character (S3, S1, S4, demo S2)

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Design:** `docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`
(read it first). **Contract:** `docs/character/character-contract.md` §2.11,
§8.6, §9.1–§9.6. **Python reference:** `tools/character/ironroad_character/appearance.py`
and `contract.py` (channels, key, bake id, camp states); `tests/test_appearance.py`.
**Branch:** a branch off `avatar-p1-texcoords`; the plan A agent works on the
Python side in the main worktree at the same time, so you work in your own
worktree and never touch `tools/character/ironroad_bake/`, `tests_bake/`,
`assets/character/` or the plan A files.

## Rules for the implementer

- Absolute paths, only under your worktree. Never edit
  `docs/character/character-contract.md` or anything under `tools/character/`
  except adding `tools/character/scripts/export_golden_vectors.py` (Task 1).
- Swift toolchain: Xcode 26.6 is selected; `swift build`/`swift test` work at
  the repo root for the SwiftPM targets; the app builds with
  `xcodegen generate && xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath <a scratch dir> CODE_SIGNING_ALLOWED=NO build`
  (about five minutes cold; keep one derived-data dir). `xcodegen generate`
  rewrites `Ironroad.xcodeproj/project.pbxproj`; that file is tracked, so
  restore it with `git checkout -- Ironroad.xcodeproj/project.pbxproj` before
  committing unless `project.yml` changed (adding a resource folder does
  change it: then commit both).
- `IronroadCore` is shared with the Linux server: pure Swift, no Foundation
  networking, **no CryptoKit**. Tests there use `import Testing`.
- No tool call may run longer than ten minutes; run longer builds detached to
  a log and poll.
- Test first; one commit per task; message says what and why; trailer lines
  `Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01SNMk9PsJCSHCyqyr44TMhb`.
  Do not push.
- No comment may assert a mechanism you have not just executed or read; every
  test must be one a one-line change would fail.
- Report, never patch around, anything here that is wrong against the code.

---

## Task 1 — golden vectors from Python

`tools/character/scripts/export_golden_vectors.py` writes
`Tests/Fixtures/avatar/golden-vectors.json`:

```json
{"schema": 1,
 "channels": [{"levels": {…15…}, "channels": {"mass_upper": …, "mass_lower": …, "lean": …, "bearing": …, "weathering": …, "prayer": …}}, …],
 "display": [{"channel": 449, "display": 450}, …],
 "aura_tier": [{"prayer_level": 19, "tier": 0}, …],
 "appearance_key": [{"channels": {…}, "worn": {"body": "tunic_linen"}, "aura": 1, "canonical": "…exact byte string…", "key": "…hex…"}, …],
 "camp_state": [{"idle_days": 3, "state": "restless"}, …],
 "camp_transitions": [{"from": "standing", "to": "fire", "clips": ["crossfade", "sit_down", "unpack", "light_fire"]}, …],
 "bake_id": [{"key": "…", "profile_sha256": "…", "body": "…", "clips": "…", "worn": ["…"], "camp": ["…","…","…","…"], "bake_id": "…"}, …],
 "camp_thresholds": {"standing": 0, "restless": 2, "seated": 4, "unpacked": 7, "fire": 14, "camped": 21},
 "slots_in_order": ["head", …], "camp_props_in_order": ["pack_worn", "pack_ground", "fire", "bedroll"]}
```

Cases: every vector `tests/test_appearance.py` uses (read that file and lift
its inputs), Appendix A, `PreviewSkillState`'s levels, level 1 everywhere,
level 99 everywhere, three random-looking but fixed level sets; every camp
threshold and threshold − 1; every ordered pair of camp states for
transitions; two bake ids with placeholder fingerprints and one with the real
committed fingerprints (`assets/character/*/*.manifest.json` `"fingerprint"`)
and `sha256(assets/character/profiles/journey.json)` if that file exists (it
is being written by plan A; if absent, use a fixed placeholder sha and say so
in the file under `"notes"`). Run it with the worktree venv
`.claude/worktrees/character-contract/.venv/bin/python`
and commit the JSON.

## Task 2 — `Sources/IronroadCore/Avatar/`

- `SHA256.swift`: a pure-Swift SHA-256 (`static func hash(_ bytes: [UInt8]) -> [UInt8]`,
  `hexDigest`), tested against the empty string, "abc", and a 1000-byte input
  (compare with Python's `hashlib` output pinned in the test).
- `AvatarChannels.swift`: `AvatarChannels(levels: [Skill: Int])` with the
  six channels as `Int` per-mille, `u(level) = ((level − 1) × 1000) / 98`
  with integer division, group means exactly as `appearance.channels_from_levels`
  (read it; the groups are `_MASS_UPPER_SKILLS` etc. in `appearance.py`; the
  mean is integer floor of the sum divided by the count, check), `display(_:)`
  to steps of 25 (read `appearance.display`), `auraTier(prayerLevel:)` with
  the bands from `contract.AURA_TIERS`.
- `AppearanceKey.swift`: canonical JSON exactly as Python's
  `json.dumps(payload, sort_keys=True, separators=(",", ":"))`: keys `aura`,
  `channels` (six display values in the fixed order used by Python), `key_schema`,
  `worn` (eleven entries in slot order, `null` or the id string); then SHA-256
  hex. Pin the Appendix A canonical string from `tools/character/README.md`.
- `BakeID.swift`: `bakeID(key:profileSHA256:bodyFingerprint:clipsFingerprint:wornFingerprints:campFingerprints:)`
  as the SHA-256 hex of the concatenated hex strings, no separators.
- `CampState.swift`: `enum CampState: String, CaseIterable` in order
  `standing, restless, seated, unpacked, fire, camped` with thresholds,
  `idleClip`, `enterClip`, `riseClip`, `props`; `CampState(idleDays:)`;
  `campTransitions(from:to:) -> [String]` mirroring `appearance.camp_transitions`
  (read it and the T-DET-04 tests for the exact rules: ascending chains enter
  clips, descending plays the departing rise then re-ascends from standing,
  `restless` uses "crossfade" both ways, equal → empty).

**Tests (`Tests/IronroadCoreTests/AvatarGoldenVectorTests.swift`)**: load the
JSON fixture (add it to the test target's resources in `Package.swift`) and
assert every vector. `swift test --filter AvatarGoldenVectorTests` green.

## Task 3 — `Apps/Shared/Avatar/`: atlas, store, sprite view

- `BakeAtlas.swift`: `Codable` for atlas schema 1 exactly as the design shows
  (`clips[].frames_by_yaw[yaw][i].character/props` rects with `origin`,
  `ground_by_yaw`, `sockets_by_yaw`, `canvas`, `sheet`), plus lookups:
  `clip(named:)`, `frames(clip:yaw:)`, `nearestYaw(toDegrees:)`.
- `BakeStore.swift`: `protocol BakeStore { func atlas(for bakeID: String) async throws -> LoadedBake? ; var defaultBakeID: String { get } ; var index: BakeIndex }`,
  `BundledBakeStore` reading `Bakes/index.json` from the main bundle (folder
  reference `Apps/iOS/Resources/Bakes`, added to `project.yml` as a resource;
  until plan A produces real bakes, use a **hand-made fixture** atlas under
  `AppsTests/Shared/Fixtures/Bakes/` with a 4-sprite sheet you draw in code in
  a test, and keep the real folder empty with the index only). `LoadedBake`
  holds the decoded `BakeAtlas` and the sheet as `CGImage`.
- `AvatarSpriteView.swift`: a SwiftUI view drawing one sprite: crops the
  sheet `CGImage` to the rect, draws it at `pixels_per_metre`-derived point
  scale (1 sheet px = 1 pt at the journey profile, so the 115 px character is
  115 pt tall; the map marker today is 96 pt, so scale journey sprites by
  `96 / 115`), `.interpolation(.none)`, anchored so `ground_by_yaw` sits on the
  view's anchor point. `AvatarAnimator`: an `Observable` stepping the frame
  index of the current clip on a `TimelineView(.periodic)` at
  `fps / stride`, looping for `loop` clips and holding the last frame for
  `once` clips, then calling a completion; frame 0 held when Reduce Motion is
  on.
- `AvatarPresentation`: `bakeID, clip, yawDegrees, campState`, and
  `AvatarDirector` that turns events (`legChanged(from:to:)`,
  `idleDays(_:)`) into a queue of clips per §8.6 and §9.6: on a leg change,
  play `walk` facing the chord's nearest yaw for the chord's duration (length
  in map points ÷ (root motion m per cycle × pixels per metre × sprite scale)
  × cycle seconds), then the camp state's enter chain or idle; on idle days
  change, `campTransitions` then the idle. Unit-test the director's queue
  with a fake clock.

**Tests (`AppsTests/Shared/Avatar*Tests.swift`, whatever test framework the
folder already uses)**: atlas decoding of the fixture; nearest yaw; the
director's queues for: leg 0→1 at 3 idle days; idle days 0→14 (enter chain
`crossfade, sit_down, unpack, light_fire` then `idle_fire`); 14→0 (rise chain
then `idle_stand`); reduce-motion director yields only idle frame 0.

## Task 4 — the map and the equipment screen use it

- `WorldMapAvatarMarker` takes `presentation: AvatarPresentation?` and a
  `LoadedBake?`; with a bake it draws `AvatarSpriteView` (no glow ellipse; the
  pool is in the sprite) and keeps the accessibility label; without one it
  draws today's static image so the app never regresses.
- `PhoneRootScreen`: owns an `AvatarDirector`, feeds it `avatarLegIndex`
  changes and idle days = whole days between now and the newest workout's
  end from the workouts the app already fetches (find the model; if the app
  has no workout dates offline, idle days default to 0), with DEBUG overrides
  `IRONROAD_DEMO_IDLE_DAYS` and `IRONROAD_DEMO_BAKE`. Computes the appearance
  key and bake id from the live `SkillGridViewModel` levels (or
  `PreviewSkillState` offline) and the index's fingerprints; a miss uses the
  store's default and, in DEBUG, shows a 6 pt "≈" glyph beside the marker.
- `WorldMapView` passes the presentation and, during a walk, interpolates the
  marker's position along the chord over the walk's duration instead of the
  0.45 s ease (keep the ease under Reduce Motion or with no bake).
- `PhoneAdventurerAvatar` gains an initialiser taking a `LoadedBake` for the
  equipment profile: draws yaw 0 `idle_stand` looping, a horizontal drag
  rotates through the eight yaws; the pixel-art fallback stays when there is
  no bake. `PhoneCompactAvatarStage` uses the same.

**Tests**: view-model level (director wiring, key/id computation from
`PreviewSkillState` matching the golden vector for those levels); the app
builds for the simulator; take one screenshot of the map with
`IRONROAD_DEMO_LEG=4` and one of the equipment screen using `xcrun simctl`
(boot `iPhone 17 Pro`, install the built app, launch with the env and
`--ironroad-demo-equipment`, `xcrun simctl io booted screenshot <path>`), and
name the paths in your report. Until plan A's real bakes land, the fallback
path is what you will see; say so.

## Final check

`swift test` green for `IronroadCoreTests` and `IronroadAppOrchestrationTests`;
the app builds; screenshots taken. Report commits, counts, the screenshot
paths, the branch name, and every mismatch between this plan and the code.
