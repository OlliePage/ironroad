# PR96 visual balancing report — 15 September 2026

The approved extension adds an interactive `report.html` to every new simulation.
The helper opens it after success on macOS; it can also be opened directly later.
It compares simulated rules and variants across schedules, skills and time ranges.
Four plots show skill XP after decay, levels, equipment multiplier and Kinetics,
with median lines and pointwise 10th–90th percentile outcome ranges.

## Evidence

Qualified feature source: `69f4e9a7bd093200a832eca4c105f0ebec7121ce`.
Subsequent integration before this record changed only the roadmap.

- Full macOS Swift suite: **2,205 tests / 258 suites pass**.
- Python helper: **four tests pass**, including opening only successful reports.
- Five publication-mutation cases pass, including the bundled HTML resource.
- Capture-on/off career JSON stays byte-identical in primary, absence-current,
  absence-peak and never-equip scenarios. Observations do not alter scoring or RNG.
- Literal whole-population percentile tests pass. Script-breakout escaping,
  deterministic rendering and all source/fixture/manifest fingerprints are covered.
- Independent static review found missing standalone provenance; corrected and
  re-reviewed with no unresolved findings. It does not substitute for platform tests.
- Two actual full-horizon runs, each **14 groups / 448 careers / 32 seeds**, produce
  byte-identical JSON, CSV, Markdown and HTML. This is a bounded visual acceptance
  run with two experiments and two v2 controls, not a new full 99,840-career screen.

## Browser acceptance

The actual generated HTML was inspected in the Codex browser at 1,280px and
360px widths. Charts render, the 360px document has no horizontal overflow,
and skill, time-range and absence-variant controls update the plotted results.
Unavailable control variants are disabled. Keyboard End selects the final
observed day in range. No browser error/warning logs were recorded.
The SVG export downloaded successfully; XML parsing confirmed its visible header
contains skill, units, A/B rules and line styles, variants, population, schedule,
range, source revision and manifest hash. The browser download-event listener
itself timed out even though the file was saved; filesystem evidence was used.
Direct local-file visual inspection was blocked by the browser URL policy;
the exported SVG's rendered appearance is not claimed as separately verified.

## Bounds and remaining gates

Samples are weekly early, monthly to a year, then quarterly, with original
checkpoints and absence boundaries retained where possible under the 512-date
visual limit. Bands describe simulated outcomes, not confidence intervals.
The report filters existing simulations; changing rules requires another run.
Raw career records keep their original schema. Old evidence is not relabelled
or reconstructed into dense curves. Runtime scoring and stored progress remain
unchanged.

Linux Swift 6.2.4, Docker image and fresh Release server qualification remain
pending. Internal free space is still about 19 GiB, below the workspace's 20 GiB
floor for new disk-heavy work. PR96 remains open and paused for those gates;
see the [merge review](2026-09-15-pr96-merge-review.md) for the prepared resume path.

## Retained artifacts

The [receipt](2026-09-15-calibration-visual-receipt.json) includes exact sizes,
hashes, source, derived manifest and retention dates. Both acceptance runs are
under `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/pr96-qualification/`,
in `visual-preview-a` and `visual-preview-b`, totaling 31,580,870 bytes.
The browser preview serves only `visual-preview-a` on loopback port 57571;
it is retained for the user to inspect and may be stopped at task cleanup.
The run's exported chart is `/Users/olliepage/Downloads/ironroad-xp.svg` (21,813
bytes). Temporary mutation fixtures were removed after their tests. Earlier
artifacts and the stopped VM retain their original holds. Review on 22 September
2026 after platform qualification; retain unresolved evidence through resolution
and 14 days afterward, and this small report at least 90 days.
