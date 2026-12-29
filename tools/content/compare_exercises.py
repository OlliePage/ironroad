#!/usr/bin/env python3
"""Say how a list of exercises from Hevy differs from Ironroad's own.

    python3 tools/content/compare_exercises.py LIST.json [MORE.json ...]

Each file is what Hevy's /v1/exercise_templates sent, saved by you: its pages, or
one plain list of exercises. This reads files only. It asks nobody for anything
and wants no key. An exercise somebody made is counted and never named.

It prints what is new, renamed, changed and gone, with the line to put into
game/sources/IronroadCore/Content/ExerciseLibrary.swift, and changes nothing itself.
Ends with 0 if the two agree, 1 if they differ and 2 if a list cannot be used.
"""
import json
from pathlib import Path
import re
import sys

LIBRARY = Path(__file__).resolve().parents[2] / "game/sources/IronroadCore/Content/ExerciseLibrary.swift"
FIELDS = ("name", "how it is counted", "main muscle", "other muscles")


class Unusable(Exception):
    pass


def kept(path=LIBRARY):
    """Ironroad's own: ID to (name, type, main, others), and the IDs replaced."""
    table = re.search(r'let rows = """\n(.*?)\n *"""', path.read_text(encoding="utf-8"), re.S)
    if not table:
        raise Unusable(f"{path} has no table of exercises")
    exercises, replaced = {}, set()
    for line in table[1].splitlines():
        cells = [cell.strip() for cell in line.split("|")] + ["", ""]
        exercises[cells[0]] = (cells[1], cells[2], cells[3], tuple(cells[4].split()))
        if cells[5]:
            replaced.add(cells[0])
    return exercises, replaced


def sent(documents):
    """Hevy's own, as `kept` has them, and how many others were left out."""
    rows, pages, page_count = [], set(), 0
    for document in documents:
        for part in document if isinstance(document, list) else [document]:
            if isinstance(part, dict) and isinstance(part.get("exercise_templates"), list):
                rows += part["exercise_templates"]
                pages.add(part.get("page"))
                page_count = max(page_count, part.get("page_count") or 0)
            else:
                rows.append(part)
    if page_count > len(pages):
        raise Unusable(f"only {len(pages)} of Hevy's {page_count} pages are here, so the rest would look gone")
    if not rows or not all(isinstance(row, dict) and row.get("id") and row.get("title") for row in rows):
        raise Unusable("this is not a list of exercises from Hevy")
    own = [row for row in rows if row.get("is_custom") is False]
    return {
        row["id"]: (row["title"].strip(), row.get("type") or "", row.get("primary_muscle_group") or "",
                    tuple(row.get("secondary_muscle_groups") or ()))
        for row in own
    }, len({row["id"] for row in rows}) - len({row["id"] for row in own})


def line(identifier, exercise, successor=None):
    name, kind, main, others = exercise
    last = [" ".join(others), successor] if successor else [" ".join(others)] if others else []
    return " | ".join([identifier, name, kind, main] + last)


def differences(ours, replaced, theirs):
    """The report, one line each; empty if the two agree."""
    new = sorted(theirs.keys() - ours.keys(), key=lambda i: theirs[i][0].lower())
    gone = sorted(ours.keys() - theirs.keys() - replaced, key=lambda i: ours[i][0].lower())
    names = {}
    for identifier in ours.keys() - replaced:
        names.setdefault(ours[identifier][0].lower(), identifier)
    report = []
    for identifier in new:
        report.append(f"NEW      {line(identifier, theirs[identifier])}")
        twin = names.get(theirs[identifier][0].lower())
        if twin in gone:
            report.append(f"         It takes the place of {twin}, whose line becomes: {line(twin, ours[twin], identifier)}")
        elif twin:
            report.append(f"         {twin} has the same name, so a player could not tell them apart.")
    for identifier in sorted(ours.keys() & theirs.keys(), key=lambda i: ours[i][0].lower()):
        was, now = ours[identifier], theirs[identifier]
        for field, before, after in zip(FIELDS, was, now):
            if before == after:
                continue
            word = "RENAMED" if field == "name" else "CHANGED"
            show = lambda value: " ".join(value) if isinstance(value, tuple) else value
            report.append(f"{word}  {identifier} {was[0]}: {field} was \"{show(before)}\", now \"{show(after)}\"")
    report += [f"GONE     {identifier} {ours[identifier][0]}: keep its line, for whoever did it" for identifier in gone]
    return report


def main(arguments):
    if not arguments or arguments[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if arguments else 2
    try:
        ours, replaced = kept()
        theirs, others = sent([json.loads(Path(name).read_text(encoding="utf-8")) for name in arguments])
    except (OSError, ValueError, Unusable) as problem:
        print(f"Cannot compare: {problem}", file=sys.stderr)
        return 2
    report = differences(ours, replaced, theirs)
    print(f"Ironroad keeps {len(ours)} exercises and Hevy sent {len(theirs)}. {others} that somebody made are left out.")
    print("\n".join(report) if report else "Nothing is new, renamed or gone.")
    return 1 if report else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
