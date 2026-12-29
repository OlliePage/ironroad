# A friend comes in

What a friend gets and does, from Apple's invitation to their second build, and
what you, Ollie, do so that they can. **Nobody has been invited.** Every step that
lets somebody in is marked **only you**: no script and no assistant takes it.

## Once, before the first friend

Do them in this order. The rest of this page does not work without them.

| | What | Where |
|---|---|---|
| 1 | Put the [privacy policy](../product/2026-12-22-privacy-policy.md) on a public page. **Only you.** | [Privacy audit](../product/2026-12-22-privacy-audit.md#what-only-the-owner-can-do), item 3. The same list has Fly's agreement, the ICO's question and each friend's written yes. |
| 2 | Put the page's address in `app/project.yml`, at `IronroadPrivacyPolicy`, run `scripts/regenerate-project.sh` and merge. | Apple wants it for a build outside your team, and until it is there none can be made. The app's own Privacy page, in Settings and in the welcome, then ends with a link to it; until then it has no link. |
| 3 | Retire the three shared keys, then set `IRONROAD_SIGN_IN = "friends"` in `game/deploy/fly.toml` and release the server. **Only you.** | [Runbook](production-runbook.md#retiring-the-three-shared-keys). The server refuses to start with friends and shared keys together. |
| 4 | Make the code that Apple's reviewer gets in with. | "Apple's review", below |
| 5 | Fill in TestFlight's Test Information. | "Apple's review", below |
| 6 | Make a group under External Testing, named Friends. Leave its public link off. **Only you.** | App Store Connect, Ironroad, TestFlight |

Before anybody else, invite yourself: your own email address, on an iPhone that has
never had Ironroad. That tries the things at the foot of this page, which no script
can.

## A build that friends can have

```sh
make -C tools update-for-friends
```

It is `make -C tools update` in every way but one: Apple allows this build out to testers
from outside your team. It goes to your own devices like any other. It gives the
build to nobody, sends no invitation and changes no group. Beside a server release it is
`python3 scripts/prepare_testflight.py upload --for-friends --after-server`.

An ordinary `make -C tools update` stays internal-only, so Apple itself refuses to give one
to a friend by mistake.

Before anything reaches Apple, the script stops if:

- any file in the app holds a setup code, a player's key, the server's keys, a
  private key or a Fly token. It names the file and never shows the key;
- a file made for developers is in it: the demo weeks, the avatar pictures, a test
  program;
- the privacy policy has no public address in `app/project.yml`;
- any testing group has a public link, because whoever found it would be in.

The first two hold for every release, not only this one. The files for developers and
the policy's address are looked for before the archive is built, in under a second, and
again in the finished app.

A resumed run stays what it began as. `make -C tools update-check` says which build friends
can have and the day it stops.

## Apple's review

Apple tries the first build of each version before a friend can have it. Later
builds of the same version may need no full review.

A reviewer cannot tell you two words, so they play somebody made up on the
[test server](dev-server.md). Your record is on the other one. Deploy the test server
from the same commit first, then:

```sh
python3 tools/connection/reviewer_code.py
```

The first time it prints two words; let them in as it says and run it again. The
code is then on the clipboard. **It is a key: put it in the review notes and nowhere
else.** Do not run the script again or clear the test server during a review, because
either ends the code.

In App Store Connect, TestFlight, Test Information, paste these.

**Beta app description**

> Ironroad turns real training into a game. Lift, run, ride, row or stretch, and your
> skills gain experience and level up. Record a workout in Ironroad on iPhone, iPad or
> Apple Watch, or let it count what is already in Apple Health. Miss your training and
> your levels fade.

**Feedback email:** the address in the privacy policy. Testers see it.

**Contact information:** your name, email address and phone number. Apple sees them,
testers do not.

**Sign-in required:** no. The notes say how to get in.

**Review notes**

> Ironroad is a hobby project for a few invited friends. It is not on sale and has no
> adverts or purchases.
>
> Accounts are made with Sign in with Apple, and each person is then let in by hand.
> You do not need to wait for that. To get in:
> 1. Open Ironroad, tap BEGIN and go through the opening screens.
> 2. On "Save your progress", tap "I have a setup code".
> 3. Paste this code and tap Connect: [the code]
>
> You are now a made-up player on our test server. In Settings, Body weight, record 80 kg,
> because lifts are scored against it. Then tap TRAIN, start a workout, log a set and
> save it.
>
> Apple Health is optional. Ironroad asks only for what the player switches on, and
> works without it. Location is used only while an outdoor run, walk, ride or row is
> being recorded, to measure and draw it. Bluetooth passes the heart rate from the
> player's own Watch to their own iPad and reads a gym machine they pick.
>
> An account is deleted in Settings, Connection, Delete my account.

**What to test**, for each build: two or three lines from What's new, and:

> Train as you usually do. Tell Ollie about anything that looks wrong.

## Inviting a friend: only you

1. They are 18 or over and have sent you the
   [written yes](../product/2026-12-22-privacy-audit.md#what-only-the-owner-can-do), item 6.
2. Ask which email address they want the invitation at, and check they have an iPhone
   with iOS 18 or later. A Watch needs watchOS 11.
3. In App Store Connect, open the group Friends and add the build. Apple starts its
   review if it needs one.
4. Add the friend to the group by that address. Apple sends the invitation.

## What the friend does

1. **The invitation.** They open Apple's email on the iPhone, install TestFlight from
   the App Store if they have not got it, and tap Accept, then Install.
2. **The welcome.** Four screens show the game and ask for nothing.
3. **Sign in with Apple.** Ironroad gets no name and no email address from Apple.
   Privacy policy, under the button, opens a page that says what Ironroad keeps and who
   sees it. The same page is in Settings afterwards.
4. **Two words**, such as "amber otter". They tap SEND TO OLLIE, or ring you.
   **Only you** let them in: `python3 scripts/player_accounts.py let-in`, live server,
   and no, they do not play yet ([the whole of it](player-accounts.md#somebody-new-wants-to-play)).
   A request lasts 14 days.
5. **In.** They tap "Ollie let me in" and Apple's button once more. They choose the
   name others see, and give their weight, which lifts are scored against. From now on
   they and everybody else who plays
   [see each other's levels](../product/2026-12-28-friends-everybody.md), yours included.
6. **Hevy**, if the server takes players' keys
   ([it is switched on apart](production-runbook.md#hevy_key_encryption_key_base64), and
   waits for Apple's answer). With Hevy Pro they paste their own key. Without, they lift
   in TRAIN, which pays the same.
7. **Apple Health.** They pick what counts. Nothing is on until they pick it.
8. **Alerts**, once there is something to say: straight away, or after their first
   scored workout.
9. **The Watch.** With automatic app install on, Ironroad appears there by itself.
   Otherwise: the Watch app on the iPhone, Ironroad, Install. It follows the iPhone's
   sign-in. They sign in on it as well only to play without the iPhone near.

They start at level 1 with nothing: training counts from the day they join, and no skill
fades in their first week. They never meet a server address, a key or
Developer settings.

## When they say no, or change their mind

| What | What happens | The way back |
|---|---|---|
| No to Apple Health, or one kind of it | That kind earns nothing. iOS does not tell Ironroad about a refusal, so its switch still looks on. | iPhone Settings, Apps, Health, Data Access & Devices, Ironroad |
| Health taken back later | Nothing new is read. XP already earned stays. | The same place |
| No to alerts, or taken back | No alerts. Settings, Notifications says they are denied and has a button to the iPhone's Settings. | That button |
| No to location | An outdoor run is not measured by the iPhone. They type the distance in. | iPhone Settings, Apps, Ironroad, Location |
| No to Bluetooth | No gym machine is read, and no heart rate reaches an iPad. | iPhone Settings, Apps, Ironroad, Bluetooth |
| Hevy refuses their key | Their lifts in Hevy stop counting. The page in Settings says so. | A new key, on the same page |

## A new build, and the 90 days

Everything a friend has earned is on the server, and their sign-in stays on their
iPhone. So an update changes nothing they have: TestFlight installs it over the old
one, or by itself if automatic updates are on. A phone that lost Ironroad gets it all
back by signing in.

Apple stops every build 90 days after its upload, and then their Ironroad does not
open. Nothing is lost, and the next build opens where they left off, but until they
have it nothing counts and their levels go on fading. `make -C tools update-check` warns from
21 days before. Make the build, then add it to the group Friends yourself.

A friend stays on their build until you give them another. Before a server release
that needs newer apps, give them one.

## They leave

They tap Delete my account in Settings, Connection. Or you
[close it](player-accounts.md#a-phone-is-lost-or-somebody-should-stop-playing). Then
take them out of the group in App Store Connect: the build itself goes on opening
until you do or it runs out, though it shows them nothing.

## What has been tried, and what only a phone can say

Scripts have tried the checks above, on made-up apps and on the last three real
archives: no key was in any of them. The way in, two players kept apart and deleting
an account have tests of their own. **No build for friends has been made or sent to
Apple.** On your own spare iPhone, look at:

- [ ] the invitation, the install and the welcome, on an iPhone new to Ironroad;
- [ ] the Privacy page opens and scrolls, from the welcome and in Settings;
- [ ] Settings, Connection has no Developer settings;
- [ ] the waiting words, being let in, and a first workout that earns XP;
- [ ] no to Health and no to alerts at Apple's own sheets, then yes in Settings;
- [ ] the Watch app arrives and shows this player, not you;
- [ ] a second build over the first: still signed in, same levels, and a workout that
      had not been sent yet arrives.

Developer settings come back with five taps on the build number at the foot of
Settings, and go away with five more. Your own devices keep them if they know the test
server or are connected by a setup code.
