# Open sign-up and two XP logs: version 60, 29 December 2026

**Version 60's server has been live since 08:18:04 on 29 December 2026.** It runs the image built and rehearsed from `400714e3a`.
**Version 60 has no app of its own.** Everything in it reached players with [version 61's app](2026-12-29-version-61-release.md). The M4 Mac mini, the one
with the 1 TB drive, sent the server. What Ollie can try is in [the note](2026-12-29-night-3-note.md).

## Authority and scope

- Ollie, 29 December 2026, about 06:12, asked whether to open sign-up to anyone with the app and switch off the old shared keys on the live server, as
  part of version 60: "yes". Ollie was told just before the server changed.
- The two XP logs for each account were asked for by Ollie the same morning.
- One migration, `v121-xp-history`. Two settings: `IRONROAD_SIGN_IN` is `open`, `IRONROAD_SHARED_KEYS` is `false`.
- The world, its fights and its shop are in it and stay closed until the 3D world is finished.

## Five builds of the image that were cut off

Between 06:55 and 07:44 Fly's default builder stopped the image build five times, after 3 to 10 minutes, with "failed to solve: Canceled: context
canceled". It has 4 GB of memory. Another customer reported the same on Fly's forum on 6 December, and Fly's support named the small builder as the likely
cause. The sixth build ran on Fly's own builder (`fly deploy --build-only --depot=false`), which got 8 GB, and finished in 30 minutes. Fly's price page says
that neither builder is charged for. It left a builder app, `fly-builder-dappled-surf-3787`, in the account.

**Next time:** use `--depot=false` from the start (`IRONROAD_FLY` can name a wrapper script), or raise the default builder's size under the organisation's
"App builders". Search for an error's text after the second failure, not the fifth.

## The app that could not be sent

The app's run began at 08:17 and took `7cac9f5cb`, the tip of master, not the commit that the checkout stood on (`b75fe02ea`): `make update-after-server`
always builds master. Since the server's commit, pull request 762 had changed five lines in `Sources/IronroadCalibration`. No server uses them, but the
tool rightly refuses an app whose server code is not the live server's. It was stopped at 08:41, after 1,819 iPhone tests had passed and none had failed.

**Next time:** from the commit a server is rehearsed at until the app's run has its own copy of the source, nothing merges that touches the server's inputs.
Read the run's `revision` in its first minute.

## Checks

- **Rehearsal `v60`** on a copy of the live data passed, from snapshot `vs_0R0Dl53KJYYRUyQm0e9k`. 34 routines and 9 plans were compared; none moved.
- **The two XP logs agreed** for each account at each start of the server on the copy.
- **Of 146 tables, 140 were the same row by row** after version 60 had started on the copy. The other six are the list of migrations, two counters of use,
  the list of recalculations, a stored forecast, and today's 14 fading rows. Those 14 grow with the hour of the day, and version 59 grows them too. This
  comparison was made a minute after the deploy, not before it.
- **Going back to version 59 is proven** on the same copy.
- **A fresh snapshot** was taken 49 seconds before the deploy began: `vs_nkVAqpjBRQQkF8lXYY4D`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image, `sha256:38d5a938bbf0f53cfc14f8f2aa30d4b6c7e07ddd18b3015a1ff7889cd5902299`.
  `/health` answers 200, `/auth/apple/challenge` 200, `/skills` without a sign-in 401, and `/skills` with the old shared key 401.

**Not checked:**

- Anything on a real iPhone, iPad or Watch, and signing up as somebody new on the live server.
- `make app-check-full`.

**The notice to players' phones was not sent.** This Mac has not had its one-time push setup ([app updates](app-updates.md)).
