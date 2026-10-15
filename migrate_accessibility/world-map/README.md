# world-map

Spoken text and the Reduce Motion / Reduce Transparency variants of the world map, route map, shell overlay and
panels. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `WorldMapSpokenText.swift.txt`. Line
numbers are those before the removal, at commit `058928c8`. The map, overlay and panels look and move as they did
with both settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Route map chart buttons' `label:` | "Zoom out", "Zoom in", "Fit the whole region", "Find your position". | `Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift:163-182` | 3b16991a | Route map |
| Route map hidden terrain labels, Reduce Transparency | Hid the decorative terrain text; drew the parchment fully opaque. | `Apps/iOS/WorldMap/PhoneParchmentMapScreen.swift:7, 36, 127` | 3b16991a | Route map |
| Node marker label | "<kind>, reached" or "<kind>, ahead". | `Apps/iOS/WorldMap/WorldMapNodeMarker.swift:64-71, 102-106` | 3b16991a | World map |
| Avatar marker label and Reduce Motion reconfigure | Spoke the avatar marker; restarted the clip when the setting changed. | `Apps/iOS/WorldMap/WorldMapAvatarMarker.swift:26, 68-73, 97` | 3b16991a | World map |
| Map camera Reduce Motion | No camera or walk animation. | `Apps/iOS/WorldMap/WorldMapView.swift:27-46, 120-128` | 3b16991a | World map |
| Shell overlay Reduce Motion and Transparency | 0.2 s ease instead of the 0.45 s reveal, fade instead of the mask, opaque panel and cells (`reducedMotionDuration`). | `Apps/iOS/WorldMap/PhoneShellOverlay.swift:14, 56-62, 153-219` | 3b16991a | Shell panels |
| Navigation depth modifier | Hid inactive layers. | `Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift:100` | 3b16991a | Shell |
