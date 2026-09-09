# Ironroad phone workout loop

Open [the review gallery](index.html) for nine native captures of the completed
local workout loop. The single `PhoneRootScreen` retains Ironroad's stone frame,
side pillars and eight tabs: Skills, Quests, Inventory, Worn Equipment, Map, Home,
Adventure Log and Settings. The [initial Inventory capture](inventory-empty.png)
and [Adventure Log capture](history-journal.png) are linked separately, making
eleven PNGs in this directory.

All images are actual signed Debug iPhone Simulator screenshots from 9 September
2026, with production phone source `58fc9ef`. Its 34 focused checks passed,
including the unchanged native density/reachability test. The configured
acceptance passed at test-only checkpoint `9fd66fa`, with that same production
source. The images were inspected for visible content and credentials, then
copied byte-for-byte. They are not mockups or recomposited artwork. The earlier
115 model/hosted/navigation checks at `11f2fa7` remain historical evidence;
their screenshots and the earlier configured captures have been replaced here.

The configured run used the real HTTPS API of a disposable local QA server and
the captured `qa/fixtures/full-body-a.json` workout at the 80 kg server default.
It used normal Settings setup and the ordinary webhook path, without an app
fixture mode. The exact test
`IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats`
passed once, with zero failures, skips or expected failures. It proved total
level **15 → 151 → 15**, the **82.4 kg** manual reading and zero unread results
after deletion/correction. This is local Simulator evidence, not live Hevy/Fly,
APNs transport or physical-device proof.

The first banner shows recorded Chest level 16 at the top of Skills. Tapping
Home keeps that same notice at the top of the app; dismissing it reveals the
separate Back level 29 notice over Home. All earlier banners below the top rail
have been replaced. The Skills current/base separators are legible in warm
cream, and Adventure Log uses the finished leather journal art in its header,
workout row and detail. Adventure Log opens the saved workout detail and its real
View result action; the same known canonical receipt remains available after
being read, and Close returns to that detail. The weight image visibly shows
**“Weight recorded.”**, current average **82.4 kg** and latest measurement
**82.4 kg**. The native test scrolled to this newly inserted confirmation before
capturing it. The final neutral correction records the workout's deletion; the
server and UI then returned to total level 15.

Configured evidence is retained at:

- `/tmp/ironroad-phone-review-top-final.json` — filtered result:
  1 executed / 1 passed, 0 failures / skips / expected failures; final mass 82.4,
  final total level 15, final unread count 0.
- `/tmp/ironroad-phone-review-top-final.xcresult`.
- `/tmp/ironroad-phone-review-top-final-attachments/manifest.json` — 27 exported
  attachments; the nine selected configured images below read 21:44–21:45.
- Captured fixture SHA-256:
  `947b119ad9e9f6b9092a47aada3574e345b129b96754bad0fe13b5f959639095`.

The empty Skills and Inventory images come from
`/tmp/ironroad-phone-review-focused.xcresult`, with 34 passed checks, 0 failures
and 0 skips, including
`IronroadUISmokeTests/testGridsUseThePanelHeightAndAllSkillsRemainReachable()`.
Their clock reads 21:20 and source is `58fc9ef`. The 84 pt minimum skill row and
132 pt status reserve remain, with legible current/base separators and all
fifteen skill cells visible. Both earlier empty-grid captures have been replaced.
This isolated empty profile has no
successful workout-progress read and no loaded items; it does not establish a
successful empty server/equipment read. Exports remain under
`/tmp/ironroad-phone-review-focused-attachments/`.

Every PNG is 1206 × 2622. Exact source attachments and SHA-256 digests:

| Gallery file | Exported attachment | SHA-256 |
| --- | --- | --- |
| [skills-empty.png](skills-empty.png) | `0C696AE8-71C8-48DE-A1D4-367A05C81590.png` · Full skills | `9654badca1bd20ea8a441ba29330012e14f308cbf39572ee3bcb4af2ce9e5b61` |
| [inventory-empty.png](inventory-empty.png) | `C0B9737A-ED4F-455E-A4F5-0AF7DD4209CA.png` · Full inventory | `633dade98a7e58f9682fc47c027023c3ef847bec91f9771e998304ba456910c4` |
| [stats-151.png](stats-151.png) | `105DBA56-D594-4485-A9C6-D4BCDACAAEE4.png` · Stored level action opened current Stats | `bd7a4f68e2659100618ebc457efe4e99b2d4dbc7d43ed02d6ca402c3f5fb3b71` |
| [banner-chest.png](banner-chest.png) | `20EE08BA-2979-425F-AC98-A6B4F825DBB9.png` · First skill final-level congratulations banner | `52bf5293b07cabb46b94b4d6064afd946eb99fcdb26f3d69f8f2dd7fb3123226` |
| [banner-home.png](banner-home.png) | `BE3C4858-1D7E-454F-85F4-1F860B73205C.png` · App-wide congratulations over Home | `df8bc2cd948c33fdc5ef609b209bbeb9a27995e1ecd3097cafad5c35ffc5b43b` |
| [banner-back.png](banner-back.png) | `F6135B6E-1399-4C1C-9D40-D4F5EC730C68.png` · Dismissing one skill exposes the next congratulations banner | `fc35eae1ab67fb74140aff401f1d854a0ea4a5895b554301b837ef10e74415a9` |
| [history-journal.png](history-journal.png) | `8D75F54E-8C75-48C0-AA7B-F09B7ADF4D57.png` · Accepted workout in Adventure Log | `3c27f0dc8c187c094f8b29bd16b5d2f380ff08d919fb00885ce3188b8579440e` |
| [workout-detail.png](workout-detail.png) | `28D12220-B55C-4EE0-A8A9-DFA19E60A2FB.png` · Accepted workout has reachable stored detail | `2a34bbee7fc008c60910c1e5d0c8b3fbda1caeb590cb0e7999618f884fb492cf` |
| [saved-result.png](saved-result.png) | `EAAED89E-8C68-4A28-9741-E703ED0C2E06.png` · Saved workout detail reopened its known canonical result | `7468cfc17bdf3c3588fe8f1f2af91fd85693df3e2519e163abbcd84d3c093059` |
| [weight-recorded.png](weight-recorded.png) | `381F3483-2117-4F5A-B019-B90C3AD5FAFC.png` · Manual weight confirmed by the real server | `fb472953668339694db5d76d6adc697ec1fe6337697d68ac17bb5abcc874424e` |
| [correction.png](correction.png) | `6330E19B-51F6-4EAA-89FC-D284E2544855.png` · Real deletion correction and stored level action | `08ee654528fd689c5b9bd1a369269aa1b1d4f73714d595ab3118b78ad9b841dd` |
