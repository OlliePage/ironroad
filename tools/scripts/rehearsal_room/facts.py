"""What a rehearsal may say about the database it ran on, and the only door that
an answer goes through.

The rehearsal runs on Fly, on a volume made from a snapshot of the live database
(`inside.py`). It answers in counts, yes or no, and words that stand in
Ironroad's own code: the name of a table, a migration, a log message without its
details. `check` is asked twice, before an answer is written there and before one
is shown or kept here. It never repeats what it refuses.
"""

from pathlib import Path
import re

LARGEST_ANSWER = 200_000

BOOT_CHECKS = (
    "listened",
    "exit_code_0",
    "shut_down_cleanly",
    "integrity_ok",
    "foreign_keys_ok",
    "ledger_matches_rehearsal",
    "protected_tables_unchanged",
    "xp_logs_agree",
)
STAGES = (
    "copy",
    "room",
    "ledger",
    "boot 1",
    "boot 2",
    "today's server on the result",
    "today's server on its own copy",
    "routines",
)
WAY_BACK = ("passed", "failed", "same image", "not run")
LEVELS = ("notice", "warning", "error", "critical")


class Refused(Exception):
    """An answer holds something that is not on the list. Says where, never what."""


# ------------------------------------------------------------------ our own words


def vocabulary(root):
    """Every word that Ironroad's code can lend to an answer. Read from the same
    commit on both sides, so the room cannot bring in a word of its own."""
    files = sorted((Path(root) / "game/sources").rglob("*.swift"))
    texts = [path.read_text(encoding="utf-8") for path in files]
    code = "\n".join(texts)
    said = re.findall(r'logger\s*\.\s*(?:notice|warning|error|critical|info)\(\s*"((?:[^"\\\n]|\\.)*)"', code)
    failures = set()
    for name, body in re.findall(r"enum (\w+)[^{\n]*\bError\b[^{\n]*\{(.*?)^\}", code, re.S | re.M):
        failures.add(name)
        for line in re.findall(r"^\s*case ([^\n]*)", body, re.M):
            # `case one, two(String)`, and not a `case .one:` of a switch.
            failures.update(re.findall(r"(?:^|,)\s*(\w+)", re.sub(r"\([^)]*\)", "", line)))
    return {
        "files": {path.name for path in files},
        # One with a value in it is counted and never shown.
        "messages": {text for text in said if "\\" not in text and len(text) > 8},
        # Only a name with a capital inside: `missing` could be a word of a title.
        "failures": {name for name in failures if re.search(r"[a-z][A-Z]", name)},
        "migrations": set(re.findall(r'registerMigration\(\s*"([^"]+)"', code)),
        "names": set(re.findall(r"\b[a-z][a-z0-9_]*\b", code)),
    }


# ------------------------------------------------------- what each part may hold


def _refuse(where):
    raise Refused(f"The answer has something at {where} that a rehearsal may not say.")


def count(value, where, words):
    if type(value) is not int or not 0 <= value <= 10**12:
        _refuse(where)


def yes_or_no(value, where, words):
    if type(value) is not bool:
        _refuse(where)


def one_of(*allowed):
    def rule(value, where, words):
        if type(value) is not str or value not in allowed:
            _refuse(where)

    return rule


def like(pattern):
    def rule(value, where, words):
        if type(value) is not str or not re.fullmatch(pattern, value):
            _refuse(where)

    return rule


def word(kind):
    """One of Ironroad's own words, of that kind."""

    def rule(value, where, words):
        if type(value) is not str or value not in words[kind]:
            _refuse(where)

    return rule


def several(rule, most=400):
    def rules(value, where, words):
        if type(value) is not list or len(value) > most:
            _refuse(where)
        for index, item in enumerate(value):
            rule(item, f"{where}[{index}]", words)

    return rules


def each(key, rule, most=400):
    """A list by name. A name that is refused is not repeated either."""

    def rules(value, where, words):
        if type(value) is not dict or len(value) > most:
            _refuse(where)
        for name, item in value.items():
            key(name, f"a name in {where}", words)
            rule(item, f"{where}.{name}", words)

    return rules


