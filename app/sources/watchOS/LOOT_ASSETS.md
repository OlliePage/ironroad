# Watch loot casket pictures

The page on which the Watch opens a loot box or clue casket (`WatchBoxScreen.swift`;
[design](../../../docs/superpowers/specs/2026-12-26-watch-first-release-design.md), "Boxes") shows one
of two pictures of the approved casket. The iPhone's copies live in the iOS-only
`app/sources/iOS/RoadwardenAssets.xcassets`, which the Watch target does not include, so Watch-sized
copies live in `app/sources/watchOS/LootCasketWatch.xcassets` under the same names. Only the Watch target
includes that catalogue, so the names never collide.

| Asset name | Shipped file | Pixels | Alpha | Bytes | SHA-256 of shipped file |
|---|---|---|---|---|---|
| `RoadwardenCasketClosed` | `RoadwardenCasketClosed.imageset/RoadwardenCasketClosed.png` | 240 × 240 | yes | 66,737 | `5853284eaae2038eb12b8861557581fcd15f9f08bd3baf47f4cb94bfba8250f7` |
| `RoadwardenCasketOpenLit` | `RoadwardenCasketOpenLit.imageset/RoadwardenCasketOpenLit.png` | 240 × 240 | yes | 86,886 | `404fb015552fac7a345cc7cb21b2b9b661d244c65644946f06684b7c94af18cc` |

## Sources and provenance

| Asset name | Repository source | Source SHA-256 |
|---|---|---|
| `RoadwardenCasketClosed` | `app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenCasketClosed.imageset/RoadwardenCasketClosed.png` (1254 × 1254) | `cdf518e25721712e52048decf5b96406ef479fbba1ee788db0bad74168da72ef` |
| `RoadwardenCasketOpenLit` | `design/items/approved/loot-casket-v1/masters/RoadwardenCasketOpenLit.png` (1254 × 1254) | `4cdd3057e6b2f6ce411945756ae13d127382618b2891f5e0a5459834e441ffeb` |

The open casket is the approved lit master (AD-038). The closed one is the older plate that the
iPhone shows for now: closed art that matches the lit casket is still to come
([brief](../../../docs/art/2026-09-28-loot-casket-closed-and-lid-brief.md)). When it arrives, make
both sizes from its master.

## Export choices

Both were made from the 1254-pixel files with `sips -Z 240`, never from a smaller export. 240
pixels is 120 points on the Watch, about three quarters of the width of its smallest screen.
