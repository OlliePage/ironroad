<p align="center">
  <img src="docs/images/icon.png" alt="Iron Road app icon" width="128">
</p>

<h1 align="center">Ironroad</h1>

<p align="center">
  An iPhone and Apple Watch game whose only input is the training you already do.
</p>

<p align="center">
  <img src="docs/images/home.jpg" alt="Home screen with power level, energy and recent progress" width="24%">
  <img src="docs/images/skills.jpg" alt="Fifteen skills, each with a level" width="24%">
  <img src="docs/images/bag.jpg" alt="Inventory with 28 slots" width="24%">
  <img src="docs/images/fight.png" alt="Design picture for the fight screen" width="24%">
</p>

You finish a workout in [Hevy](https://www.hevyapp.com), or log it in Ironroad itself.
Before you have left the gym, your phone tells you Chest is now level 61.

There are fifteen skills on a RuneScape-style level curve: eleven for muscle
groups, plus endurance, conditioning, flexibility and prayer. Workouts drop loot,
rest restores energy, and levels fade if you stop and return faster when you come
back. The app never tells you what to train, and it has no streaks.

## Where it stands

It works, and one person has been playing it since September 2026. It was built for
that one person. **This copy is for working on the code, or for running a server of
your own.** Expect to spend an evening on it with a coding agent. To play on the
owner's server instead, ask them: friends will join through TestFlight once signing in
is ready, and need nothing from here.

| Part | State |
|---|---|
| Scoring, levels, energy, loot, achievements | Working |
| iPhone and iPad app, Watch app, widgets, notifications | Working |
| Train: log lifts, runs, rides and rows in Ironroad | Working, and still growing |
| World map | Built, but locked in the app |
| Fights | Built, but reached through the map |
| More than one player on a server, friends lists | Being built, and switched off |

The first three pictures are the real app with practice data. The fourth is the
approved design for the fight screen.

## Get it running

Open this folder in a coding agent such as Claude Code or Codex and paste:

> Read docs/setup.md and get Ironroad running for me. Start with stage 1 and show me it
> working before you go on. Ask me which stage I want to reach, and stop whenever
> you need an account, a payment, a password or my phone.

[The setup guide](docs/setup.md) has four stages, and each one is useful by itself:

| Stage | What you get | What you need |
|---|---|---|
| 1 | The scoring server on your computer, with a sample workout | Docker |
| 2 | The app in the iPhone simulator | A Mac with Xcode 26 or later |
| 3 | Your own server scoring your own workouts | Hevy Pro, and a host such as Fly.io |
| 4 | The app on your phone and Watch | A paid Apple Developer account |

To try stage 1 without an agent:

```sh
./scripts/try-it.sh
```

## Finding your way around

| Folder | What is in it |
|---|---|
| `Sources/IronroadCore` | The game's rules, shared by the server and the apps |
| `Sources/IronroadServer`, `Sources/IronroadPersistence` | The server and its SQLite database |
| `Sources/HevyKit`, `Sources/APNsKit` | Talking to Hevy, and sending notifications |
| `Sources/IronroadQA` | The practice server, with a clock you can move |
| `Apps` | The iPhone app, Watch app, widgets and notification screens |
| `Tests`, `AppsTests` | Tests for the package and for the apps |
| `content` | Exercises, items and achievements, in one SQLite file |
| `tools` | Generators for the world and the character, and helper scripts |

Worth reading:

- [The pitch](docs/product/2026-09-06-ironroad-pitch.md), for what it is trying to be
- [The spec](docs/ironroad-app-spec.md), for every formula and constant
- [The server reference](docs/technical-guide.md), for every setting and address
- [The practice server](docs/operations/qa-rig.md), for testing without real workouts

Some documents mention files that are not in this copy. It is a snapshot of a
private working repository, without its history, release notes and design archive.

## Please keep it private

This is shared with friends, not published. It has no open-source licence, it uses
a RuneScape-style font whose own terms are unclear, and the sample workouts are
real ones. Change anything you like in your own copy, but please don't make it
public or put it on the App Store.
