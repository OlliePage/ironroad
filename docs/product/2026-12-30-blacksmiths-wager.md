# The Blacksmith’s Wager

The smith visits **Challenges → Visitors**. A swipe or the cross hides the Home link for that visit on this device.
Passing keeps the Silver Stag. Accepting hands it over, even when it is worn, and starts seven days on the server clock.
The hammer coin opens the same terms from the routine and week. Moving the plan leaves the deadline alone.
When the week ends, the coin fades and reads “Expired”. Tapping it or returning to Challenges shows the
smith’s farewell. Acknowledging it clears the faded coins. An unanswered offer leaves no stake or farewell.

## Who gets a visit

A phone that understands the wager registers through the existing visitor capability route.
The normal lifting draw, cooldown and vacant visitor slot all have to allow a visit.
One in five successful draws tries the smith. A player with a Golden Stag is ineligible.
If no routine qualifies, the ordinary draw continues. The smith supplies a Silver Stag if the player has none.
An unanswered offer lasts at most a week.

## What wins

The smith prefers another recently trained routine over the one just finished.
Use the last ten matching Ironroad logs within the visitor history window. Require at least three comparable
sessions per lift. Take up to five lifts with repeated working sets at one weight. Each target is the median
total reps plus 6%, rounded to the nearest rep with a minimum increase of one.

Three targets win. Skip an offer if more than half of the recent sessions would already win.
This is a check against easy offers. Measure the actual wins, misses and timeouts separately before tuning.
A player sees the exact numbers before accepting. No result depends on another random draw.

Only the first scored submission for that routine started after acceptance and finished before expiry counts.
Warm-ups and extra sets do not count. A different load misses that lift. A workout completed in time can sync
late until another wager takes its place. Losing or timing out leaves the stake with the smith. Winning puts
the Golden Stag in the bag. The phone waits for a matching server receipt before announcing either result.

## Balancing the two pieces

| Product ID | Lifting XP | Uses until broken | Full repair in Kinetics |
| --- | ---: | ---: | ---: |
| `silver_stag_cuirass` | +25% | 20 | 40 |
| `golden_stag_cuirass` | +65% | 12 | 60 |

The server’s `smith_gear` table sets `bonus_percent`, `workouts` and `repair_cost` by `product_id`.
Change those rows for future grants. Each offer stores its terms in `smith_wager.payload_json`.
Each issued piece keeps its terms in `smith_owned_gear`, including through repairs.
The two inventory pictures are distinct. Movement uses the fitted Plate and Blackiron armour artwork.
