"""Judge every proposed display string with the game's own banned-word lists.

Reads the lists straight from the Swift source so the check cannot drift from the rule:
item and attack names get the fight surface's stricter rule (FightSurfaceStyle scans every
ItemCatalog name and move) plus the app-wide rule; flavour and effect lines get the app-wide
instruction tier (DisplayCopyPolicy), which is what EquipmentCatalog lore is judged by today.
Replicates CopyTokeniser: lowercase, curly apostrophe to straight, split on anything that is
not a letter or apostrophe, drop a trailing 's or ', whole-token or whole-phrase match.
"""

import json
import re
import sys
from pathlib import Path

REPO = Path(sys.argv[1])
ITEMS = json.loads(Path(__file__).with_name("items.json").read_text())


def swift_set(path: Path, name: str) -> set[str]:
    text = path.read_text()
    start = text.index(f"static let {name}: Set<String> = [")
    body = text[start : text.index("]", start)]
    body = "\n".join(line.split("//")[0] for line in body.splitlines())
    return set(re.findall(r'"([^"]+)"', body))


policy = REPO / "Sources/IronroadCore/DisplayCopyPolicy.swift"
app_banned = set()
for group in ("exercises", "loads", "counts", "schedules"):
    app_banned |= swift_set(policy, group)

fight_src = (REPO / "Sources/IronroadCore/FightSurfaceStyle.swift").read_text()
fight_block = fight_src[
    fight_src.index("bannedWords: Set<String> = Set(") : fight_src.index("    )\n")
]
fight_block = "\n".join(line.split("//")[0] for line in fight_block.splitlines())
skills = set(
    re.findall(
        r"case (\w+)",
        (REPO / "Sources/IronroadCore/Skill.swift")
        .read_text()
        .split("public enum Category")[0],
    )
)
fight_banned = set(re.findall(r'"([^"]+)"', fight_block)) | skills


def tokens(text: str) -> list[str]:
    out = []
    for tok in re.split(r"[^a-z']+", text.lower().replace("’", "'")):
        if not tok:
            continue
        if tok.endswith("'s"):
            tok = tok[:-2]
        elif tok.endswith("'"):
            tok = tok[:-1]
        out.append(tok)
    return out


def hits(text: str, banned: set[str]) -> list[str]:
    toks = tokens(text)
    joined = " " + " ".join(toks) + " "
    return sorted(w for w in banned if (f" {w} " in joined if " " in w else w in toks))


shorthand = [re.compile(r"\d+ ?x ?\d+"), re.compile(r"\bx\d+")]
problems = []
checked = 0
for it in ITEMS:
    if it["status"] != "new":
        continue
    names = [it["name"]] + [m[0] for m in it["moves"]]
    for n in names:
        checked += 1
        bad = hits(n, fight_banned | app_banned)
        if bad:
            problems.append((it["id"], "name/move", n, bad))
    for field in ("lore", "fight", "xp"):
        text = it[field]
        if not text:
            continue
        checked += 1
        # XP effect lines name the skill on purpose: skill names are allowed app-wide.
        bad = hits(text, app_banned) + [
            m.group(0) for p in shorthand for m in p.finditer(text.lower())
        ]
        if bad:
            problems.append((it["id"], field, text, bad))

print(
    f"fight rule: {len(fight_banned)} words; app rule: {len(app_banned)} words; {checked} strings checked"
)
for p in problems:
    print("VIOLATION", p)
print("clean" if not problems else f"{len(problems)} violations")
