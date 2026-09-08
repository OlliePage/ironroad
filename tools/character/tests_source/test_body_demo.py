"""The authoring reel must exercise the real source without integrating it."""
from dataclasses import replace
import importlib.util
import json
from pathlib import Path
import sys

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools/character'))
spec = importlib.util.spec_from_file_location('body_demo', ROOT / 'tools/character/scripts/body_demo.py')
demo = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = demo
spec.loader.exec_module(demo)


@pytest.fixture(scope='module')
def study():
    return demo.BodyStudy()


@pytest.mark.parametrize('frame,chapter', [
    (0, 'Turnaround'), (179, 'Turnaround'), (180, 'Walk in place'),
    (359, 'Walk in place'), (360, 'Growth while walking'), (629, 'Growth while walking'),
])
def test_chapters(frame, chapter):
    assert demo.sample_at(frame).chapter == chapter


@pytest.mark.parametrize('bad', [-1, 630, 1.5, '2'])
def test_reject_invalid_frame(bad):
    with pytest.raises(ValueError):
        demo.sample_at(bad)


def test_growth_is_quantised_sequential_and_monotone():
    samples = [demo.sample_at(i) for i in range(demo.FRAMES)]
    values = np.array([(s.upper, s.lower, s.definition) for s in samples])
    assert np.all(values[:360] == 0)
    assert np.array_equal(values[-1], [1, 1, 1])
    assert np.all(np.diff(values, axis=0) >= 0)
    assert np.allclose(values * 40, np.round(values * 40))
    assert np.array_equal(values[450], [1, 0, 0])
    assert np.array_equal(values[530], [1, 1, 0])


def test_camera_orbit_returns_to_same_angle_and_walk_clock_continues():
    assert demo.sample_at(179).yaw_degrees - demo.sample_at(0).yaw_degrees == 360
    assert all(demo.sample_at(i).yaw_degrees == 25 for i in range(180, 630))
    assert demo.sample_at(360).clip_frame == (demo.sample_at(359).clip_frame + 1) % 32
    assert demo.sample_at(211).clip_frame == 31
    assert demo.sample_at(212).clip_frame == 0


def test_source_is_not_mannequin(study):
    from ironroad_character import gltf
    actual = gltf.read_glb(demo.SOURCE).primitives[0]
    assert np.array_equal(study.primitive.indices, actual.indices)
    assert len(study.primitive.positions) == len(actual.positions)
    with pytest.raises(ValueError, match='stage-two'):
        demo.BodyStudy(ROOT / 'assets/character/body/base_body.glb')


def test_rest_and_in_place_walk_repeat_without_drift(study):
    assert np.array_equal(study.vertices(demo.sample_at(0)), study.primitive.positions)
    assert np.allclose(study.vertices(demo.sample_at(240)), study.vertices(demo.sample_at(272)))
    assert np.max(np.abs(study.vertices(demo.sample_at(240)) - study.primitive.positions)) > .02


def test_grown_pose_uses_existing_morph_and_skin_math(study):
    from ironroad_character import animation, morph, skinning
    s = demo.sample_at(629)
    skel, p = study.skeleton, study.primitive
    rotations, root = animation.compose_pose(study.clips, 'walk', s.clip_frame, 1, 1, 1, 1)
    offsets = None
    hips = study.clips['walk'].hips_translation
    if hips is not None:
        offsets = np.zeros((len(skel.names), 3))
        offsets[list(skel.names).index('hips')] = hips[s.clip_frame]
    wr, wp = skinning.forward_kinematics(skel, rotations, root_translation=root, joint_offsets=offsets)
    expected = skinning.linear_blend(morph.evaluate(p, 1, 1, 1), p.joints, p.weights,
                                    wr, wp, study.inverse_bind)
    assert np.allclose(study.vertices(s), expected)
    baseline = replace(s, upper=0, lower=0, definition=0)
    assert np.max(np.abs(expected - study.vertices(baseline))) > .025


def test_growth_preserves_rest_stature(study):
    grown = replace(demo.sample_at(0), upper=1, lower=1, definition=1)
    assert abs(study.vertices(grown)[:, 1].max() - 1.8) < .001


def test_all_frames_finite_and_inputs_unchanged(study, tmp_path):
    before = demo.input_hashes()
    record = demo.prepare(tmp_path, study)
    assert demo.input_hashes() == before
    assert record['art_approved'] is False and record['in_game'] is False
    assert len(record['samples']) == 630
    assert record['pose_cache_sha256'] == demo.sha256(tmp_path / 'frames.npz')
    with np.load(tmp_path / 'frames.npz', allow_pickle=False) as data:
        assert data['vertices'].shape == (630, len(study.primitive.positions), 3)
        assert np.isfinite(data['vertices']).all()


@pytest.mark.parametrize('directory', ['assets/demo', 'Apps/demo', 'tools/demo', 'docs/demo', '.'])
def test_outputs_cannot_overwrite_production(directory):
    with pytest.raises(ValueError):
        demo.validate_output(ROOT / directory)


def test_existing_movie_is_never_overwritten(tmp_path):
    (tmp_path / 'body-demo.mp4').write_bytes(b'existing user output')
    with pytest.raises(ValueError, match='already exists'):
        demo.validate_output(tmp_path)


@pytest.mark.parametrize('key,value', [
    ('frames', 629), ('width', 402), ('height', 1700), ('fps', 24), ('duration_seconds', 20.9),
    ('fps', float('nan')), ('duration_seconds', float('nan')), ('decoded_all_frames', False),
])
def test_reject_incomplete_or_wrong_movie(key, value):
    metrics = dict(frames=630, width=804, height=1748, fps=30, duration_seconds=21,
                   decoded_all_frames=True)
    demo.verify_metrics(metrics, 804)
    metrics[key] = value
    with pytest.raises(ValueError):
        demo.verify_metrics(metrics, 804)


def test_committed_reel_receipt_matches_actual_inputs_and_outputs():
    out = ROOT / 'design/authoring/2026-09-08-body-demo'
    if not (out / 'demo.json').is_file():
        pytest.skip('The authoring reel has not been rendered yet')
    record = json.loads((out / 'demo.json').read_text())
    assert record['complete'] and not record['in_game'] and not record['art_approved']
    assert record['render']['rendered_frames'] == list(range(630))
    assert record['movie']['decoded_all_frames'] is True
    demo.verify_metrics(record['movie'], record['render']['width'])
    # This is a dated evidence artifact, not a demand to re-render history on
    # every future pipeline edit. Generation itself checks input immutability.
    assert record['inputs']['assets/character/sources/base_body.source.glb'] == (
        'ead31921f2ca33ec493b71d1140c4ec29bfbee58a6ccf18d2277a791661eb3b6')
    assert all(len(digest) == 64 and int(digest, 16) >= 0 for digest in record['inputs'].values())
    assert record['movie']['sha256'] == demo.sha256(out / 'body-demo.mp4')
    assert all(digest == demo.sha256(out / name) for name, digest in record['outputs'].items())
