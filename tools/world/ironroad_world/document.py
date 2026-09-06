"""Serialisation (world contract §8.3, Appendix B): canonical JSON (what every
hash, the spend-log record and W-DET-02 compare), committed JSON (what golden
files hold on disk), and their SHA-256.

Every region and vista document is integers, strings, bools, `None`, lists and
string-keyed dicts only (W-DET-01); `canonical_json` raises on anything else,
a `float` included, since nothing in a document is ever a float.
"""

from __future__ import annotations

import hashlib
import json


def _normalize(value):
    if value is None or isinstance(value, (bool, str)):
        return value
    if isinstance(value, int):
        return value
    if isinstance(value, dict):
        normalized = {}
        for k, v in value.items():
            if not isinstance(k, str):
                raise ValueError(f"canonical_json: non-string key: {k!r}")
            normalized[k] = _normalize(v)
        return normalized
    if isinstance(value, (list, tuple)):
        return [_normalize(item) for item in value]
    raise ValueError(f"canonical_json: unsupported type {type(value).__name__}: {value!r}")


def canonical_json(obj) -> bytes:
    """UTF-8 canonical JSON (§8.3, Appendix B): object keys sorted by Unicode
    code point, separators `,`/`:` with no other whitespace, integers in
    decimal, non-ASCII escaped as lower-case `\\uXXXX`, no trailing newline.
    Raises `ValueError` naming the offending value for anything that is not
    an int, bool, str, `None`, list/tuple, or string-keyed dict -- a `float`
    included.
    """
    normalized = _normalize(obj)
    text = json.dumps(normalized, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return text.encode("utf-8")


def committed_json(obj) -> str:
    """The exact committed form of Appendix B: `json.dumps(obj, sort_keys=True,
    indent=2, ensure_ascii=True) + "\\n"`. This is what golden files hold on
    disk; W-DET-01 parses one and re-emits it byte-identically.
    """
    return json.dumps(obj, sort_keys=True, indent=2, ensure_ascii=True) + "\n"


def sha256_canonical(obj) -> str:
    """Hex-encoded SHA-256 of `canonical_json(obj)` (§8.3's "canonical SHA-256")."""
    return hashlib.sha256(canonical_json(obj)).hexdigest()
