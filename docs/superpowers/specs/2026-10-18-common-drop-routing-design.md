# Confirmed common-drop celebrations

Owner direction: proceed after the proposed common-only small toast / any
non-common casket rule. Welcome, physical Watch and links/QR remain deferred.

## Behaviour

Opening an ordinary workout bundle containing only explicitly Common items
uses the already-approved small Phone toast for two seconds. Its ordinary
receipt retains every actual item, quantity, authoritative NEW badge and TAKE
ALL exit. Other bundles retain the approved casket. The sealed chest stays
closed while awaiting the response: no rarity, item identity or celebration
size is inferred before the existing idempotent open succeeds.

The binding `ironroad-app-spec.md` (Lamp grades / What drops), joined to IDs
by the completed 2026-09-06 session-drop plan, identifies these Common IDs:
`fragment_iron_frame`, `fragment_ash_icons`, `fragment_moor_palette`,
`lamp_lesser`. The approved 14 October Armoury starting-value catalogue adds
`stack_pin_dirk`, one of the four current gear drops folded into the same
bundle. Potions and the higher lamp grades are explicitly not Common.

An unknown ID keeps the existing casket; this is a compatibility fallback,
not an invented rarity. Clue caskets keep their current presentation even
when their contents happen to use a Common item ID. Typed equipment/pilot
discovery channels keep their existing, independently accepted presentation.
The conflicting September item-concepts proposal is not classification
authority. No drop probabilities, grants, content schema or server API change.

## Ownership and lifetime

Only a freshly successful, validated open earns a celebration. Duplicate,
empty, malformed, failed, stale-account and unsolicited answers do not.
Only one open request is active, using the existing reveal state machine.
The Phone request owner checks connection identity after every await. The
toast is ephemeral and deduplicated by workout ID plus configuration scope;
backgrounding hides it without making it new. Returning to an already-open
receipt never replays it. No new durable reward ledger or acknowledgement.

Both open entry points are covered: the canonical outcome and Adventure Log
drop strip (including the bag's reuse of its result sheet). Current screen and
request ownership guard haptics as well as the toast. Inactive/disappeared late
success retains the validated receipt but consumes the celebration opportunity
for that opening; returning to foreground cannot recover that opportunity.
Fresh Medium animation starts at successful classification, while duplicate
or returned receipts are settled; waiting time never skips its animation.

Implementation choices: retain the common receipt on the reward screen,
put the toast under its navigation rail, and keep the ordinary receipt usable
when the toast expires. Single-stack notices may name the actual item if it
fits; bounded generic copy covers multiple stacks. No new artwork or sound.
Feedback uses Small for a fresh Common bundle and existing Medium otherwise.

## Acceptance

Host tests prove explicit classification, mixed and unknown fallback, clue
precedence, sealed confidentiality, positive quantities, retries, duplicate
suppression, configuration/background lifetime and complete receipt content.
Signed native Phone tests exercise actual OPEN and TAKE ALL, two-second toast
expiry, common/mixed/unknown/clue/duplicate/failure and account-switch paths.
Original captures at narrow and normal Phone sizes prove complete house-font
copy, exact actual items/NEW badges and unchanged casket rendering. Both generic
catalogue builds, generator/art checks, full host suite and independent source
and original-visual review precede exact-head merge. No Watch runtime change,
production deployment, activation or TestFlight upload is included.
