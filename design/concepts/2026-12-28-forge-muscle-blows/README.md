# A blow for every muscle: approved 28 December 2026

Ollie saw this moving on a design canvas beside two others, asked for two changes and said "Build it".

| Picture | What it shows | Verdict |
| --- | --- | --- |
| `01-each-muscle.jpg` | The first eight blows, and the channel that fills to make a coin | Approved |
| `02-last-blow-and-final-coin.jpg` | The strain, the last blow, and the last coin rising off an empty anvil | Approved |
| `03-no-coin-earned.jpg` | A light workout that makes no coin | Approved |
| `04-haptics.jpg` | What the hand feels, against the old forge's few taps | Approved to build; strengths to be tuned on a phone |
| `05-built-iphone.jpg` | The app itself, played live in the simulator with a finger holding the last blow | Built |
| `06-built-ipad-upright.jpg` | The app on an upright iPad | Built |

- "What happens if effort from a muscle group that comes down doesn't actually get exchanged to be one kinetic?"
  is why the channel exists: a coin appears only when it fills.
- "The anvil should be empty at the end of the animation": the coin that rises is the last one made.
- Not chosen: three heavy blows on one lump, and a hammer the player swings throughout.

`prototype/forge.js` is the page's engine; the approved one is its concept 2 (`perMuscle`). The numbers in the
app come from it. `first-draft-haptics.ahap` is the first haptic pattern, from before the channel was added.
The hammer is `KineticsHammer.png` turned 42° anticlockwise, cut along the front lower edge of its head.
