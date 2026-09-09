# Ironroad phone workout loop

Open [the review gallery](index.html) for eight native captures of the completed
local workout loop. The single `PhoneRootScreen` retains Ironroad's stone frame,
side pillars and eight tabs: Skills, Quests, Inventory, Worn Equipment, Map, Home,
Adventure Log and Settings. The [initial Inventory capture](inventory-empty.png)
is retained separately as another view of the same shell.

All images are actual signed Debug iPhone Simulator screenshots from 9 September
2026. Production source is `11f2fa7`, which passed 115 checks: 94 model/hosted checks and
21 navigation checks. The configured acceptance candidate is `cbe85bd`; its
subsequent changes affect the UI test harness only, with production code unchanged
from `11f2fa7`. The images were inspected for visible content and credentials,
then copied byte-for-byte. They are not mockups or recomposited artwork.

The configured run used the real HTTPS API of a disposable local QA server and
the captured `qa/fixtures/full-body-a.json` workout at the 80 kg server default.
It used normal Settings setup and the ordinary webhook path, without an app
fixture mode. The exact test
`IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats`
passed once, with zero failures, skips or expected failures. It proved total
level **15 → 151 → 15**, the **82.4 kg** manual reading and zero unread results
after deletion/correction. This is local Simulator evidence, not live Hevy/Fly,
APNs transport or physical-device proof.

The first and second banners show separate recorded Chest level 16 and Back
level 29 messages. Adventure Log opens the saved workout detail and its real
View result action; the same known canonical receipt remains available after
being read, and Close returns to that detail. The weight image visibly shows
**“Weight recorded.”**, current average **82.4 kg** and latest measurement
**82.4 kg**. The native test scrolled to this newly inserted confirmation before
capturing it. The final neutral correction records the workout's deletion; the
server and UI then returned to total level 15.

Configured evidence is retained at:

- `/tmp/ironroad-unified-phone-retained-form-20260909.json` — filtered result:
  1 executed / 1 passed, 0 failures / skips / expected failures; final mass 82.4,
  final total level 15, final unread count 0.
- `/tmp/ironroad-unified-phone-retained-form-20260909.xcresult`.
- `/tmp/ironroad-unified-phone-retained-form-attachments/manifest.json` — exports
  used below; configured capture clocks read 20:44–20:45.
- Captured fixture SHA-256:
  `947b119ad9e9f6b9092a47aada3574e345b129b96754bad0fe13b5f959639095`.

The empty Skills and Inventory images come from
`/tmp/ironroad-unified-phone-grid.xcresult`, with 1 passed test, 0 failures and
0 skips: `IronroadUISmokeTests/testGridsUseThePanelHeightAndAllSkillsRemainReachable()`.
Their clock reads 20:13. That working-tree capture has the same production code
later committed as `11f2fa7`, including the updated 84 pt minimum skill row and
132 pt status reserve. All fifteen skill cells are visible. The earlier 19:55
smaller-grid image has been replaced. This isolated empty profile has no
successful workout-progress read and no loaded items; it does not establish a
successful empty server/equipment read. Exports remain under
`/tmp/ironroad-unified-phone-grid-attachments/`.

Every PNG is 1206 × 2622. Exact source attachments and SHA-256 digests:

| Gallery file | Exported attachment | SHA-256 |
| --- | --- | --- |
| [skills-empty.png](skills-empty.png) | `AB3A3D69-C5A1-4C2D-B080-158632199614.png` · Full skills | `f7150f78be61c581f0fdca13329a3e1a92a98c286b0cd785b6c098e4579960da` |
| [inventory-empty.png](inventory-empty.png) | `3AC0915B-B118-4906-AEE7-CA0BFA381DAE.png` · Full inventory | `b2d62037813a3e94acb929528081e06e51e5732e5e346f142a56f2e42aba6139` |
| [stats-151.png](stats-151.png) | `41A5BEBE-4BAE-4CF4-8E1A-BB8BDAC6D581.png` · Stored level action opened current Stats | `881054415e047d6d01e2ee2daf0a6b79dffe6f0232232a27c96c648f0c823548` |
| [banner-chest.png](banner-chest.png) | `0E28FB3E-265A-48D7-8646-50C91DE5F80D.png` · First skill final-level congratulations banner | `80c366ec58c2548f45e22b1d4921b4e80efbb04756a2a8e05e6d2efa6ef8a103` |
| [banner-back.png](banner-back.png) | `655261AA-1745-4C2C-9231-513EA0539FF0.png` · Dismissing one skill exposes the next congratulations banner | `3347912c96670a35207ab3a85d885fcd10a4768417c356c134ce9e3f75b1d3b9` |
| [workout-detail.png](workout-detail.png) | `21B18A21-31C2-4C0F-841E-E1A9CA3A4574.png` · Accepted workout has reachable stored detail | `83f0047092d2ea9bd1d0e316275ba7d00fe840933647cf1086ffeccccd8be347` |
| [saved-result.png](saved-result.png) | `96001991-91D0-409D-A89C-DA3BFF8BFD2A.png` · Saved workout detail reopened its known canonical result | `b8adfb273ab1adfd58458a5004a4d8f389af64409b77928e66abc01fc5ccca9e` |
| [weight-recorded.png](weight-recorded.png) | `29249CEC-77FC-4002-B68A-AF4ED625B465.png` · Manual weight confirmed by the real server | `e2687b5c5c739474383f56c90623e11dc524ab6c0b7345dd7aec3fc5fdf2f9de` |
| [correction.png](correction.png) | `3A45A569-2CFE-4302-9E1F-0CF9C5063AC5.png` · Real deletion correction and stored level action | `9f2570b0f9f858c92bac6bcc3c3198affa4eb20eecd34e1aa9c80fa49acbbfd8` |
