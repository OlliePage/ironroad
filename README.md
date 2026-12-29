<p align="center">
  <img src="design/branding/exports/iron-road-icon-256.png" alt="Iron Road app icon" width="120">
</p>

<h1 align="center">Ironroad</h1>

<h3 align="center">The gym is the controller.</h3>

<p align="center">
  A role-playing game for iPhone, iPad and Apple Watch that you play by training.
</p>

<p align="center">
  <img src="docs/images/brochure/hero.jpg" alt="A run on iPhone, iPad and Apple Watch: a pixel-art runner racing the ghosts of earlier runs">
</p>

If you've ever stayed up chopping one more tree because the next level was close, you know the feeling.
Ironroad does that with your bench press.

You finish a set and it's worth 1,747 XP. Chest goes up to level 56. There's a chest to open at the end,
and it might have something good in it.

[Quick start](#quick-start) · [What's still locked](#whats-still-locked) · [Licence](#licence)

## Lifting

<p align="center">
  <img src="docs/images/brochure/gym.jpg" alt="iPhone: a set landing for 1,747 XP, the rest timer, a new record, and a finished workout with a chest to open">
</p>

Every rep count shows its XP before you pick the bar up, and a rosette marks the one that would be a record.
While you rest, your character sits on a wall and waits for you.

## Running, riding and rowing

<p align="center">
  <img src="docs/images/brochure/road.jpg" alt="iPhone: a run on a parchment map, a bike ride, a rowing race and a gold medal for 6 km">
</p>

You race your own ghost: last time, your best, or a pace you choose. Your three fastest runs at a distance hold
the gold, silver and bronze, and they come along too. If the ghost beats you, it cheers and tells you by
how much.

Outdoors, your route is inked onto a paper map as you go.

## Skills and loot

<p align="center">
  <img src="docs/images/brochure/progress.jpg" alt="iPhone: the fifteen skills, a workout in the log, and an opened loot box">
</p>

There are fifteen skills: eleven muscle groups, plus endurance, conditioning, flexibility and prayer. They
run from 1 to 99, and 99 takes 13,034,431 XP. That is a lot of squats.

Workouts drop gear, lamps, potions and, very rarely, a pet. Sleep refills your energy, and tired workouts pay
less. Skip a muscle for long enough and its level drops, though it comes back quicker the second time.

There are no streaks, and the app never tells you what to train.

## On each device

**Apple Watch.** Leave your phone at home. You can log sets, race your ghost, open loot and change your gear
from your wrist.

<p align="center">
  <img src="docs/images/brochure/watch.jpg" alt="Apple Watch: the home screen, logging a set, XP landing, the rest timer and a rowing race">
</p>

**iPad.** Prop it by the rack and you can read the rest timer from the other side of the gym. The rest of the
app is laid out for the bigger screen: drag workouts onto the days of your week, or drag gear onto your
character.

<p align="center">
  <img src="docs/images/brochure/ipad.jpg" alt="iPad: the rest timer saying Ready for 82.5 kg by 8, and a workout being planned">
</p>

**iPhone.** Everything, plus your next set on the Lock Screen and your skills in a widget.

It's the same character on all three. If you already log in [Hevy](https://www.hevyapp.com) or record workouts
with Apple Health, those count too.

## What's still locked

<p align="center">
  <img src="docs/images/brochure/gate.jpg" alt="The locked gate in the app today, the design for the fight screen, and the design for the bestiary">
</p>

Ironroad isn't finished. Behind the Map tab there's a locked gate, and behind that is half the game. The gate
is the real app. The fight and the bestiary beside it are designs.

| | |
|---|---|
| **You can play now** | Lifting, running, riding and rowing. Skills, loot, gear, pets, achievements and random visitors. iPhone, iPad and Watch. |
| **Being tested** | Joining gym treadmills, bikes and rowers, so the distance comes from the machine. |
| **Built, behind the gate** | The road, the map, campfires, the shop, and turn-based fights with what you've trained as your strength. |
| **Still to make** | Your character in 3D, with the muscles you've trained. Art for eighteen creatures, nine of them bosses. |
| **Then** | Letting other people in. It's in private testing on TestFlight and isn't on the App Store. |

The gate opens when the 3D world is good enough to walk around in. There's no date. The
[full roadmap](docs/roadmap/README.md) has every piece of it.

## Quick start

**The game's server, with a sample workout.** This works on Linux, Windows or a Mac. You need
[Docker](https://www.docker.com) running, and no accounts or keys. On Windows, run it inside WSL.

```sh
git clone --depth 1 https://github.com/OlliePage/ironroad.git
cd ironroad
./scripts/try-it.sh
```

It's a big download, and the first build takes 10 to 30 minutes. When it's done it scores one real gym session and
prints the levels.

**The app.** Open `Ironroad.xcodeproj` in Xcode 26 or later, pick an iPhone simulator and press Run. To connect it
to your server, follow stage 2 of [the setup guide](docs/setup.md).

**Do you need a Mac?** Only to build the app, because Apple's Xcode runs on nothing else. The scoring, the loot, the
fights and the server are plain Swift, and you can change and test them on Linux or Windows. You can edit the app's
code there too. To check that it compiles, run the CI workflow from the Actions tab of your fork, and GitHub builds
it on one of its Macs.

**The whole thing, on your own phone.** [The setup guide](docs/setup.md) goes on to a server of your own and the app on
your iPhone and Watch. You'll need a Mac, Hevy Pro and a paid Apple Developer account.

**Using a coding agent?** Most people will. Open the folder in it and paste this:

> Read docs/setup.md and get Ironroad running for me. Start with stage 1 and show me it working before you go on.
> Stop and ask whenever you need an account, a payment, a password or my phone.

## Where things are

| | |
|---|---|
| `Apps`, `AppsTests` | The iPhone, iPad and Watch apps, and their tests |
| `Sources`, `Tests` | The game's rules and the server, and their tests |
| `content`, `assets` | Exercises, items and achievements, and the world's scenery |
| `design` | Approved art, mock-ups and design reviews |
| `docs` | Guides, decisions and the roadmap |
| `qa`, `scripts`, `tools` | Practice workouts, release scripts and art generators |

To change something, start with the [technical guide](docs/technical-guide.md). [The spec](docs/ironroad-app-spec.md)
has every formula.

## Licence

You can use it, change it and share it, but you can't sell it. That's the
[PolyForm Noncommercial License](LICENSE.md). It doesn't cover the name, the icon, the font or some of the
pictures: see [NOTICE.md](NOTICE.md).

<sub>Screenshots show sample training.</sub>
