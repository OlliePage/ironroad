---
name: waiters-must-not-match-themselves
description: "A background \"wait until process X exits\" loop using pgrep -f on X's command text matches itself and never ends; wait on a pid or a log line instead"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-10-02T14:43:27.283Z
---

On 2 Oct 2026 I waited for the release rehearsal with `until ! pgrep -f "snapshot_rehearsal.py all --label 1002a"; do sleep 15; done`. The loop's own shell command contains that text, so pgrep always matched it, and the wait never finished. The rehearsal passed at about 13:05, and I noticed at 15:35 only because Ollie asked "progress?". That cost 2.5 hours of a release he was already frustrated was slow. The same mistake had happened on 28 Sep.

**Why:** pgrep -f matches the full command line of every process, including the waiter's own zsh -c wrapper.

**How to apply:** wait on a specific pid (`while kill -0 <pid>; do sleep 5; done`), or on a terminal log line or file the job writes (`until grep -q "Rehearsal PASSED\|STOPPED" <log>`). If pgrep is unavoidable, use the bracket trick (`pgrep -f "[s]napshot_rehearsal"`). Never leave a long job unwatched: also check the terminal tab whenever any other event arrives. Related: [[release-from-m5-mac]].
