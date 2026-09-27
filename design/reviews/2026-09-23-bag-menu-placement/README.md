# Bag item menu: bigger, named once, never over the item (2026-09-23)

Ollie's brief (2026-09-23): the bag menu was too small on iPhone and covered
the item it belonged to. Agreed design: the item's name once as a gold
heading, verb-only rows in bigger text, the menu full width below the item
(above it near the bottom of the bag), and the tapped slot highlighted.

Why it covered the item before: the 190pt menu tried to sit beside the slot,
and an item in the second or third column has only 169pt on its far side on
an iPhone 17 Pro, so the code pinned the menu to the grid's left edge.

Screenshots: iPhone 17 Pro simulator, iOS 26.5, launched with
`--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory`.
Review mode leaves the bag empty because the bag store never loads, so these
were taken with a temporary, uncommitted change passing `bagReady: true` in
that mode.

- `menu-below-top-row.png`: the barbell in the second column of the top row,
  as in Ollie's screenshot. The menu opens below at full width with a pointer
  to the item; the slot has a gold border and tint.
- `menu-below-middle-row.png`: row four, the tightest row. The menu still fits
  below, reaching over the "slots used" line.
- `menu-above-bottom-row.png`: bottom row. The menu opens above.

Also checked on the simulator: dragging the barbell between slots still works,
and Examine opens the item page.

Text sizes: heading 17pt (was the 13pt row text), verbs 19pt (was 13pt). Rows
stay 44pt, the minimum touch target.
