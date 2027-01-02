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
| 4. Visitor | **Answer Rook**, He leaves on Tuesday | Challenges, at the visitor | A visitor is waiting. Others read **See the Stoker**, Leaves on Tuesday |

- With several skills about to drop, line 3 reads **Save 3 skills**, and below it the first to go.
- The rival goes by the name the player gave him.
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
  board. Ask the server nothing new.
- Check by hand once on an iPhone 17 Pro simulator: each line with the app closed, and with it open.
- Apple's own symbols, one colour. One line in What's new.
