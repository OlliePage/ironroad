"""Authored idle/walk source inspection cannot silently use another rig or gait."""
import copy
from dataclasses import replace
import json
from pathlib import Path
import sys

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools/character/scripts'))
import body_demo as demo
import body_demo_blender as drawer
from ironroad_character import gltf, mathutil


@pytest.mark.parametrize('source,prefix', [('four-clip authoring source', 'Source'),
                                          ('existing shipped clips', 'Shipped')])
@pytest.mark.parametrize('clip', ['walk', 'idle_stand'])
def test_render_label_identifies_actual_motion_source(source, prefix, clip):
    label = drawer.motion_detail({'clip_frame': 0, 'clip_name': clip}, source)
    assert label.startswith(prefix + ' ')
    assert ('walk blend' if clip == 'walk' else 'breathing idle') in label


def test_rest_label_does_not_claim_animation():
    assert drawer.motion_detail({'clip_frame': None}, 'existing shipped clips') == (
        'Exported rest mesh / full 360-degree view')


def test_render_label_rejects_unknown_motion_provenance():
    with pytest.raises(ValueError, match='Unknown motion source'):
        drawer.motion_detail({'clip_frame': 0, 'clip_name': 'walk'}, 'unknown')


@pytest.fixture(scope='module')
def study():
    return demo.BodyStudy()


@pytest.fixture
def four_clips():
    document = gltf.read_glb(demo.CLIPS)
    document.clips = [c for c in document.clips
                      if c.name in {'idle_stand', 'walk', 'walk_heavy', 'walk_light'}]
    return document


def test_actual_authored_motion_replaces_shipped_tracks():
    source = ROOT / 'assets/character/sources/locomotion.source.glb'
    authored = demo.BodyStudy(clips_source=source)
    legacy = demo.BodyStudy()
    raw = {clip.name: clip for clip in gltf.read_glb(source).clips}
    assert set(raw) == {'idle_stand', 'walk', 'walk_heavy', 'walk_light'}
    assert authored.clips_source == source
    for name, clip in raw.items():
        actual = authored.clips[name]
        assert np.array_equal(actual.times, clip.times)
        assert set(actual.rotations) == set(clip.rotations)
        assert all(np.array_equal(actual.rotations[joint], values)
                   for joint, values in clip.rotations.items())
        assert np.array_equal(actual.root_translation, clip.root_translation)
        assert np.array_equal(actual.hips_translation, clip.hips_translation)
    sample = demo.natural_sample_at(240)
    assert not np.allclose(authored.vertices(sample), legacy.vertices(sample))


def test_accept_canonical_four_clips_and_preserve_translation(study, four_clips):
    walk = next(c for c in four_clips.clips if c.name == 'walk')
    # Inspection must retain a candidate track, not claim it is contract-approved.
    walk.hips_translation = np.tile([0, -.025, 0], (32, 1))
    imported = demo.source_clips(four_clips, study.skeleton)
    assert np.array_equal(imported['walk'].hips_translation, walk.hips_translation)


@pytest.mark.parametrize('bad', ['name', 'position', 'orientation', 'duplicate_clip', 'missing_clip', 'fps'])
def test_reject_incompatible_clip_source(study, four_clips, bad):
    if bad == 'name':
        four_clips.skeleton.names[0] = 'different_root'
    elif bad == 'position':
        four_clips.skeleton.rest_positions[1, 1] += .001
    elif bad == 'orientation':
        four_clips.skeleton.rest_rotations[1] = mathutil.q_from_axis_angle([1, 0, 0], 1)
    elif bad == 'duplicate_clip':
        four_clips.clips.append(four_clips.clips[0])
    elif bad == 'missing_clip':
        four_clips.clips.pop()
    else:
        four_clips.clips[0].times *= 1.1
    with pytest.raises(ValueError):
        demo.source_clips(four_clips, study.skeleton)


@pytest.mark.parametrize('bad', ['rotation_length', 'rotation_shape', 'rotation_nan',
                                  'rotation_unit', 'joint_name', 'root_length', 'hips_nan'])
def test_reject_malformed_sampled_tracks(study, four_clips, bad):
    walk = next(c for c in four_clips.clips if c.name == 'walk')
    track = np.tile(mathutil.q_identity(), (32, 1))
    joint = 'upper_leg_L'
    if bad == 'rotation_length':
        track = np.tile(track, (2, 1))
    elif bad == 'rotation_shape':
        track = track[:, :3]
    elif bad == 'rotation_nan':
        track[0, 0] = np.nan
    elif bad == 'rotation_unit':
        track[0, 3] = .5
    elif bad == 'joint_name':
        joint = 'unregistered_joint'
    elif bad == 'root_length':
        walk.root_translation = np.zeros((64, 3))
    else:
        walk.hips_translation = np.full((32, 3), np.nan)
    walk.rotations[joint] = track
    with pytest.raises(ValueError, match='invalid sampled'):
        demo.source_clips(four_clips, study.skeleton)


def test_natural_timeline_has_idle_then_continuous_walk():
    assert demo.natural_sample_at(0).clip_name == 'idle_stand'
    assert demo.natural_sample_at(179).clip_frame == 59
    assert demo.natural_sample_at(180).clip_name == 'walk'
    assert demo.natural_sample_at(180).walk_blend == 0
    assert demo.natural_sample_at(186).walk_blend == 1
    assert demo.natural_sample_at(360).clip_frame == 20
    assert demo.natural_sample_at(629).upper == 1


