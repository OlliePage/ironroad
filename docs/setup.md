# Setting up Ironroad

**Here with a TestFlight invitation?** Follow [your first workout](playtesting.md).
You can log lifts in Ironroad without Hevy Pro, developer keys or a server of your own.

## Running your own copy

Written for a coding agent to follow with its person nearby. It is plain enough to
follow by hand.

There are four stages. Each gives you something that works, so you can stop after
any of them. Don't start a stage until the one before it passes its check.

| Stage | Result | Needs | Costs |
|---|---|---|---|
| 1 | The server scores a sample workout on your computer | Docker, curl, Python 3 | Nothing |
| 2 | The app runs in the iPhone simulator | A Mac with Xcode 26 or later | Nothing |
| 3 | Your own server scores your own workouts | Hevy Pro and a host | Hevy Pro, and roughly a few pounds a month for the host |
| 4 | The app is on your iPhone and Watch | An iPhone, and a paid Apple Developer account | Apple's yearly fee |

**Tested so far:** stage 1 was run from start to finish on a clean Linux machine on 29 December 2026, and took 14
minutes. The server has also started with the settings stage 3 uses. Stages 2 and 4, and
putting stage 3 online, come from the owner's own working setup and have not been
tried on anyone else's machine. Expect to fix a thing or two.

**For the agent:** stop and ask before anything that creates an account, costs money
or touches a phone. Never print a key or commit one. Never use the original owner's
servers, Apple team or app identifiers, even to test.

---

## Stage 1: score a workout on your computer

Start Docker, then run:

```sh
./tools/scripts/try-it.sh
```

The first build takes 10 to 30 minutes, because it compiles the whole server. It then
starts a practice server, sends it one real gym session and prints the levels.

**Check:** it prints a list of skills with levels above 1, then `It works.`

If the build stops with a signal 9 or "killed", Docker is out of memory. Give it at
least 8 GB in its settings.

Remove the server with `./tools/scripts/try-it.sh stop`.

## Stage 2: the app in the simulator

This stage needs a Mac with Xcode 26 or later and its iOS platform installed
(`xcodebuild -downloadPlatform iOS`). The app only talks to `https` addresses, so here
the practice server runs directly on the Mac with a certificate made for it.

1. Make the certificate and the practice keys. Use your own weight in kilograms:

   ```sh
   ./tools/scripts/make-qa-certificate.sh
   BODY_MASS_KG=75 swift run --package-path game ironroad-qa reset
   ```

2. Start the practice server and leave it running in its own terminal:

   ```sh
   swift run --package-path game ironroad-qa-server
   ```

3. Start an iPhone simulator, trust the certificate, then build and open the app. Pick
   a device from `xcrun simctl list devices available`:

   ```sh
   xcrun simctl boot <device-id>
   xcrun simctl keychain <device-id> add-root-cert tools/qa/certs/localhost.crt
   xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
       -destination 'platform=iOS Simulator,id=<device-id>' \
       -derivedDataPath game/.build/DerivedData-qa build
   xcrun simctl install <device-id> game/.build/DerivedData-qa/Build/Products/Debug-iphonesimulator/Ironroad.app
   xcrun simctl launch <device-id> uk.co.ollie.ironroad
   open -a Simulator
   ```

   If you have already run `tools/scripts/personalise.py`, use your own identifier in the
   `launch` line.

4. In the welcome, choose **I have a setup code** on the sign-in screen. If you've
   already left the welcome, open **Settings → Connectors → Apple account** and
   expand **Developer settings** in the Debug build. Copy the practice code with
   the command below and tap **Paste**. Keep the code private.

   ```sh
   python3 tools/connection/setup_code.py --env tools/qa/data/qa.env --url https://localhost:8443 --copy
   ```

   If the simulator doesn't see the Mac's clipboard, choose Edit, Automatically Sync
   Pasteboard in the Simulator menu.

5. Send some training, with two days between sessions:

   ```sh
   swift run --package-path game ironroad-qa send full-body-a --repeat 20 --every 2d
   swift run --package-path game ironroad-qa clock advance 1d
   ```

**Check:** pull down on Home to refresh. The total level is above 15, which is where
everyone starts.

