# The build queue

Nobody builds alone. Hand a branch in, go on writing, and read in `status` what became of it.

1. **Hand in**, from your own worktree, when it is pushed: `python3 tools/build/queue.py submit --package 'FooTests|BarTests' --iphone IronroadTests/FooTests`. The same with `--watch` and `--journeys`.
2. **`queue.py status`**: who waits, what is with a builder, and every error with its file and line. `LOG.md` in the queue's folder has it all in order.
3. **A clash** is put aside with its files and with whose branch it is. Join that branch, push, and hand in again. An error is the same: mend it, push, hand in again. If it was not yours, `queue.py again <branch>` puts yours back as it was.
   An error that could be anybody's (more than three match) sends nobody away: the batch is stuck until the lead has found whose it is and says `queue.py drop <n> --without <branch>`. The others wait again.
4. **By hand, with another Mac as the builder:** `queue.py batch` joins and pushes. Compile that commit there with `-IDEBuildingContinueBuildingAfterErrors=YES`, bring the logs back, and run
   `queue.py result <n> app.log watch.log package.log`. It prints the next commit to compile, until there is no error left. Then the same with the tests that `status` names, and `--tests`.
5. **`queue.py run`** does all of step 4 on the Mac it is started on. It refuses while a release runs there, stops when one begins, and stops after 30 minutes of compiling and testing in one batch.
   What it did not reach goes into the next batch once. Journeys are not run yet: it says that they are untested.

## `run` on the M5

It works there unchanged. Its folders go in `settings.json`, in a queue folder of its own on that Mac:

1. Push the base, the branches and `claude/pl-build-queue` to its clone, as `builders/queue/M5.md` says. It has no key for GitHub, so its `remote` is that clone.
2. Make `<drive>/Development/Scratch/ironroad/builders/queue/settings.json`:
   `{"remote": "/Users/olliepage/Developer/ironroad", "worktree": "<drive>/Development/Worktrees/ironroad/build-queue", "building": "<drive>/Development/Worktrees/ironroad/build-queue-compiles",`
   `"scratch": "<drive>/Development/Scratch/ironroad/build-queue", "packages": "<drive>/Development/Cache/ironroad-release-swiftpm", "turn": null, "fresh": true, "side by side": true,`
   `"jobs": {"package": 7, "iphone": 7, "watch": 4}}`, where `<drive>` is `/Volumes/2TB_SSD_Storage/MacOffload`.
3. Copy `waiting/*.json` there from the queue on the M4.
4. `export PATH=/opt/homebrew/bin:$PATH IRONROAD_QUEUE=<drive>/Development/Scratch/ironroad/builders/queue`
5. `python3 <a worktree>/tools/build/queue.py run`, with no screen tests running beside it.
6. Copy `done/*.json` back. `status` on either Mac then reads the same.

`python3 -m unittest discover -s tools/build/tests` tests the queue itself, with stand-ins for the compiler. It takes a minute.
