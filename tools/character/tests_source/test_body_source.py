"""Run the existing body gates on the new source, not on the mannequin.

IRONROAD_BODY_SOURCE=/tmp/body.source.glb .venv-body-source/bin/python -m
pytest tools/character/tests_source -q

Does not replace assets/character/body, rebuild garments or write manifests.
Tests import the existing conformance helpers so authoring cannot quietly
use weaker growth, volume, skin support or geometry thresholds.
"""
from __future__ import annotations

import os
import hashlib
import importlib.util
from pathlib import Path
import subprocess
import sys

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0,str(REPO/'tools/character'))
sys.path.insert(0,str(REPO/'tools/character/scripts'))

from ironroad_character import body,contract,geometry,gltf,morph,validate
from tests import test_body_build as gates
import source_intersections

SOURCE = Path(os.environ.get('IRONROAD_BODY_SOURCE',str(REPO/'assets/character/sources/base_body.source.glb')))
BLENDER=Path(os.environ.get('IRONROAD_BLENDER','/Applications/Blender.app/Contents/MacOS/Blender'))


@pytest.fixture(scope='module')
def source_doc():
    assert SOURCE.is_file(), f'Generate the stage-two source first: {SOURCE}'
    return gltf.read_glb(SOURCE)


@pytest.fixture(scope='module')
def built(source_doc):
    doc = body.sculpted_body({'source':source_doc})
    p = doc.primitives[0]
    mesh = (np.asarray(p.positions,dtype=float),np.asarray(p.indices,dtype=np.int64),np.asarray(p.region))
    return (doc,p),mesh


def test_source_is_rigged_keyed_textured_single_skin(source_doc):
    p,skel,materials = body._load_sculpted_source(source_doc)
    assert len(source_doc.primitives)==1
    assert len(skel.names)==26
    assert set(p.targets)=={'ir_mass_upper','ir_mass_lower','ir_lean',
                            'src_corner_upper_lean','src_corner_lower_lean'}
    assert p.texcoords.shape==(len(p.positions),2)
    assert np.all(np.isfinite(p.texcoords)) and np.all((p.texcoords>=0)&(p.texcoords<=1))
    assert materials[p.material]['baseColorTexture'].startswith(b'\x89PNG')
    assert not source_doc.clips
    assert len(np.unique(p.indices))==len(p.positions)


def test_authoring_provenance_matches_the_actual_inputs(source_doc):
    record=source_doc.extras.get('ironroad',source_doc.extras)['authoring']
    assert record['stage']==2 and record['art_approved'] is False
    assert record['anchor']=='design/style/character.png'
    assert set(record['inputs'])=={
        'tools/character/blender/body.py','tools/character/blender/_rig.py',
        'tools/character/ironroad_character/contract.py',
        'tools/character/ironroad_character/gltf.py',
        'tools/character/ironroad_character/mathutil.py','design/style/character.png',
    }
    for path,digest in record['inputs'].items():
        assert hashlib.sha256((REPO/path).read_bytes()).hexdigest()==digest,path


@pytest.mark.skipif(not BLENDER.is_file(),reason='Blender authoring tool is not installed')
def test_fresh_authoring_is_byte_identical(tmp_path):
    output=tmp_path/'body.source.glb'
    result=subprocess.run([str(BLENDER),'--factory-startup','-b','--python',
                           str(REPO/'tools/character/blender/body.py'),'--','--out',str(output)],
                          cwd=REPO,capture_output=True,text=True,timeout=180)
    assert result.returncode==0,result.stdout[-2000:]+result.stderr[-2000:]
    assert output.is_file(),result.stdout[-2000:]
    assert output.read_bytes()==SOURCE.read_bytes()


def test_export_guard_rejects_a_torn_skin(source_doc):
    import copy
    path=REPO/'tools/character/blender/body.py'
    spec=importlib.util.spec_from_file_location('anatomical_body_author',path)
    author=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(author)
    damaged=copy.deepcopy(source_doc)
    damaged.primitives[0].indices=damaged.primitives[0].indices[:-1]
    with pytest.raises(ValueError,match='non-manifold'):
        author.source_sanity(damaged)


@pytest.mark.parametrize('name',[
    'test_closed_manifold','test_no_degenerate_faces','test_triangle_budget',
    'test_height_and_facing','test_all_regions_non_empty',
])
def test_base_mesh(built,name):
    getattr(gates,name)(built[1])


