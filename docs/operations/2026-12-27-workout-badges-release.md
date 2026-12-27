# Which app each workout came from: release of 27 December 2026, night

**Being released.** Server v48 and the TestFlight build that goes with it carry the badges in the Log, on Home and on a
workout's own page (pull request 479). The times, checks and way back are added when both halves have ended.

- What a player notices: each workout shows Ironroad's icon, Hevy's name or a red heart for Apple Health.
- No migration. The server must be live before the app, or no badge shows.
- The TRAIN tab is in this build and stays hidden: `TrainBuild.isReady` is false and `IRONROAD_TRAIN_PARTS` is empty.
- **The way back:** the server to v47, `registry.fly.io/ironroad:rehearsed-26e05451c976`.
