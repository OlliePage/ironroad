# iPhone and watch apps

`FitnessXP.xcodeproj` contains two runnable SwiftUI targets:

- `FitnessXP` — the companion iPhone app. Its preview and reference simulator
  are configured for iPhone 17 Pro.
- `FitnessXPWatch` — the single-target watchOS app embedded in the iPhone app.

Open the project in Xcode 26 or later, choose either shared scheme, select a
matching simulator and press Run. The iPhone shell uses an OSRS-style frame:
Skills, Quests, Inventory and Worn Equipment sit across the upper rail; Home,
Adventure Log and the live/settings control sit across the lower rail; carved
pillars join them around every destination. Open Settings from that lower-right
control and enter the deployed server's HTTPS URL and `READ_API_KEY`. The key is
kept in the device-only Keychain and the latest saved connection is securely
transferred to the paired watch with WatchConnectivity. Both grids retain a
URL-scoped cache of the last successful response; `PreviewSkillState.swift` is
used only by Xcode previews.

Both targets bundle and register the unmodified RuneScape UF bitmap font from
`Apps/Shared/Fonts`. It is intentionally limited to this local prototype: the
download page and the font's embedded licence/embedding metadata disagree, so
read `Apps/Shared/Fonts/README.md` and obtain clarification before distributing
the app.

Both skill grids use the fifteen supplied illustrations from
`design/SKILL LOGOS`. Their label-free transparent derivatives live in the
shared `SkillAssets.xcassets` catalogue, so iPhone, Watch and workout XP
attribution always use the same art. `scripts/extract-skill-logos.swift`
rebuilds those assets deterministically without modifying the source designs;
the exact source-to-skill map and provenance are in `Apps/Shared/SkillAssets.md`.
The surrounding cells are rendered separately as a near-square, stepped-corner
slate lattice, which keeps live levels, progress and decay state independent of
the artwork.

The Adventure Log reads `GET /workouts` and drills into
`GET /workouts/{id}` with that same read key. Detailed exercise/set attribution
exists only for workouts scored after the server's additive workout-history
migration. Earlier awards remain honest summary-only rows; the app does not ask
the server to fetch or re-score old Hevy data.

The Skills footer contains a live Adventurer card with Total Level and Fitness
Level. Its avatar is rendered as a permanent base plus independent future
equipment and pet layers, and opens the dedicated Worn Equipment tab. That tab
currently shows eleven honest empty sockets plus a separate aggregate XP-boost
row for each of the fifteen skills; Inventory shows 28 empty backpack slots.
Every equipment value remains a dash and does not alter scoring until a
server-authoritative, idempotent drop and modifier system is implemented.

The checked-in project is generated from `project.yml` with XcodeGen 2.46.0.
You only need XcodeGen when changing project structure, not to open or run it.
