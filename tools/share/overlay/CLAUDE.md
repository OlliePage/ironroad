# Working in this copy of Ironroad

This is a snapshot shared with friends of the owner, Ollie. Whoever is talking to
you is probably one of those friends, setting it up for themselves.

- **To get it running, follow `docs/setup.md`** in order. Prove each stage before the next.
- Documents and comments refer to files, roadmap ids and pull requests that are not
  in this copy. That is expected. Don't try to restore them.
- **Never use Ollie's servers, Apple team or app identifiers.** Until
  `scripts/personalise.py` has run, the code names `ironroad.fly.dev`,
  `ironroad-dev.fly.dev`, team `4YXXQUP56L` and `uk.co.ollie.ironroad`. Don't deploy,
  sign or send requests while it does. Stages 1 and 2 need none of them.
- Keys belong in `.env`, `Secrets/` or `qa/data/`, which Git ignores, or in the host's
  secret store. Never commit one or print it.
- Ask before anything that costs money, creates an account or changes a phone.

## Building and testing

- `./scripts/test.sh` runs the Swift tests. It needs Swift 6.1 or later. Without a
  local toolchain, use the image pinned at the top of `Dockerfile`, with
  `libsqlite3-dev` and `git` installed.
- `./scripts/test.sh --filter SomeTests` runs one suite.
- `--python` on that script does not work here: its helper is not in this copy.
- Paths under `/Volumes/…_SSD_Storage` are Ollie's own drives. Use a folder of your own
  instead. `tools/content/content.py` takes one from `IRONROAD_CONTENT_SCRATCH`, as an
  absolute path.
- Change app files or settings in `project.yml`, then run
  `scripts/regenerate-project.sh` (XcodeGen 2.46.0). Don't edit the Xcode project by hand.

## Rules the code depends on

- `IronroadCore` has no dependencies. The server and both apps compile the same rules.
- A saved workout keeps the scoring version it was first scored with. Changing a
  formula needs a new version, or old results stop adding up.
- Database migrations only ever get added. Never edit one that has run on real data.
- One server, one SQLite file. Never run two copies against the same database.
- `docs/ironroad-app-spec.md` decides how the game behaves.
- Some tests scan the source for wording and style. Read the test's own comment before
  changing its allowlist.
