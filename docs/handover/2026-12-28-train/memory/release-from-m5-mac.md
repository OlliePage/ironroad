---
name: release-from-m5-mac
description: "Server release from the M5 Mac mini: rehearsal, flyctl, Colima, auto-mode blocks"
metadata:
  node_type: memory
  type: project
  originSessionId: e1de8653-0a26-435c-a86c-3010a4406951
  modified: 2026-10-02T10:12:15.878Z
---

Ollie (2 Oct 2026): run the whole release yourself. If auto mode blocks a step, say which and why, and hand him that one line.

- Rehearsal: `tools/scripts/snapshot_rehearsal.py all --preapprove-rehearsal`, so nothing needs typing. Check no other rehearsal is running first.
- flyctl is from Homebrew; Docker is the Colima profile `ironroad` through `DOCKER_HOST` (command in the runbook; it must also share `.git/ironroad-rehearsals`). Its "Docker disk on INTERNAL drive" warning is false.
- Migration step has a hard 60-minute limit; avoid bulk disk work alongside it.
- Auto mode has at times blocked `fly deploy`, `make update` and `fly ssh console`; try, then hand over. The deploy must happen within 30 minutes of the fresh snapshot.
- "Image not found" just after a remote build is registry lag: check `docker manifest inspect`, resume the same label. Waits must also end on STOPPED.
- No READ_API_KEY on this Mac, so the authenticated baseline cannot run; Ollie checks on his phone.
- A CLI run on the live machine can hit `database is locked`; retry.
- Colima's own 20 GB disk is full (27 Dec 2026), so its Docker will not start. Made a small separate profile with `colima start <name> --activate=false` and `DOCKER_HOST`, then `colima delete <name> --data -f`. Ollie has not been asked about clearing the old images.
- Other sessions release from other Macs without notice: re-read `fly releases` in the same command as the deploy. On 27 Dec 2026 v42 landed mid-rehearsal.
- XP on a copy only matches the live server with the real body mass, not the rehearsal's 80 kg (docs/operations/2026-12-27-decay-warnings-on.md).
- App uploads: the M5's first key (Developer role) was refused at export. Ollie made an Admin team key on 27 Dec 2026, now in the shared TestFlight settings file, and a kept archive then exported for the store in 27 seconds. First upload from this Mac: build 3614, 27 Dec 2026, no trouble at Apple. Leave Docker on until the app half ends, or the phone notice can fail; resuming the finished run sends only the notice (under 2 minutes).
