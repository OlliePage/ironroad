# The friends' copy

Friends get a separate private repository, not access to this one. This
repository's history holds training data, release receipts and server details,
and GitHub gives everyone invited to a personal repository permission to push.

```sh
python3 tools/share/export_friends_copy.py /path/to/new-folder
```

`export_friends_copy.py` lists what goes in; anything not listed stays here.
`overlay/` holds the files written for friends: their README, `SETUP.md`, agent
instructions (`CLAUDE.md`, copied to `AGENTS.md`) and three scripts.

To refresh the friends' repository, export again and replace the contents of a
checkout of it, keeping its `.git` folder, then commit and push.

What it still says about the owner, on purpose: three gym sessions used by the
tests (`qa/fixtures`, `qa/calibration/fixtures`), the 109 kg body weight they
were scored with, and the app's Apple team and bundle identifiers.