def test_exact_rig_and_mirror(built):
    (doc,p),mesh = built
    assert np.array_equal(doc.skeleton.rest_positions,np.array([j.position for j in contract.JOINTS]))
    assert geometry.mirror_distance(mesh[0]).max()<=.003
    assert np.all(p.weights>=0) and np.allclose(p.weights.sum(axis=1),1,atol=1e-5)
    forbidden=[contract.joint_index(n) for n in ('root','cape_01','cape_02','cape_03')]
    assert not np.any(np.isin(p.joints,forbidden)&(p.weights>1e-8))


def test_named_boundary(built):
    V,F,regions=built[1]
    mid=(abs(V[:,0])<=.02)&(V[:,2]>0)
    lo=V[mid&(regions==contract.region_index('torso_lower')),1].max()
    hi=V[mid&(regions==contract.region_index('torso_upper')),1].min()
    assert 1.10<=lo<=hi<=1.14


@pytest.mark.parametrize('key',[k.name for k in contract.SHAPE_KEYS if k.required])
def test_support(built,key):
    gates.test_support_respected(built[0],built[1],key)


@pytest.mark.parametrize('case',gates._GROWTH_BANDS)
@pytest.mark.parametrize('mirror',[False,True])
def test_growth_bands(built,case,mirror):
    gates.test_growth_bands(built[0],built[1],case,mirror)


@pytest.mark.parametrize('channel',['mu','ml'])
def test_skeletal_hips(built,channel):
    gates.test_hips_ceiling(built[0],built[1],channel)


def test_definition_is_volume_neutral(built):
    gates.test_ir_lean_whole_body_volume_neutrality(built[0],built[1])
    gates.test_ir_lean_region_volume_neutrality(built[0],built[1])


@pytest.mark.parametrize('loop_id',[l.id for l in contract.LOOPS])
@pytest.mark.parametrize('mirror',[False,True])
def test_definition_is_width_neutral(built,loop_id,mirror):
    gates.test_ir_lean_width_neutrality(built[0],built[1],loop_id,mirror)


@pytest.mark.parametrize('loop_id,channel',gates._MONOTONE_LOOPS)
@pytest.mark.parametrize('mirror',[False,True])
def test_monotone_growth(built,loop_id,channel,mirror):
    gates.test_width_monotone_in_channel_grid(built[0],built[1],loop_id,channel,mirror)


@pytest.mark.parametrize('sample',morph.GRID27)
def test_grid27(built,sample,monkeypatch):
    # Exactly the existing candidate query, triangle kernel, threshold and
    # returned arrays, with only the narrow-phase temporary rows batched.
    # The original all-at-once call creates >35 million candidates for this
    # source and pages tens of GB. Function-scoped substitution leaves the
    # production validator untouched; test_source_intersections proves parity.
    monkeypatch.setattr(geometry,'self_intersections',source_intersections.self_intersections)
    gates.test_grid27_well_formed(built[0],built[1],sample)


def test_stature_head_and_hand_identity_at_every_corner(built):
    (_,p),(V,F,regions)=built
    immutable=np.isin(regions,[contract.region_index(n) for n in
                              ('head','hand_L','hand_R','foot_L','foot_R')])
    for sample in morph.GRID27:
        shaped=morph.evaluate(p,*sample)
        assert np.max(np.linalg.norm(shaped[immutable]-V[immutable],axis=1))<.0005
        assert abs(shaped[:,1].max()-1.8)<.001
        assert abs(shaped[:,1].min())<.001


def test_round_trip_keeps_skin_and_uv(source_doc,built):
    p=built[0][1]
    source=source_doc.primitives[0]
    assert np.array_equal(p.texcoords,source.texcoords)
    assert np.allclose(p.weights,source.weights)
    assert np.array_equal(p.joints,source.joints)
    gates.test_targets_are_quantized(built[0])


def test_registered_poses_stay_in_the_render_volume(built):
    doc,p=built[0]
    clips=gltf.read_glb(REPO/'assets/character/body/clips.glb')
    finding,_=validate._anm07_env02_matrix(
        p,doc.skeleton,clips,frozenset(),morph.CORNERS17,
        [c.name for c in contract.CLIPS],check_self_intersection=False)
    assert finding.ok, finding
