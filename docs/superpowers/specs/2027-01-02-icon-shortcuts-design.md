# Shortcuts on the app's icon

2 January 2027. Roadmap card `sh-icon-shortcuts`.

Hold down Ironroad's icon and four lines of our own stand above the ones Apple adds. Ollie asked for them after
seeing Reddit's. He was shown two versions and chose B, the lines that change with the day.

## What it is for

Our reading, not Ollie's words: fewer steps from pocket to first set, and a reason to look at the icon, because it says
what is at stake. It should never spend, lose or record anything by one tap.

![The menu on a normal day](../../images/icon-shortcuts/menu-b.png)
![The menu with a workout open](../../images/icon-shortcuts/menu-b-workout-open.png)

These are mock-ups with sample figures. Apple draws the real menu and sets its look and spacing.

## The lines, from the top

| Line | Says | Opens | Shown |
|---|---|---|---|
| 1. Train | **Back to Push A**, Still open | The open workout or outing | One is open |
| | **Start Push A**, Planned for Saturday | The workout, started. A planned outing opens its page before START | Something is planned today |
| | **Start Pull**, Suggested | The workout, started | Nothing is planned |
| | **Start a workout** | Train | There is no routine to suggest |
| 2. Race | **Race your last row**, 5,000 m in 21:40 | The page before START, with that one chosen to race | Nothing is open, and the last run, row or ride can be raced |
| 3. Save | **Save your Back**, Drops to 61 on Monday | The page of the workout that saves the most, or Home if none would | A skill drops within two days and no plan saves it in time |
| 4. Live now | **Bonus weekend**, 1.5× XP until the end of Sunday | Home, where its banner is | A bonus weekend is on |
| | **Answer Rook**, Leaves on Tuesday. Others read **See the Roadwarden**, Leaves on Tuesday | Challenges, at the visitor | A visitor is waiting |
| | **Beat the Blacksmith**, Push A by Thursday. Before it is taken, **The Blacksmith's wager**, Open until Thursday | His page, which asks before anything is staked | His wager is open or taken |

- With several skills about to drop, line 3 reads **Save 3 skills**, and below it the first to go.
- Line 4 is whatever is live and **ends soonest** (Ollie, 2 January 2027: "any temporary event that could show up there").
  A second live event takes line 3 when no skill needs saving. A new kind of event joins with a name, an end date and a page.
- The rival goes by the name the player gave him, and the line does not say "he": the player chooses the body too.
- With a lift open, lines 3 and 4 stay, and the lift goes on in its bar. With a run open only **Back to your run** is there,
  because a run stands over every page.
- If lines 2, 3 or 4 have nothing to say, these fill up to four, in this order: **See your last result** (not seen yet, or
  its chest is unopened), **Stretch**, **Empty workout**. With a workout open nothing fills: none of them could start.

## Rules

- **A line names the day**, never "today" or "tomorrow". iPhone keeps the lines as they were while the app is closed.
- **A tap is checked first.** If the line is no longer true, the app opens the nearest page (Train, Home or Challenges) and
  starts nothing. Yesterday's plan never starts a workout.
- **No tap spends Kinetics, takes a wager, discards a workout or starts recording an outing.**
- **A connected row races its ghost once the rower has joined.** The page before START already asks for that.
- **Signed out, there are no lines.** They go at once when the player signs out or changes account.
- **The welcome, a fight or a page that must be answered** comes first. The tap waits for it.
- The lines are worked out again when what they say changes, when the app is left, and when a notice wakes it.
- iPhone and iPad have the same lines. The Watch has no such menu.

## What the player gets

- From the icon to a started workout in one hold and one tap.
- A level about to drop, a visitor about to leave or a bonus weekend, seen without opening the app.
- Nothing new to learn or set up, and nothing that can be lost by a wrong tap.

| The tap | Where it lands |
|---|---|
| ![Start](../../images/icon-shortcuts/2-start.jpg) | ![Race](../../images/icon-shortcuts/3-race.jpg) |
| ![Save](../../images/icon-shortcuts/4-save.jpg) | ![Bonus weekend](../../images/icon-shortcuts/5-bonus-weekend.jpg) |
| ![Visitor](../../images/icon-shortcuts/6-visitor.jpg) | ![How it works](../../images/icon-shortcuts/7-how-it-works.jpg) |

The pages are the app's own with sample data, from version 60. `1-menu-live-event.jpg` is the menu during an event.

## How it joins the app

| Part | Where it joins | New or there already |
|---|---|---|
| Choosing the lines | One plain function in `app/sources/Shared/Orchestration`, given today's plan and the suggested routine (`TrainHomePayload`), the last outing (`RunsToRace`), what fades (`AtrophyBoard`) and what is live (`BonusWeekend`, the visitor, `SmithWager`) | New |
| Putting them on the icon | A small publisher beside `PhoneSkillsWidgetPublisher`, which watches the same stores and clears on a change of account | New, same pattern |
| Hearing the tap | `IronroadSceneDelegate`, for a closed app and an open one. It hands the tap to a router, as a tapped notice does | New router, same pattern as `PhoneVisitorRouter` |
| Opening the page | `PhoneRootScreen`: `startFromHome`, `openVisitorsBoard`, `openHomeItself`, the page before START (`RunDesk.setUp`) and a saving workout's page (`HomeRoute.holding`) | There already |
| An event that begins while the app is closed | The server's notice of a visitor or a bonus weekend also wakes the app, as its quiet notices do | A small server change |

iPhone wakes a closed app when it chooses to, and never one the player has swiped away. Then the line comes the next time the app opens.

### What a notice does (part 3, card `sh-icon-wake`)

- The notice of a visitor or a bonus weekend is shown as before. To an iPhone or iPad it also carries Apple's
  `content-available`. In quiet hours the silent one that goes at once does the same work.
- The woken app may have no window, so nothing that the pages hold is there. It asks the server what is live (`/skills` and
  `/events`) and puts that among the lines iPhone kept (`IconShortcuts.woken`). The training lines and a skill to save stay
  as they were. An event that is over goes.
- It leaves the icon alone when nobody is signed in, when a run is open, and when the server does not answer.
- With the app in front its pages read the event instead. The lines are written again each time the app is left.
- A player who has switched off notices of bonus events, or all of Ironroad's, gets the line when the app is next opened.

## Order of work

1. **Training lines.** Start, back to an open workout, and race. Works by itself, so it can go out by itself.
2. **Stakes and live events.** Save, bonus weekend, visitors, the Blacksmith, and what fills a gap.
3. **Waking the app for events.** The server change, with the next server release.

Each part has fast tests for its rows in the table above, and one short check by hand before it goes out.

## Approaches

- **A, the same four lines every day.** Simplest, and always in one place, but it never says anything new.
- **B, lines that change with the day. Chosen by Ollie.** Training stays on top so the thumb learns it. The cost is that a
  line can be out of date, which the two first rules answer.
- **Every line by what matters most.** Not offered: nothing would stay in its place.

## Not in this

Map (the gate is closed), Skills (the widget opens it), Settings, Friends, repairs and wagers. Siri, Spotlight and the
Shortcuts app are separate work.

## Left to the builder

- One plain function picks the lines from what the app already knows, so the fast tests cover every row above without a screen.
- Use the pages and links there are: starting from Home, the page of a saving workout, the page before START and the visitors'
  board. The app asks the server nothing new, but reads the list of past runs, rows and rides again when the Log has a newer entry.
- Check by hand once on an iPhone 17 Pro simulator: each line with the app closed, and with it open.
- Apple's own symbols, one colour. One line in What's new.
