# The world run: does a real phone hold the 3D world?

The world stays closed until a real iPhone 17 Pro and a real iPad have held it for fifteen minutes. One run gives the
whole answer. It is a demo: no server is asked anything, nothing is spent or won.

## To do it

1. Unplug the iPhone and turn Low Power Mode off. In Safari, type `ironroad://world-run` and open it in Ironroad.
2. Set the battery's number as the top of the screen shows it, press START, and leave it on a table, unlocked.
3. After fifteen minutes it calls. Give it the battery's number again; go to the Home Screen, count to ten and come
   back; turn Low Power Mode on. It plays about four minutes more and calls again with the answer.
4. SEND THE RESULT gives two files: the numbers (JSON) and the same as a page. Then do it on the iPad.

On the Mac, `python3 tools/qa/world_run.py <file.json> <file.json>` says pass or fail for each limit, and ends with 0
only when both machines hold it. If the app was closed or the system ended it, open the link again: what was written up
to then is there to send, and it does not count.

## What it plays

Five rounds of three minutes: the road at a clear noon (65 s), a fight with The Anvil (50 s), the road on a night of
rain (65 s). Those two lights cost the most: the longest shadows, and moon, fires and rain together. The traveller is at
level 99 with something in every slot, in plate and in leather by turns. Things on the road with no finished model are
plain blocks filled with triangles until the fullest scene is at its budget (`VistaCost.limit`). Then come the way back
from the Home Screen and one more round in Low Power Mode.

## The limits

They are in `Apps/iOS/Resources/WorldRun/world-run-limits.json`, each with its reason and Apple's page, and nowhere
else. Apple publishes numbers for lateness (10 ms in each second is good, 25 a warning), for a felt hang (100 ms), for
RealityKit's sixty pictures a second and for heat ("serious" means go down to thirty). It publishes none for memory,
battery or loading, so those are ours, and say so.

The check refuses, by name, anything from a Simulator, and also a build for finding faults, a run cut short, and one that
somebody left during the fifteen minutes. What was not measured does not pass.

## What it cannot see

- A picture that RealityKit made in time and the screen showed late. Instruments' Hitches would show it.
- The pictures on the models that are still to come, and the reading of their files. Run it again when the art is in.
- The battery to better than one in a hundred: the system tells an app only the nearest five, so it asks the person.
- The Watch. RealityKit does not run on it and it draws nothing of the world, so there is nothing to hold.
- What the game does when the phone is hot. It does nothing yet: fewer pictures and a simpler scene at "serious" are owed
  by `wd-scene-motion`. If the run ends hot, that comes first.

The link is in every build, on no page. All of `Apps/iOS/WorldRun` goes before the app is offered to everybody.
