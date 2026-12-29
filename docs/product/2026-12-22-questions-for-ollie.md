# Questions only Ollie can answer, 22 December 2026

**Status:** open questions, not decisions. Nothing here is settled until Ollie says so, and silence is
not an answer. "Suggested" is the working session's pick, offered so a one-word reply is enough. Answer
by number.

**Questions 1 to 6 were answered the same day:** see
[Ollie's answers of 22 December](2026-12-22-owner-answers.md). Where the table below suggests more than that
record quotes, the extra part is still only a suggestion.

**Later that day Ollie asked Claude to use its initiative.** Questions Claude has settled since then are in
[Decisions Claude made for Ollie](2026-12-22-decisions-made-for-ollie.md), and Ollie can overrule any of them.

Collected by reading all 82 unfinished nodes on the tech tree against the code and the recorded
decisions. Questions already waiting in
[the 24 September record](2026-09-24-owner-answers.md#postponed-ask-again-another-day) stay there and
are not repeated, except 5b, 5f and 5h.

## Answer these first

Each one lets building start. The number in brackets is how many unfinished nodes sit behind it.

| # | Question | Suggested | Node |
|---|---|---|---|
| 1 | How do friends sign in? | Sign in with Apple: no passwords, no email service, and it survives a new phone. The cheaper route is an invite code from you, but a lost phone then needs a new code. | `pl-auth` (9) |
| 2 | Can a beaten boss be fought again? On record it stays dead, but its moves and drops only show in full after five kills, so a boss could never be fully known. | It stays dead, and one kill reveals everything about a boss. | `fi-bosses` (9) |
| 3 | How often do Whey Shake, Lump of Whey and Creatine Salts drop? The concept notes say 1 in 40 for the salts and 1 in 15 for the old whey ingredient. Mixing is built but cannot be switched on without these. | 1 in 15, 1 in 15 and 1 in 40. Switch mixing on once drinking a Creatine Shake gives its approved 10%. | `it-mixing` (7) |
| 4 | What do things cost in Kinetics? The recorded numbers were set for Move Points: junk sells for 0.25, 0.5 or 1 by rarity, gear for 2, 4 or 8, and the shop charges four times that. 20,000 XP forges five Kinetics. | Start with those numbers and tune them in play. | `wd-move-point-economy` (6) |
| 5 | What counts as training when working out the comeback bonus's seven-day gap? | Gym sessions and recorded activities count. Mindful minutes do not. | `pr-comeback-neglect` (3) |
| 6 | The Preservation Potion was meant to pause decay. You ruled that out on 3 October, but it still drops and does nothing. Stop it, or give it a new effect? | Stop it dropping. Any already in a bag stay as keepsakes. | `it-potions` (3) |
| 7 | *Settled by Claude (D1 to D3 in the [decisions record](2026-12-22-decisions-made-for-ollie.md)):* eight older drafts are closed with their branches kept, and the eight pictures and the Watch face stats are in. | | `go-master-truth` (2) |

The largest decision of all was how far early XP comes down so that gear carries the climb
(`it-progression-contracts`, 10 nodes). *Answered by Ollie on 22 December:* option B. A lifting set pays a
quarter of today's XP, and a full outfit multiplies it by 1.5 to 7. It is built and switched on in
[#428](https://github.com/OlliePage/ironroad/pull/428).

## Quick checks only you can make

8. Has Sleep recovery stayed on since build 3604? (`tf-sleep-setting-survives-update`)
9. Has a session recorded on the Watch shown its result on the Watch? (`pl-health-results-release`)
10. Did you apply the 19 September activity correction (`activity-correction-2026-09-19-row`)? No receipt
    was found. (`pr-activity-scoring`)
11. 5b: did the workout notifications look right and open the right workout on both devices? 5f: does the
    Watch still show skills, history and a result with the phone off? 5h: should the instant webhook be
    proven, or dropped now that five-minute checks work? (`nt-closed-app-proof`)
12. Does Hevy hold a second webhook with an old secret? Deliveries were refused with "header mismatch" on
    4 October. (`nt-closed-app-proof`)
13. *Settled by Claude (D33).* Six old unscored workouts keep the server's health report red, so an alert would fire from day one.
    Suggested: stop counting workouts from before the Hevy connection on 9 September. (`pl-alerting`)
14. *Settled by Claude (D34).* Which alert route? Suggested: a free heartbeat service that emails you when the server goes quiet. It
    needs one free account and one Fly secret. (`pl-alerting`)
15. *Answered by Ollie on 23 December 2026: December's release may, each step once its checks pass.* When may the next
    production deploy run? (`go-server-current`)

## Accounts and friends

16. *Settled by Claude (D6).* Who may register: only people you invite, or anyone with the build? Suggested: only invited. (`pl-auth`)
17. *Settled by Claude (D7).* Is deletion immediate, or is there a grace period, and how long may backups keep deleted data? Fly keeps
    14 days; manual copies have no expiry. (`pl-data-deletion`)
18. *Settled by Claude (D8).* After someone deletes their data or disconnects Hevy, does reconnecting start empty or import again?
    (`pl-data-deletion`)
19. *Settled by Claude (D9).* Do players download their own export, or do you run it for them at first? Suggested: you, at first.
    (`pl-data-deletion`)
20. Is a friendship always mutual, what name does a friend see, and do they see Power level as well as total
    level? (`sh-friends`)
21. Does the leaderboard rank on current total level, which can fall, or the highest ever reached?
    (`sh-leaderboard`)
22. *Settled by Claude (D10).* Must a friend set up the Hevy webhook, or is their Hevy key with five-minute checks enough? Suggested: the
    key is enough. (`pl-hevy-per-user`)
23. *Settled by Claude (D6).* Do friends join TestFlight as internal testers, or external ones, which needs Apple's review and a policy
    page? (`pl-friend-build`)
24. Whose name and contact address go in the privacy policy, and where is it hosted? (`pl-privacy-policy`)

## Fights, prayers and gear

25. *Settled by Claude (D46 in the [decisions record](2026-12-22-decisions-made-for-ollie.md)), except the name:*
    the five prayers' unlock levels, Chi and limits, and what Quickening does. What should Temper be called? It is
    a placeholder for the one that turns Stamina into Chi and back. (`fi-prayer-effects`)
26. *Settled by Claude (D5 in the [decisions record](2026-12-22-decisions-made-for-ollie.md)):* at Prayer 60 Aura
    sight adds resistances only, because everyone can already see "Hits hard". (`fi-aura-sight`)
27. Which XP gear may monsters and bosses drop, and at what odds? (`fi-progression-loot-sources`)
28. Do you still want gear to wear out? If so: what wears it, how fast, and what happens at zero?
    (`it-degradation`, `wd-campfire-services`)
29. *Settled by Claude (D11).* Do the level-99 capes keep "halves skill decay"? It clashes with the 3 October ruling. (`it-equipment-ladder`)
30. *Settled by Claude, 29 December 2026 ([design](../superpowers/specs/2026-12-29-equipment-ladder-design.md)), but for
    the top grade:* 2, 4 or 8 Kinetics by the level a piece asks for. What should the shop pay for gear that asks for
    level 70 or more? 16 is the next step by doubling. (`it-equipment-ladder`)
31. The Whetstone: drop odds, and whether "half a level" is fixed when it is won or used. (`it-charged-items`)
32. *The first settled by Ollie and the rest by Claude, 28 December 2026
    ([design](../superpowers/specs/2026-12-28-former-self-design.md)):* it is there all the same, and beats you; once a
    region, until it is beaten; and the margin. Your former self: what happens when you are weaker than 90 days ago, how often it appears, and what beating
    it gives. (`fi-former-self`)
33. *Settled by Claude (D12).* Does the Bonus XP potion's "next session" mean only a gym session? Suggested: yes, so a short walk cannot
    use it up. (`it-potions`)

## World

34. Does the traveller pay to walk in Move Points, as now, or in Kinetics? (`wd-move-point-economy`,
    `wd-region-tiers`)
35. May the Kinetics wallet go below zero when a Hevy correction removes coins already spent? (`wd-move-point-economy`)
36. May the shop open from the bag before the world opens? (`wd-shop-ui`)
37. How does ninety days of training become the next region's shape: each skill's share of the total, or
    compared with your busiest skill? Built as compared with your busiest until Ollie says otherwise: shares of
    the total are so small that every region would look much alike. (`wd-generator-window`)
38. *Settled by Claude (D13).* The Lowlands has no recorded biome. Suggested: lowland moor, home of its Moor Bandit. (`fi-wild-encounters`)
39. *Settled by Claude (D14).* The campfire at stop 9 is only two stops from the boss; the rule says three. Move it? It is painted on the
    map. (`fi-bosses`)
40. *Settled by Claude (D29).* Where does the bestiary live: the Log, Quests or the map? (`fi-compendium`)
41. *Settled by Claude for now, 28 December: made in code, and heard only with Sound on (`docs/world/music.md`). You
    have not heard it yet.* Where does the music come from, and does it play by default? (`wd-audio`)
42. *Settled by Claude on 28 December 2026, after Ollie said "you can decide and ship".* Are the world's props drawn or
    modelled? (`wd-journey-view`) Modelled, by script, in the look of `design/style/map-framing.png`. The scripts are in
    `tools/world/ironroad_props`.

## Screens and rewards

43. New names for the five placeholder visitors, and do visitors switch on one by one or together?
    (`it-random-events-ui`)
44. What are Skill Grid Fragments for, now that grid styles are rejected? Should they stop dropping? Also the
    Core diary's Elite cosmetic. (`it-cosmetics`)
45. Are achievement points still wanted, now that diaries pay lamps? (`it-achievements`)
46. *Answered by a tester on 18 October: "It needs to show much more detail than this". In the December release.* Cardio workouts: are receipts enough, or do you want duration, distance and heart rate? (`sh-cardio-workout-details`)
47. Live cardio on the Watch: does Ironroad record the workout, or show XP for one recorded elsewhere?
    (`sh-watch-live-cardio`)
48. Watch trend: per skill, or one total? (`sh-watch-activity-trends`)
49. What happens in the prologue, and is it still wanted beside the welcome? (`sh-prologue`)
50. *Built on 28 December as suggested below, for the next release: each tile draws the empty part of its bar.* Is the
    thin bar on each Skills tile settled by the labelled progress inside the skill (audit finding F18)?
    (`qa-audit-closeout`)
51. *Settled by Claude (D55).* When is a night settled enough to show the morning Energy moment? (`en-polish`)
52. May the shared brand concept files, which exist only on branch `codex/iron-road-brand-concepts`, be retired?
    (`ch-brand-exploration`)

## From the October TestFlight reports

Asked by the session that fixed them. 53 is answered; the others can wait.

53. Loot that past runs, rides and swims won but never received is paid once, at the deploy, as unopened loot
    boxes (`v87-activity-chests`), Preservation Potions among it. Should it count only from now on instead?
    **Answered on 23 December 2026:** pay it. Ollie gave the go-ahead for the release after reading that it does.
54. You log a pair of dumbbells as its combined weight (your answer of 24 September). The achievements read that
    figure as one dumbbell, so ten "in each hand" tasks tick at half the intended load, and three tonnage tasks count
    the pair. Should they halve what you log? Nothing is changed until you say. *Suggested:* yes, and keep every tick
    already earned.
55. When Skills opens, the floating bar covers Total level. You said on 4 October that it stays where it is, so
    it does. Should the page start a little lower, so that it can be read? *Suggested:* yes.
56. *Overtaken: 18 of the 48 approved pieces drop since build 3608, and the Barbell is about half of gear finds at
    most.* The Barbell is about 7 in 10 gear finds, because only four other pieces can drop yet (audit finding
    F26). Is that right for now? Still open: which of the 29 pieces that have no item yet comes next?
57. Pets are listed on Collections and again on each skill. Keep both? *Suggested:* keep both.

## From the morning Energy moment

Asked on 28 December 2026 by the session that built it (`en-polish`). Nothing waits for an answer.

58. Do you want a morning notification that says what your sleep restored? The Energy design allows one, off until
    the player turns it on. *Suggested:* no. The moment shows when Ironroad is next opened.
59. Should a night be measured against how long you usually sleep, instead of eight hours for everyone? It would
    change how much Energy a night gives, and so the XP that follows. *Suggested:* not yet.

## Pets

60. Which creature is each skill's pet? None had one, and no pet's look has ever been approved. For the closed
    3D road Claude gave Endurance a fox (AD-063), Flexibility a young deer (AD-064) and Conditioning a tortoise
    (AD-065), as first versions. The old concept sheet draws a golem for Core. *Suggested:* keep all four. (`ch-pet-rig`)

And question 50 above (audit finding F18). *Suggested:* draw the dark track behind the bar on each tile.
