# The world composer in Swift (wd-composer-swift)

2026-12-22. Roadmap node `wd-composer-swift`. It follows
[the generator's port](2026-09-22-generator-swift-port.md).

## What exists now

The generator lays out a region's roads. The composer decides what stands
beside them, and what a traveller sees from any place on them: the road ahead,
the props, the landmark, the stage at the next stop, the ground and the sky.
`game/sources/IronroadCore/World/` now does both, with the same result as the Python
reference in `tools/world` to the byte (W-DET-02).

```swift
let composer = try WorldComposer(region: region)   // places every prop, once per region
let weather = region.weather(onDay: day)
let scene = try composer.compose(
    leg: leg, sMM: s, weather: weather, light: WorldLight.rig(atHour: hour, weather: weather))
```

| File | Contract | What it holds |
| --- | --- | --- |
| `WorldComposer.swift` | §5, §6, §6.1, §6.5 | `compose`: what is in view, its framing, landmark, stages and row budget |
| `WorldPlacement.swift` | §6.1, §6.2 | where every prop in a region stands, and what refuses one its place |
| `WorldTerrain.swift` | §6.3, §6.4 | the ground's height and water at any point, and how biomes blend |
| `WorldWeather.swift` | §2.5, §4.6 | the day's weather and the hour's light |
| `WorldVista.swift` | Appendix C | the scene, as Swift types and as its document |
| `WorldRegistry*.swift` | §2, §5, Appendix E | the composer's tables, generated from `contract.py` with the rest |

In a release build on the Linux test machine, placing a region takes about
14 ms and composing a scene about 0.1 ms. It has not been timed on a phone.

## How it is proven

`game/tests/IronroadCoreTests/WorldComposerParityTests.swift` checks:

- the six golden scenes, in committed form, and against the hash in the
  reference's manifests;
- `design/assets/world/parity/1.0.0/composer-sweep.json`, exported by
  `tools/world/composer_sweep.py`: 67 regions, every one of their 102,084
  props, and 815 scenes that between them meet every weather and light, both
  gate states, and every fork, rejoin, shortcut and change of biome;
- the ground at 1,072 points, the camera at 201, and 536 days of weather;
- directly, the rules a real scene almost never reaches.

To check the checks, 65 faults were planted one at a time in a scratch copy,
such as measuring a 40 m blend as 39 m, or letting a prop stand on an apron.
The first version of the sweep missed six. Seven regions with very short legs
and some ground beside the aprons were added, and now all 65 are caught.

The sweep test takes about ten seconds in a debug build.

## Choices that follow the reference

- **The landmark** is looked for only on the traveller's own leg. The contract
  words it as a search along the whole path, but a station further on is
  always beyond the stage at the leg's end, which then wins.
- **Framing** keeps clear the road ahead, not the 12 m behind.
- **A short last stretch** has no ground entry when its midpoint would lie past
  the end of the leg.
- **A shortcut's water** is that of the biome it leaves; its height and
  roughness blend from end to end.
- **Distances** are compared squared. That agrees with the reference's `hypot`
  at every limit it uses, tested at all 178,048 whole-millimetre points on or
  next to one.

## Worth knowing before drawing it

Two rules are nearly idle at today's prop densities. Along every road of the
sweep's sixty ordinary regions, at two-metre steps (61,197 places), a band went
over its row budget (W-COMP-05) once, and nothing that could frame the view
ever hid the road (W-COMP-01). They will start to matter if a biome's props are
made denser or bigger.

## Not in this node

Nothing on the phone calls the composer yet. Drawing a scene is
`wd-journey-view` and the rest of `wd-composer`. Reading the player's day and
hour (§8.4) belongs to whichever of them asks for the weather. The §12 checks on
a scene stay in the Python suite: the port gives the same scenes, so it does
not need a second copy.
