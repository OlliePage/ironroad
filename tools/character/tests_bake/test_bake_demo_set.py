"""Tests for scripts/bake_demo_set.py's index.json shape: it must match the
Swift `BakeIndex`/`BakeIndex.Entry` Decodable in
`app/sources/Shared/Avatar/BakeStore.swift` (that file was read directly for this;
its relevant declarations, quoted verbatim):

    public struct BakeIndex: Decodable, Sendable {
        public struct Entry: Decodable, Sendable {
            public let appearanceKey: String
            public let profileID: String
            public let bodyFingerprint: String
            public let clipsFingerprint: String
            public let wornFingerprints: [String: String]
            public let campFingerprints: [String: String]
            public let profileSHA256: String

            enum CodingKeys: String, CodingKey {
                case appearanceKey = "appearance_key"
                case profileID = "profile_id"
                case bodyFingerprint = "body_fingerprint"
                case clipsFingerprint = "clips_fingerprint"
                case wornFingerprints = "worn_fingerprints"
                case campFingerprints = "camp_fingerprints"
                case profileSHA256 = "profile_sha256"
            }
        }

        public let schema: Int
        public let defaultBakeID: String?
        public let bakes: [String: Entry]

        enum CodingKeys: String, CodingKey {
            case schema
            case defaultBakeID = "default_bake_id"
            case bakes
        }
    }

`bakes` is a `[String: Entry]` map keyed by bake id, not a list -- the
biggest structural difference from an ad hoc schema.
"""

from __future__ import annotations

import importlib.util
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
SCRIPT_PATH = REPO_ROOT / "tools" / "character" / "scripts" / "bake_demo_set.py"
TUNIC_MANIFEST = REPO_ROOT / "design" / "assets" / "character" / "garments" / "tunic_linen" / "tunic_linen.manifest.json"

_ENTRY_KEYS = {
    "appearance_key", "profile_id", "body_fingerprint", "clips_fingerprint",
    "worn_fingerprints", "camp_fingerprints", "profile_sha256",
}
_INDEX_KEYS = {"schema", "default_bake_id", "bakes"}


def _load_module():
    spec = importlib.util.spec_from_file_location("bake_demo_set", SCRIPT_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_index_top_level_has_exactly_the_swift_decodable_keys():
    mod = _load_module()
    index = mod.build_index({"abc123": {"appearance_key": "x"}}, "abc123")
    assert set(index.keys()) == _INDEX_KEYS
    assert index["schema"] == 1
    assert index["default_bake_id"] == "abc123"
    # A map keyed by bake id, not a list -- the Swift side decodes
    # `[String: Entry]`, and a list here would fail to decode at all.
    assert isinstance(index["bakes"], dict)
    assert index["bakes"] == {"abc123": {"appearance_key": "x"}}


def test_index_top_level_accepts_a_none_default():
    mod = _load_module()
    index = mod.build_index({}, None)
    assert index["default_bake_id"] is None


@pytest.mark.skipif(not TUNIC_MANIFEST.exists(), reason="committed character assets not present")
def test_entry_has_exactly_the_swift_decodable_keys():
    mod = _load_module()
    body_fp = mod.bake_mod._fingerprint(REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.manifest.json")
    clips_fp = mod.bake_mod._fingerprint(REPO_ROOT / "design" / "assets" / "character" / "body" / "clips.manifest.json")
    camp_fps = mod._camp_fingerprints(REPO_ROOT)

    entry = mod.build_entry(REPO_ROOT, "somekey", "journey", {"body": "tunic_linen"}, "profile-sha", body_fp, clips_fp, camp_fps)

    assert set(entry.keys()) == _ENTRY_KEYS
    assert entry["appearance_key"] == "somekey"
    assert entry["profile_id"] == "journey"
    assert entry["body_fingerprint"] == body_fp
    assert entry["clips_fingerprint"] == clips_fp
    assert entry["profile_sha256"] == "profile-sha"

    # worn_fingerprints: a map keyed by slot id, one entry per occupied slot.
    expected_tunic_fp = mod.bake_mod._fingerprint(mod.bake_mod._item_manifest_path(REPO_ROOT, "tunic_linen"))
    assert entry["worn_fingerprints"] == {"body": expected_tunic_fp}

    # camp_fingerprints: a map keyed by prop id, all four §2.14 props.
    assert set(entry["camp_fingerprints"].keys()) == {"pack_worn", "pack_ground", "fire", "bedroll"}


@pytest.mark.skipif(not TUNIC_MANIFEST.exists(), reason="committed character assets not present")
def test_entry_worn_fingerprints_is_empty_for_nothing_worn():
    mod = _load_module()
    body_fp = mod.bake_mod._fingerprint(REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.manifest.json")
    clips_fp = mod.bake_mod._fingerprint(REPO_ROOT / "design" / "assets" / "character" / "body" / "clips.manifest.json")
    camp_fps = mod._camp_fingerprints(REPO_ROOT)
    entry = mod.build_entry(REPO_ROOT, "somekey", "equipment", {}, "profile-sha", body_fp, clips_fp, camp_fps)
    assert entry["worn_fingerprints"] == {}
