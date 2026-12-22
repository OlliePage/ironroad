# Ironroad privacy policy

**Last changed:** 22 December 2026 · **Draft, not published yet**

Ironroad is a game that turns your training into experience points (XP). I run it as a hobby, for myself and
friends I invite. I decide how your information is used and I am responsible for it. The law calls that the
"controller".

- **Who I am:** [OWNER TO FILL IN: your full name]
- **How to reach me about any of this:** [OWNER TO FILL IN: a contact address]

## What I collect, and why

I use your information to run the game for you, and for nothing else. There are no adverts, tracking or
analytics, and I never sell it.

**From Hevy:** your workouts, with their names, times, exercises, sets, weights, repetitions and effort. Also
your saved routines and the notes in them. These become your XP, levels, loot and plans. Ironroad sees the
description and notes on a workout but does not keep them. It only reads your Hevy account and never changes
it.

**From Apple Health:** only what you switch on. There are four switches, all off to begin with, and your iPhone
asks you as well. Ironroad never changes anything in Health.

| Switch | What my server gets | What it never gets |
|---|---|---|
| Recorded workouts | What you did and when, active time, distance, climb and cycling power, and a score worked out from your heart rate | Your heart-rate readings, your maximum and resting heart rates, your date of birth and the energy you burned |
| Sleep recovery | Your Energy level, which sleep raises, and whether your sleep is being counted | When you slept, for how long, and your sleep stages |
| Mindfulness from Health | The XP you earned and when you finished | When you started and how long you took |
| Weigh-ins from Health | Your weight, and when you were weighed | Nothing is held back |

Your Energy could still give me a rough idea of how well you slept. Workouts, mindful sessions and weigh-ins
also come with an id number from Health, so that nothing counts twice.

Switching on workouts or weigh-ins also reads the 14 days before. With workouts on, the game's diaries (its
lists of goals) look further back at walks, runs, swims, yoga and similar, as far as the first workout on my
server. Switching off stops the reading and the sending. What has already counted stays until you ask me to
delete it.

**From you:** the weight you type in, the sessions you plan and the choices you make in the game.

**From your iPhone and Watch:** what notifications need, which is the address Apple uses to reach your device, a
random number for the app and the app's version. Also your time zone, so that they stay quiet at night, and
when you opened a result, so that it does not look new on your other device.

## My legal reason

Health information has extra protection in law, so I use it only with your **explicit consent**. I ask for that
in writing before you join, and it covers everything on this page. None of it is compulsory, and each Health
switch is your choice: with less to go on, you just earn less XP.

You can change your mind at any time. Turn a switch off, or write to me. If you want to stop altogether, I
delete your record.

After that I keep only the record's id number and the date, until no older copy is left. If I ever have to
restore one, they tell me to delete you from it again. My legal reason for this is my "legitimate interest" in
making sure your record stays deleted.

## Who else handles it

I can see your record on my server. These companies handle some of it too:

- **Fly.io** runs the server, which is in London. The server's logs, and daily copies that Amazon holds for
  Fly.io, are kept in the United States.
- **Apple** delivers your notifications. Their words can name a workout, your XP and levels, or a session you
  planned. Apple may hold one for up to a day if it cannot reach your device. If you join through TestFlight,
  Apple also shows me your name, email address and device, how much you use the app, any crashes, and any
  feedback you send. Apple keeps most of what it holds in the United States.
- **Hevy**, in Spain, is where your workouts come from. Ironroad asks it for them and tells it nothing else.
- **Claude**, an AI assistant made by Anthropic in the United States, helps me build and run Ironroad. It can
  see the records involved when I use it to fix a problem, or to copy or delete your information.

UK law allows information to go to the United States if it stays protected. Fly.io has signed up to the UK-US
data bridge, a scheme the UK government has approved. Apple and Anthropic say they use contract terms approved
for this.

Nobody else gets your information, unless the law makes me hand it over.

## How long I keep it

- **On my server:** until you ask me to delete it, or Ironroad closes. I do not delete a record just because
  you stop playing.
- **After you ask:** I delete it within one month. Fly.io's daily copies go within 15 days of that and its logs
  within about 30. Any copy I made by hand goes within 30 days too.
- **On your iPhone and Watch:** until you delete the app. An iPhone backup may still hold some of it, such as
  recent workouts, your weight and past notifications. The app's connection details, and the levels shown on
  your Watch face, can stay in the Keychain, where your devices store passwords.

## Your rights

You can ask me, free of charge, to:

- send you a copy of your information, in a file a computer can read, to keep or take elsewhere;
- correct it;
- delete it;
- stop using it, or use less of it.

Write to me at the address at the top. I will answer within one month.

## If you are unhappy about something

Please tell me. I will reply within 30 days to say I have your complaint, look into it, and tell you the outcome
without undue delay.

You can also complain at any time to the Information Commissioner's Office (ICO), which looks after data
protection in the UK: <https://ico.org.uk/make-a-complaint/> or 0303 123 1113.

## Age

Ironroad is for people aged 18 or over.

## Changes

If I change this policy, I put the new date at the top and message every player before the change takes effect.
I will ask you again before using your health information in any new way.

---

## Not part of the policy: take this section out before publishing

**Do first:** fill in the two blanks, decide about the Claude line
([why](2026-12-22-privacy-audit.md#what-only-the-owner-can-do)), and correct
[two lines in the app](2026-12-22-privacy-audit.md#faults-found-for-other-work) that say less leaves the phone
than does.

**Not built yet.** Change the policy when each of these is ready:

1. **A player's own account.** There is one account and one set of keys today, so nobody else can join yet. Sign
   in with Apple adds Apple's identifier for the player and the dates they signed in.
2. **A player's own Hevy key,** kept on the server so that it can fetch their workouts.
3. **Friends seeing each other's** total level and skill grid.
4. **A Delete my account button, and a link to this page in the app.**

The owner copies or deletes a record by running a command (`docs/operations/account-data.md`). Both commands
are written, but not yet released or tried on real data. The policy promises them, so do that before anyone
joins.
