<p align="center">
  <img src="design/branding/exports/iron-road-icon-256.png" alt="Iron Road app icon" width="120">
</p>

<h1 align="center">Ironroad</h1>

<h3 align="center">Get stronger, and your character gets bigger.</h3>

<p align="center">
  A role-playing game for iPhone, iPad and Apple Watch that you play by training.
</p>

<p align="center">
  <img src="docs/images/brochure/growth.jpg" alt="The same traveller at levels 1, 20, 40, 60, 80 and 99, with gradually broader shoulders and stronger legs">
</p>

You start at level 1 in a linen wrap. Lift for a year and you’ll see it in your shoulders.
Skip leg day for a year and you’ll see that too.

You can't buy a bigger body or pick one from a menu. You have to go and lift something.

**Tap Power level in Skills** to see your traveller. The six figures above show what happens when
all eleven lifting skills reach the same level. The number below each figure is that skill level.

[Quick start](#quick-start) · [What's built and what isn't](#whats-built-and-what-isnt) · [Licence](#licence)

## Your body, muscle by muscle

<p align="center">
  <img src="docs/images/brochure/mixed.jpg" width="640" alt="Two characters: one with a level 80 upper body on level 20 legs, and one with a level 20 upper body on level 80 legs">
</p>

Chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves and core each have a level of
their own. The portrait compares your upper body and legs and picks the closest of eight drawings.
The two above show the difference between training mostly upper body and training mostly legs.

It goes the other way too. Leave a muscle alone for long enough and its level drops, and your character will shrink
with it. The level comes back quicker the second time.

The portrait shows the build under your kit. On the road and between sets you can see the clothes
you’ve equipped. [See how we draw the traveller](docs/art/own-body-brief.md).

## Fifteen skills

<p align="center">
  <img src="docs/images/brochure/progress.jpg" alt="iPhone: the fifteen skills, a workout in the log, and an opened loot box">
</p>

The eleven muscles are joined by endurance, conditioning, flexibility and prayer. Prayer is mindful minutes. Skills
run from 1 to 99, and 99 takes 13,034,431 XP. That is a lot of squats.

If you've ever stayed up chopping one more tree because the next level was close, you know the feeling.

There are no streaks, and the app never tells you what to train.

## Loot

<p align="center">
  <img src="docs/images/brochure/gear.jpg" alt="Four lifting outfits, Leather, Ironbound, Plate and Blackiron, each with a helmet, body, gloves, legs and boots">
</p>

There's a chest at the end of a workout, and it might have something good in it. These are the four outfits for
lifters. You have to be strong enough to wear them: the Plate Cuirass asks for level 55 in any muscle, and the Blackiron one for 80. Wear an outfit and your lifting pays more XP.

Workouts also drop potions, lamps that you rub for XP in a skill you choose, and, very rarely, one of fifteen pets.

## Lifting

<p align="center">
  <img src="docs/images/brochure/gym.jpg" alt="iPhone: a set landing for 1,747 XP, the rest timer, a new record, and a finished workout with a chest to open">
</p>

You finish a set and it's worth 1,747 XP. Every rep count shows its XP before you pick the bar up, and a rosette marks
the one that would be a record. Sleep refills your energy, and tired workouts pay less.

## Running, riding and rowing

<p align="center">
  <img src="docs/images/brochure/road.jpg" alt="iPhone: a run on a parchment map, a bike ride, a rowing race and a gold medal for 6 km">
</p>

Cardio counts too. You race your own ghost: last time, your best, or a pace you choose. If it beats you, it cheers and
tells you by how much. Outdoors, your route is inked onto a paper map as you go.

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

## What's built and what isn't

<p align="center">
  <img src="docs/images/brochure/gate.jpg" alt="The locked gate in the app today, the design for the fight screen, and the design for the bestiary">
</p>

The pictures at the top of this page come from the same paintings as the portraits in this build.
In plain linen, you’ll also see six builds when you pause a run. Between sets, the
[painted stretch](docs/art/2026-12-30-rest-paintings.md) has one build.
Cycling has six sizes per muscle group. Running, walking, rowing and the fitted rest poses use
two per group. Some seated outfits share one painting. During a lifting set you still see an
illustration of the exercise.

The other missing piece is behind the Map tab, where there's a locked gate and half the game behind it. The gate in the
picture is the real app. The fight and the bestiary beside it are designs.

| | |
|---|---|
| **You can play now** | Lifting, running, riding and rowing. Skills, loot, gear, pets, achievements and random visitors. iPhone, iPad and Watch. |
| **Being tested** | Joining gym treadmills, bikes and rowers, so the distance comes from the machine. |
| **Built, behind the gate** | The road, the map, campfires, the shop, and turn-based fights with what you've trained as your strength. A rough 3D character whose upper and lower body grow with your levels. |
| **Still to make** | Independent growth for each muscle, a personal figure during lifting sets and ghosts that remember their kit. Art for eighteen creatures, nine of them bosses. |
| **Then** | Letting other people in. It's in private testing on TestFlight and isn't on the App Store. |

The gate opens when the 3D world is good enough to walk around in. There's no date. The
[full roadmap](docs/roadmap/README.md) has every piece of it.

## Quick start

**The game's server, with a sample workout.** This works on Linux, Windows or a Mac. You need
[Docker](https://www.docker.com) running, and no accounts or keys. On Windows, run it inside WSL.

```sh
git clone --depth 1 https://github.com/OlliePage/ironroad.git
cd ironroad
./tools/scripts/try-it.sh
```

It's a big download, and the first build takes 10 to 30 minutes. When it's done it scores one real gym session and
prints the levels.

**The app.** Open `app/Ironroad.xcodeproj` in Xcode 26 or later, pick an iPhone simulator and press Run. To connect it
to your server, follow stage 2 of [the setup guide](docs/setup.md).

**Do you need a Mac?** Only to build the app, because Apple's Xcode runs on nothing else. The scoring, the loot, the
fights and the server are plain Swift, and you can change and test them on Linux or Windows. You can edit the app's
code there too, but you'll need a Mac to see it run.

**The whole thing, on your own phone.** [The setup guide](docs/setup.md) goes on to a server of your own and the app on
your iPhone and Watch. You'll need a Mac, Hevy Pro and a paid Apple Developer account.

**Using a coding agent?** Most people will. Open the folder in it and paste this:

> Read docs/setup.md and get Ironroad running for me. Start with stage 1 and show me it working before you go on.
> Stop and ask whenever you need an account, a payment, a password or my phone.

## Where things are

| | |
|---|---|
| `app` | The iPhone, iPad and Watch apps |
| `game` | The rules, the content and the server |
| `design` | Art, world scenery and mock-ups |
| `docs` | Guides, decisions and the roadmap |
| `tools` | Scripts for building, testing and releasing |

To change something, start with the [technical guide](docs/technical-guide.md). [The spec](docs/ironroad-app-spec.md)
has every formula.

## Licence

You can use it, change it and share it, but you can't sell it. That's the
[PolyForm Noncommercial License](LICENSE.md). It doesn't cover the name, the icon, the font or some of the
pictures: see [what the licence covers](docs/notice.md).

<sub>Screenshots show sample training.</sub>
