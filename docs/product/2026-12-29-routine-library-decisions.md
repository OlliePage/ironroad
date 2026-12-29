# The routine library: what was decided while it was built

Live since 29 December 2026 (Server v55, TestFlight build 3643). Ollie approved the design; these are the smaller
choices made on Ollie's behalf while building it. Any of them can be changed. After each: what it costs if it was the wrong choice.

## What you see

1. Exercise names are not counted as a change from Hevy. *A rename is taken without a word.*
2. A routine Hevy sends for the first time, when your own version already stands for it, is not announced as new. *You are not told of it.*
3. What Hevy no longer has comes after Hevy's routines, and folders you make here come after those. *An odd order in the list.*
4. A folder renamed in Hevy is not counted as a change. *You are not told.*
5. A routine from Hevy with no date and no repetitions would say "newer" on a saved plan. No real routine is like that. *A needless mark.*
6. "That needs a signal." shows when a page cannot be opened, and a refresh says nothing to a player whose Hevy was never read. *One wording.*
7. On iPad, folders and Hevy's version open in the right-hand side. *One look.*
8. There is no "≈" before the XP on Hevy's version. *One look.*
9. "SHOWING THE LAST COPY" is gone, because the routines are now Iron Road's own. A refused Hevy key says "NOT UPDATED FROM HEVY". *One box.*
10. Two wordings were added: "Name the folder" and "Move". *Two words.*
11. A change made just before "Delete routine" is sent first when the routine came from Hevy. *The delete waits for one more answer.*
12. After Use Hevy's and then Undo, "Newer in Hevy" does not come back until Hevy changes the routine again. *You read Hevy's version in Hevy.*
13. Deleting your own version twice leaves Hevy's standing. *One more delete.*
14. A key for a different Hevy account adds its routines beside the old ones. *Routines to delete by hand.*
15. There is no clearing in bulk and no list of deleted routines, as the approved design says. Undo lasts six seconds. *A routine deleted by mistake has to be brought back for you.*
16. If you change a routine on one device while another refreshes from Hevy, yours wins and the clash is not shown. *Hevy's change is not pointed out.*
17. A change in Hevy to only the top of a repetition range, or to RPE, is taken without being counted. *A refresh says nothing is new.*
18. A refused Hevy key says "Hevy did not answer" in TRAIN; planning explains the key. *A trip to planning to find out why.*
19. The round arrow and the Hevy badge keep the drawing and letters they had. *One look.*
20. Deleting waits for the server's answer, although the drawing goes back at once. *About a second.*
21. Four looks were mended to match the drawings: the loaded bar on a routine's weight, the foot of the iPad page, the pencil's place, the weight button's border. *Four looks to undo.*
22. Planning prices the weight that START offers, so 24 estimates moved. *A forecast is too high; nothing saved or paid is.*
    Ollie confirmed on 28 December: "Offer the same weight as last time."

## Behind the screens

23. A player who never had Hevy has an empty library, not none, so that they can still make folders. *Nothing.*
24. An answer sent twice, because the reply was lost, is accepted. *Nothing.*
25. A Watch's own key can read Hevy's version of a routine and cannot change the library. *Nothing.*
26. After going back to the old server, the new app cannot delete or move Hevy's routines. *A button that says it needs a signal.*
27. The exercise list is read more often when a routine has an exercise deleted in Hevy, as before. *A slower list.*
28. The comparison of routines before a release runs only when asked for (`--compare-routines`). *Somebody must remember it; the runbook says so.*
29. That comparison lets a week's XP differ by 1 XP. *A difference that small would pass.*
30. The library's database step is number 101, after the one for your own exercises. *The two must never swap.*
31. This branch waited for Train's, and joined it before it reached master, so that one build covered both. *One more small join.*

## How it was tested

32. The server and the apps were two pieces of work with 30 minutes of testing each. *Up to 30 minutes that Ollie did not mean.*
33. Passed tests were not run a second time after each step. *A fault elsewhere shows at the end.*
34. Some tests were written beside the code and were not first seen to fail. *Such a test could pass without proving anything.*
    The plan was to break the merging code once, to prove that its tests notice. That was not done.
35. The independent check read the code before the last look fixes. *Those had no second pair of eyes.*
36. No tests were run past the limit; the release's own build, tests and rehearsal were the last check. *A fault there costs one more run.*

## Small faults that are known and left

- Two devices refreshing from Hevy in the same seconds can show the older contents until the next refresh.
- If the server goes back a version and forward again, a routine deleted on the new one and changed on the old one is hidden.
- A routine changed and deleted at once can show in the list again for a moment.
- Hevy's version shows nothing outlined when only its order, supersets or name differ.
- A plan can say "changed since you planned it" after a change of weight only.
- "Deleted on another device." is also said when the other device had chosen Hevy's version.
