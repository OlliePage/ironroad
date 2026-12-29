# The world generator in Swift (wd-generator-swift)

2026-09-22. Roadmap node `wd-generator-swift`.

## What exists now

`game/sources/IronroadCore/World/` builds a region, the graph of nodes and roads a
player walks through, from a seed, the fifteen skill levels and the Appendix A
parameters, exactly as the Python reference in `tools/world` does. The world
contract requires the two to agree byte for byte (W-DET-02, §8.3), because the
app will record a region's canonical SHA-256 when the region starts and must be
able to rebuild the identical region later from the ledger alone.

| File | Contract | What it holds |
| --- | --- | --- |
| `WorldStreams.swift` | §4.0, §8.1, §8.2 | memoised named streams over the existing `SplitMix64`/`FNV1a64`; half-away rounding; flooring division |
| `WorldRoad.swift` | §1.3, §4.4 | Barry–Goldman sampler, arc table, `frame(leg, s)`, heading walk |
| `WorldRegion.swift` | §3, Appendix B | the region model, its document, and the graph functions |
| `WorldGenerator.swift` | §4, §7 steps 1–3, §9.2 | `generate`, step by step, with version dispatch for replay |
| `WorldRegionChecks.swift` | §12 | the MUST rows a region passes before `generate` returns it |
| `WorldNoise.swift` | §8.2 | `noise2`, for the terrain the composer will need |
| `WorldJSON.swift` | Appendix B | canonical and committed serialisation, and a strict parser |
| `WorldRegistry*.swift` | §2, Appendix A | the registries the generator reads, generated from `contract.py` |

## How it is proven

`game/tests/IronroadCoreTests/WorldGeneratorParityTests.swift` checks:

- the three golden regions regenerate to the committed files exactly, in both
  canonical and committed form, and the committed bytes hash to what the
  reference's manifests recorded;
- all 630 cases of `design/assets/world/parity/1.0.0/generator-sweep.json` (seven
  level vectors, from a beginner to all-99, across eighteen parameter profiles
  including every boss rotation, the shortest and longest regions and
  full-width 64-bit seeds) produce the reference's canonical SHA-256, and the
  38 cases the reference refuses are refused on the same §12 rows;
- the registry values, `frame` at five distances along every golden leg (to
  the bit), and the W-NOISE-01 golden noise values.

A deliberately planted change, reordering one multiplication in the curve
maths so it is algebraically identical but rounds differently, failed all
three region checks. The sweep runs in about seven seconds in a debug build.

## Choices that follow the reference

- Where the reference resolved an ambiguity in the contract, the port copies
  the reference: branch legs take no `wiggle` draw; a later road segment drops
  the duplicate joint sample; step 19's early road-separation reject exempts a
  whole shared-node leg while the final W-ROAD-04 uses the near-half rule.
- W-ROAD-04 compares `dx² + dz² < 16 000 000` in integers, with a
  bounding-box skip and a sort-and-sweep over x. This is exactly the
  reference's `sqrt(dx² + dz²) < 4000.0`: samples are integers, so the sum is
  exact and a correctly rounded square root is monotonic.
- The registries are generated from `contract.py`, not retyped, and the sweep
  carries them so a hand edit fails a test.

## Found by the sweep: the reference refuses about one region in two hundred

Three of the 595 ordinary sweep cases are refused by the reference with
W-GRAPH-04 "event count 0": for example `beginner`, `region_index 6`, seed
`e6984080bab12a02`. Two forks remove four depths from the candidate pool
(fork and rejoin nodes are excluded), the campfire-gap rule then fills the
remaining interior nodes, and step 11 stops when the pool is empty before any
event is placed. The earlier W-GEN-01 test never saw this because it sweeps
200 seeds of one level vector under default parameters.

In the app this would be a region that cannot start. The port must match the
reference, so it refused the same inputs.

**Resolved the same day (`wd-generator-dry-pool`).** Ollie chose a retry. The
contract's §4.8 step 25 now discards a refused attempt and rebuilds it under
`fnv1a64(seed ‖ "reseed" ‖ k)` for k = 1…7, emitting the first attempt that
passes with that attempt's seed and id; W-GEN-02 tests it. The Python
reference and the Swift port both implement it. Every golden region, vista and
preview is byte-identical (only the manifests' module fingerprints changed),
and in the sweep exactly the three refused inputs changed: each now yields a
region on its first retry. The generator stays 1.0.0, because no golden file
and no recordable region changed (§10).

## Not in this node

The vista composer (`composer.py`, the golden vistas), the route-map reveal
(`layout.reveal`) and wiring a generated region into the app's
`WorldMapRegion` are separate nodes (`wd-composer`, `wd-route-map`,
`wd-region-lifecycle`). Nothing on the phone calls the port yet.
