"""The refined authoring body must retain the trained-muscle contract."""
import sys
from pathlib import Path
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from geometry import Traveller


def test_every_skill_moves_only_its_region_and_preserves_identity():
    model = Traveller()
    base = model.coordinates({})
    for i, skill in enumerate(model.skills):
        grown = model.coordinates({skill: 99})
        distance = np.linalg.norm(grown - base, axis=1)
        assert distance.max() > 0.005, skill
        assert distance[model.body.membership[:, i] == 0].max() < 1e-9, skill
        assert distance[model.body.base[:, 2] > 0.74].max() < 1e-9, skill


def test_all_twenty_stages_are_finite_and_distinct():
    model = Traveller()
    for skill in model.skills:
        states = [model.coordinates({skill: n}) for n in model.stage_levels]
        assert len(states) == 20
        assert all(np.isfinite(state).all() for state in states)
        assert all(np.max(np.abs(b-a)) > 1e-7 for a,b in zip(states,states[1:])), skill


def test_mixed_build_is_additive_without_changing_other_skill_levels():
    model = Traveller()
    base = model.coordinates({})
    chest = model.coordinates({'chest': 40}) - base
    legs = model.coordinates({'quads': 80}) - base
    np.testing.assert_allclose(model.coordinates({'chest': 40, 'quads': 80}), base+chest+legs, atol=1e-10)


def test_unknown_skill_does_not_silently_make_an_untrained_body():
    model = Traveller()
    import pytest
    with pytest.raises(ValueError):
        model.coordinates({'shoulder': 99})