def parts(**known):
    def rules(value, where, words):
        if type(value) is not dict or value.keys() - known.keys():
            _refuse(where)
        for name, item in value.items():
            known[name](item, f"{where}.{name}", words)

    return rules


COMMIT, DIGEST = like(r"[0-9a-f]{40}"), like(r"sha256:[0-9a-f]{64}")

# What a table that changed says of it (`inside.explain`).
CHANGE = parts(
    table=word("names"),
    before=count,
    after=count,
    gone=count,
    new=count,
    changed=count,
    columns=each(word("names"), parts(changed=count, emptied=count, filled=count, higher=count, lower=count)),
    xp=one_of("the same", "higher", "lower"),
    players=count,
    owner=yes_or_no,
    readable=yes_or_no,
    # Which exercises are at fault is never said: players name some themselves.
    exercises=several(
        like(
            r"the table is gone|\d+ of \d+ exercises are gone|\d+ exercises read differently \([a-z_, ]+\)"
            r"|\d+ new exercises are not in Ironroad's own list|\d+ new exercises are not as Ironroad's own list has them"
            r"|only \d+ of the \d+ in Ironroad's own list are there"
        )
    ),
)

# What is said of a server's log (`inside.read_log`).
LOG = parts(
    crash=like(r"Signal \d{1,2}|Program crashed"),
    messages=several(parts(level=one_of(*LEVELS), message=word("messages"), times=count)),
    others=each(one_of(*LEVELS), count),
    last=word("messages"),
    failures=several(word("failures")),
    places=several(parts(file=word("files"), line=count)),
    sqlite=several(count),
    names=several(word("names")),
)

BOOT = parts(
    checks=each(one_of(*BOOT_CHECKS), yes_or_no),
    exit_code=count,
    seconds=count,
    exercises=several(count, most=2),
    damaged=parts(lines=count, names=several(word("names")), readable=yes_or_no),
    orphans=several(parts(table=word("names"), parent=word("names"), rows=count)),
    # Migrations the database should have and has not, or has and should not.
    ledger=parts(missing=several(word("migrations")), extra=several(word("migrations")), unknown=count, order=yes_or_no),
    changed=several(CHANGE),
    # Each account's two XP logs, set side by side by the server itself.
    xp_logs=parts(differ=count, not_compared=count, skills=several(word("names"))),
    log=LOG,
)

ROUTINE = like(
    r"(?:TRAIN's routines, their folders and order|when each was last done|what each last earned"
    r"|planning's folders, their routines and order|saved plans): (?:\d+ before, \d+ after|\d+ of \d+ differ)"
    r"|the week's XP with nothing ticked|the new server did not answer /(?:train|forecast/plans|forecast/routines) \(\d+\)"
    r"|\d+ routines are missing once today's server is put back|today's server did not answer"
    r"|today's server lists \d+ of the \d+ routines from Hevy|today's server lists no routines"
)

ANSWER = parts(
    run=count,
    commit=COMMIT,
    release=DIGEST,
    today=DIGEST,
    # The commit whose settings today's server had in the room, if not this one's.
    settings=like(r"[0-9a-f]{12}"),
    status=one_of("running", "passed", "failed", "broken"),
    stage=one_of(*STAGES),
    # What stopped it, when it was the rehearsal itself and not a server.
    fault=like(r"[A-Z][A-Za-z]{2,40}"),
    copy=parts(bytes=count, wal_bytes=count, tables=count, integrity_ok=yes_or_no, foreign_keys_ok=yes_or_no),
    room=parts(no_network=yes_or_no, only_its_own_settings=yes_or_no, knows_the_checkouts_migrations=yes_or_no),
    policy=like(r"[A-Za-z]{3,40}"),
    ledger=parts(before=count, appended=several(word("migrations")), agrees=yes_or_no),
    rows=each(word("names"), count),
    pending=several(count, most=3),
    boots=several(BOOT, most=2),
    way_back=parts(status=one_of(*WAY_BACK), boot=BOOT),
    routines=parts(
        status=one_of("passed", "failed"), listed=count, plans=count, estimates_moved=count, differences=several(ROUTINE)
    ),
)


def check(answer, words):
    """The answer itself, if there is nothing in it but what may be said."""
    ANSWER(answer, "the answer", words)
    return answer