[The practice server's guide](operations/qa-rig.md) covers the Watch, test
notifications and what each error means.

## Stage 3: your own server and your own workouts

You need Hevy Pro, because only Pro accounts have an API key and webhooks. These steps
use Fly.io. Any host works if it runs a Docker image all the time, keeps one disk at
`/data` and gives you an `https` address.

1. Choose a server name that nobody on Fly has taken and put it through the code:

   ```sh
   python3 tools/scripts/personalise.py --fly-app <your-server-name>
   ```

2. For a **new, private, single-player server** using the setup code below, change
   these three values under `[env]` in your own `game/deploy/fly.toml` before the
   first deploy. Check that `IRONROAD_PUBLIC_URL` points to your host.

   ```toml
   IRONROAD_SIGN_IN = "off"
   IRONROAD_SHARED_KEYS = "true"
   PUSH_ENABLED = "false"
   ```

   The checked-in settings are for separate Apple accounts. They reject shared
   setup keys. Never enable shared keys on a multiplayer server. Leave push off
   until you have your own credentials in stage 4. If you plan to sign the apps,
   choose your identifiers in stage 4 step 1 **before** creating the database.

3. Get your key from <https://hevy.com/settings?developer>. Then run this in your own
   terminal, not through the agent. It asks for the key, makes up the others and writes
   `.env`, which Git ignores:

   ```sh
   python3 tools/scripts/make-env.py
   ```

4. Create the server and send it the keys:

   ```sh
   fly apps create <your-server-name>
   fly volumes create ironroad_data --size 1 --region lhr --app <your-server-name>
   fly secrets import --app <your-server-name> --stage < .env
   fly deploy --config game/deploy/fly.toml --ha=false
   ```

   Use the same region here as `primary_region` in `game/deploy/fly.toml`. `--ha=false` matters:
   the database is one file, so there must only ever be one server.

5. Back in Hevy's developer settings, add a webhook. The address is
   `https://<your-server-name>.fly.dev/webhooks/hevy`. The authorisation value is the
   whole `HEVY_WEBHOOK_SECRET` from `.env`, including the word `Bearer`.

**Check:** `https://<your-server-name>.fly.dev/health` answers. Finish a short workout
in Hevy, and `fly logs --app <your-server-name>` shows `Workout scored` within a minute or so.

To see it in the app, make a setup code with
`--env .env --url https://<your-server-name>.fly.dev` as in stage 2.

This setup code opens your own record on every device that has it. Keep it to yourself.

[The server reference](technical-guide.md) lists every setting. Back up the
database from time to time: it holds your whole training history.

## Stage 4: on your iPhone and Watch

Notifications need a paid Apple Developer account, so the app as it stands can't be
signed with a free one.

1. Put your own names in. The identifier must be unique to you, such as
   `com.yourname.ironroad`. The Team ID is on Apple's Membership page:

   ```sh
   python3 tools/scripts/personalise.py --bundle-id com.yourname.ironroad --team-id <TEAMID>
   ```

   **The server needs this change too,** and it must have it before its database is
   first created, because the database only accepts devices from the identifier it was
   built with. If stage 3 is already running with different identifiers, preserve its data.
   Use a fresh server and volume for the new identifiers or plan a migration first.

2. Open `app/Ironroad.xcodeproj`, choose your iPhone and press Run. Xcode registers the
   identifiers under your account. If it complains about a capability, check that the
   main app and the Watch app both have Push Notifications and HealthKit, and the
   main app has Sign in with Apple and App Groups.

3. Connect the app with the setup code from stage 3. The Watch gets its connection
   from the phone.

4. For notifications, create an APNs key in Apple's developer portal and download the
   `.p8` file, which Apple offers only once. In your own terminal:

   ```sh
   fly secrets set --app <your-server-name> --stage \
       APNS_TEAM_ID=<TEAMID> APNS_KEY_ID=<KEYID> \
       APNS_PRIVATE_KEY_BASE64="$(base64 < /path/to/AuthKey.p8 | tr -d '\n')"
   ```

   Then set `PUSH_ENABLED = "true"` in `game/deploy/fly.toml` and run `fly deploy --config game/deploy/fly.toml --ha=false`.

**Check:** close the app, finish a workout in Hevy, and a level-up notification arrives.

---

## If something is wrong

| What you see | What it usually means |
|---|---|
| The server stops at once and names a variable | That setting is missing or too weak. It checks them all before starting. |
| `The server rejected the access key` in the app | The app has another server's keys. Make a new setup code. |
| `Couldn't reach the server` in the simulator | The certificate is not trusted. Repeat the `add-root-cert` line. |
| XP stays at zero after a workout on the practice server | It is waiting for the phone's energy reading. Run `swift run --package-path game ironroad-qa clock advance 1d`. |
| An exercise earns nothing | It has no muscle group in the exercise table. See [the content guide](operations/content.md). |
| A document mentions a file you don't have | It stayed in the owner's private repository. Carry on without it. |
