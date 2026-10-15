# Power and workout rewards

19 September 2026. Ollie rejected the oversized floating forge hammer, decimal
XP, the receipt ledger wall, and Fitness 8 beside skills mostly in the twenties.
He approved a weighted Power level: 70% primary average plus 30% ancillary
average. The supplied total-280 profile becomes Power 21.

Power replaces the Fitness headline on phone, Watch, Wiki, complications and
new notification copy. Every earned skill level contributes at its group weight;
missing skills count as one, inputs clamp to 1–99, and only the final result rounds.
The existing guide finds the smallest sufficient gain with this same function.
Low skills count once, without a special penalty. No XP, wallet, decay or
combat balance changes. Combat v1 explicitly keeps its old weighted input.
Internal fitness identifiers and notification wire tokens stay compatible.
Stored historical notification text remains immutable; no old notices are
regenerated, no historical XP is rescored and no migration is necessary.
Server deployment is required for future Power notification copy/calculation;
updated clients compute the headline and recap from existing skill snapshots.

After reviewing the first native design, Ollie approved the recap and Power
design but requested a more aspirational forge: workout XP floods into an
amorphous mass, and three progressive hammer strikes forge that mass into coins. He then requested
more realistic metal: a hot lump, flattened puck, round blank and stamped coin.
Ollie approved this final sequence and requested implementation on 19 September.
The updated forge retains the existing stone, hammer and minted coin art.
Finite XP streams build a realistic molten mass from a transparent material
atlas. Three hammer strikes progressively flatten it into a puck, form a round
blank, then reveal stamped coins. Each new shape holds between strikes. The
hammer lifts, accelerates into contact and recoils once per strike. Local light, a contact shadow and brief sparks
connect the movement to the metal. No trails over text, endless impact, loop
reset, rotating coins or number ticker. Its three phases remain under the
player's control; time never awards or collects currency. Reduce Motion and
large text show a static, scrollable reward. Offscreen/background clocks pause.

The receipt leads with skill level-up cards (icon, before/after and gain), then
whole-number workout XP by skill. It never adds an aggregate levels-gained
celebration. The snapshot ledger becomes an optional details disclosure, with
corrections and non-level changes still available. Historical snapshot levels
remain the facts displayed; current live levels never replace them. XP rounding
is presentation only, and individual rounded rows need not sum to the rounded
workout total. Zero-level, correction, legacy and maximum-level receipts remain
readable. Preserve Close, Skip, Continue and View levels actions.

**Revised 10 October 2026 (Ollie, TestFlight feedback).** The result
now opens on the level-up cards with nothing above them: the Kinetics line,
the WORKOUT XP, TOTAL LEVEL and POWER LEVEL tiles and the lift counts box are
gone (Ollie had never approved the counts box, so it also left the Adventure
Log workout detail). Workout XP by skill stays, inside a fold that starts
closed, and Workout details uses the same fold. Both folds share the look of
Home's XP Forecast dropdown. Power's change is still announced by its own
banner and notification row. A muscle-memory boost will be marked on its
level-up card with a green edge once that marker lands. Plan:
`docs/superpowers/plans/2026-10-10-tf-workout-detail-trim.md`.

Qualification and native captures are recorded in
`design/reviews/2026-09-19-power-forge-feedback/README.md`.

## Approved primary and ancillary Power

After approving the forge, Ollie requested a split between primary and ancillary
skills so major strength skills contribute more to Power and future combat.
Ollie approved the corrected split and 70/30 formula with “ok proceed”. This
supersedes the earlier equal-weight draft; forge and recap approval stand.

Ollie corrected the grouping: Core is ancillary; Endurance and Conditioning
are primary. The revised primary skills are Chest, Back, Quads, Hamstrings,
Glutes, Endurance and Conditioning (seven). Ancillary skills are Shoulders,
Biceps, Triceps, Forearms, Calves, Core, Flexibility and Prayer (eight).

Approved formula: round(0.70 × mean(primary levels) + 0.30 × mean(ancillary levels)).
Average within each group before applying its share. Each primary level therefore
contributes 8/3 times an ancillary level (about 2.67×). Missing skills stay at one; clamp to
1–99, then round only the final result. Equal levels still return that level.
For the supplied workout, primary sums are 158 → 173 and ancillary sums are
94 → 107, producing Power 19 → 21. Final averages are 24.7143 and 13.375;
the final unrounded Power is 21.3125. Ollie explicitly rejected redesigning the
Skills tab: phone and Watch retain the original ungrouped grid, original order
and layout, with no Primary/Ancillary headings or contribution labels. The
Fitness headline is renamed Power. The guide searches this same formula
for the smallest sufficient skill gains. Exercise categories and XP sources stay
unchanged. Complication formula version 2 rejects headline-only equal-mean caches
and recalculates from full skill caches where available.

Future combat direction: this is a strength-and-cardio role split. Primary strength
skills could drive base damage/durability, with primary cardio driving stamina
and sustain. Ancillary skills would provide specialised benefits. These are
game roles, not a general ranking of training value. Do not also
multiply all combat statistics by Power and count the same skills twice.
The current combat formulas, XP and individual skill levels are unchanged.

Implementation and native qualification are recorded on `codex/power-forge-feedback`
and in the review record above. The Skills layout remains the original layout.
