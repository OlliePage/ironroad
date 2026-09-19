# Power and workout rewards

19 September 2026. Ollie rejected the oversized floating forge hammer, decimal
XP, the receipt ledger wall, and Fitness 8 beside skills mostly in the twenties.
He chose the rounded average of all fifteen skills: total 280 becomes Power 19.

Power replaces the Fitness headline on phone, Watch, Wiki, complications and
new notification copy. Each earned skill level contributes equally; missing
skills count as one, inputs clamp to 1–99, and rounding is to nearest integer.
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

Qualification and native captures are recorded in
`design/reviews/2026-09-19-power-forge-feedback/README.md`.

## Primary and ancillary Power proposal — pending Ollie’s decision

After approving the forge, Ollie requested a split between primary and ancillary
skills so major strength skills contribute more to Power and future combat.
This supersedes treating the equal-weight Power implementation as ready to ship;
the forge and recap remain approved. No new formula has been accepted yet.

Proposed primary skills: Chest, Back, Core, Quads, Hamstrings and Glutes (six).
Proposed ancillary skills: Shoulders, Biceps, Triceps, Forearms, Calves,
Endurance, Conditioning, Flexibility and Prayer (nine).

Recommendation: round(0.70 × mean(primary levels) + 0.30 × mean(ancillary levels)).
Average within each group before applying its share. Each primary level therefore
contributes 3.5 times an ancillary level. Missing skills stay at one; clamp to
1–99, then round only the final result. Equal levels still return that level.
For the supplied workout, primary sums are 158 → 173 and ancillary sums are
94 → 107, producing Power 22 → 24. Final averages are 28.8333 and 11.8889.
60/40 would give Power 22; 80/20 gives Power 25; 70/30 gives Power 24.

This is a proposed strength-led combat-role split. Cardio’s lower headline weight
would coexist with its direct stamina/sustain role; it is not a general ranking
of training value. A separate combat balance pass could use primaries for base
damage/durability and ancillary skills for specialised benefits. Do not also
multiply all combat statistics by Power and count the same skills twice.
The current combat formulas, XP and individual skill levels are unchanged.

Implementation and PR publication are held at the active roadmap node while
this formula is discussed. The branch still calculates the earlier equal mean.