def test_walk_transition_starts_at_live_idle_not_a_pose(study):
    from_idle = replace(demo.natural_sample_at(180), clip_name='idle_stand',
                        clip_frame=60, walk_blend=1, blend_from_idle=False)
    assert np.allclose(study.vertices(demo.natural_sample_at(180)), study.vertices(from_idle))


def test_pose_sampling_applies_candidate_hips_offset(study):
    with_offset = copy.copy(study)
    with_offset.clips = copy.deepcopy(study.clips)
    with_offset.clips['walk'].hips_translation = np.tile([0, -.025, 0], (32, 1))
    sample = demo.natural_sample_at(240)
    original = study.vertices(sample)
    moved = with_offset.vertices(sample)
    assert np.allclose(moved - original, [0, -.025, 0], atol=1e-7)


@pytest.mark.parametrize('growth,expected', [
    ((0, 0, 0), -.050), ((1, 1, 1), -.040), ((0, 0, 1), -.060),
    ((.5, .25, .5), -.049),
])
def test_hips_gait_blend_matches_rotation_weights(study, growth, expected):
    clips = copy.deepcopy(study.clips)
    for name, offset in [('walk', -.050), ('walk_heavy', -.040), ('walk_light', -.060)]:
        clips[name].hips_translation = np.tile([0, offset, 0], (32, 1))
    assert np.allclose(demo.study_hips(clips, 'walk', 4, *growth), [0, expected, 0])


def test_missing_hips_variant_means_zero_not_base(study):
    clips = copy.deepcopy(study.clips)
    clips['walk'].hips_translation = np.tile([0, -.025, 0], (32, 1))
    clips['walk_heavy'].hips_translation = None
    assert np.array_equal(demo.study_hips(clips, 'walk', 4, 1, 1, 1), np.zeros(3))


def test_pose_sampling_blends_hips_from_live_idle(study):
    candidate = copy.copy(study)
    candidate.clips = copy.deepcopy(study.clips)
    for name, frames, height in [('idle_stand', 120, -.010), ('walk', 32, -.050),
                                  ('walk_heavy', 32, -.040), ('walk_light', 32, -.060)]:
        candidate.clips[name].hips_translation = np.tile([0, height, 0], (frames, 1))
    sample = replace(demo.natural_sample_at(183), upper=1, lower=1)
    _, reference = study.pose(sample)
    _, positions = candidate.pose(sample)
    index = study.skeleton.names.index('hips')
    assert np.allclose(positions[index] - reference[index], [0, -.025, 0])


def test_natural_mode_requires_explicit_motion_source(study, tmp_path):
    with pytest.raises(ValueError, match='explicit authored'):
        demo.prepare(tmp_path, study, natural_motion=True)


def test_source_hashes_name_actual_candidate(tmp_path):
    candidate = tmp_path / 'candidate.glb'
    candidate.write_bytes(demo.SOURCE.read_bytes())
    hashes = demo.input_hashes(candidate, demo.CLIPS)
    assert hashes[str(candidate.resolve())] == demo.sha256(candidate)
    assert 'assets/character/sources/base_body.source.glb' not in hashes


def test_reject_candidate_whose_label_would_lie_about_height(tmp_path):
    document = gltf.read_glb(demo.SOURCE)
    # The codec writer wraps application extras in its own ironroad namespace.
    document.extras = document.extras.get('ironroad', document.extras)
    document.primitives[0].positions[:, 1] *= 1.1
    path = tmp_path / 'oversized.source.glb'
    gltf.write_glb(document, path)
    with pytest.raises(ValueError, match='rest stature'):
        demo.BodyStudy(path)


def test_check_rest_stature_at_growth_not_only_zero(study):
    primitive = copy.deepcopy(study.primitive)
    crown = np.argmax(primitive.positions[:, 1])
    primitive.targets['ir_mass_upper'][crown, 1] += .1
    with pytest.raises(ValueError, match='rest stature'):
        demo.validate_rest_stature(primitive)


def test_completed_relaxed_motion_reel_receipt():
    directory = ROOT / 'design/authoring/2026-09-08-hero-motion'
    receipt = directory / 'demo.json'
    if not receipt.is_file():
        pytest.skip('The new reel is not complete; this is not a movie-verification pass')
    record = json.loads(receipt.read_text())
    assert record['complete'] is True
    assert record['art_approved'] is False and record['in_game'] is False
    assert record['natural_motion_study'] is True
    assert record['rest_stature_grid27_checked'] is True
    assert record['render']['rendered_frames'] == list(range(630))
    assert record['movie']['decoded_all_frames'] is True
    demo.verify_metrics(record['movie'], 804)
    assert record['inputs']['assets/character/sources/base_body.source.glb'] == (
        '150539e41c3cded54f03b8f25dbca1aa353e8d3a5e0ad9b46a72c427021c44f4')
    assert demo.sha256(directory / 'body-v6.source.glb') == (
        record['inputs']['assets/character/sources/base_body.source.glb'])
    assert record['inputs']['assets/character/sources/locomotion.source.glb'] == (
        'a87afcd8ef9d25ffc915bdb28ddca0cc2e6292ff3c026e136c26f20d86819b80')
    assert record['movie']['sha256'] == demo.sha256(directory / 'body-demo.mp4')
    assert all(digest == demo.sha256(directory / name) for name, digest in record['outputs'].items())
    assert record['samples'] == [demo.asdict(demo.natural_sample_at(i)) for i in range(630)]
