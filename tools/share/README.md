# The friends' copy

Friends get a separate private repository, not access to this one. This
repository's history holds training data, release receipts and server details,
and GitHub gives everyone invited to a personal repository permission to push.

```sh
python3 tools/share/export_friends_copy.py /path/to/new-folder
```

`export_friends_copy.py` lists what goes in; anything not listed stays here.
`overlay/` holds the files written for friends: their README and agent instructions
(`CLAUDE.md`, copied to `AGENTS.md`). `docs/setup.md` and its three scripts are the main ones.

Before it is given to anybody, prove that it stands on its own:

```sh
python3 tools/share/try_friends_copy.py /path/to/another-new-folder
```

That writes a second copy, gives it a friend's names, and fails if anything in it
needs a file that stayed here or still carries the owner's names. It builds nothing,
and ends by printing the two trial runs that do. Delete the folder afterwards.

Friends who only want to play don't need any of this. They join by TestFlight (Ollie,
26 December 2026). The copy is for a friend who wants to work on the code.

To refresh the friends' repository, export again and replace the contents of a
checkout of it, keeping its `.git` folder, then commit and push.

What it still says about the owner, on purpose: three gym sessions used by the
tests (`qa/fixtures`, `qa/calibration/fixtures`), the 109 kg body weight they
were scored with, and the app's Apple team and bundle identifiers.
