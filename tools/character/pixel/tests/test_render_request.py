"""Portable authoring contract tests; NumPy plus stdlib unittest only."""
from __future__ import annotations

import hashlib
import importlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
import zipfile

import numpy as np

MODULE = "tools.character.pixel.render_request"
try:
    api = importlib.import_module(MODULE)
except ModuleNotFoundError as error:
    if error.name != MODULE:
        raise
    api = None

SKILLS = ("chest", "back", "shoulders", "biceps", "triceps", "forearms", "quads", "hamstrings", "glutes", "calves")
HERE = Path(__file__).resolve().parents[1]


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def arrays():
    """Tiny complete schema fixture, never a copy of the retained human."""
    bones = ["root", "spine01", "spine02", "spine03", "spine04", "spine05", "neck01", "head"]
    bones += [f"{part}.{side}" for side in ("L", "R") for part in (
        "pelvis", "upperleg01", "upperleg02", "lowerleg01", "lowerleg02", "foot", "clavicle", "shoulder01", "upperarm01", "upperarm02", "lowerarm01", "lowerarm02", "wrist")]
    v, b = 6, len(bones)
    base = np.array([[-.2,-.1,.2],[.2,-.1,.2],[0,.2,.4],[-.1,0,.7],[.1,0,.7],[0,0,1.]],dtype=np.float64)
    out = dict(base=base, bulk=np.ones_like(base)*.001, bulk_heavy=np.ones_like(base)*.002,
               faces=np.array([[0,1,2],[3,4,5]],dtype=np.int32), bones=np.array(bones,dtype='U15'),
               weights=np.ones((v,b),dtype=np.float32)/b,
               bone_head=np.tile([0.,0.,.1],(b,1)), bone_tail=np.tile([0.,0.,.9],(b,1)),
               parent=np.array([-1]+[0]*(b-1),dtype=np.int64), rig_offset=np.zeros(3,dtype=np.float32),
               **{'check:standing':base.copy()})
    for group in ('body','helper-l-eye','helper-r-eye','lips','ears','scalp','nipple','fingernails','toenails','genitals'):
        out['group:'+group]=np.ones(v,dtype=np.bool_)
    for target in ('chest','back','shoulders','upperarm','forearms','upperleg','glutes','calves'):
        for suffix in ('','_decr','_size'):
            out['target:'+target+suffix]=np.ones_like(base)*.001
    for pose in ('standing','seated'):
        out['pose:'+pose]=np.tile(np.eye(4),(b,1,1))
    return out


def declared_npy(shape, descr, payload=b'', version=(1,0), declared_header_size=None):
    """Tiny header only; never allocate its declared array."""
    header=(repr(dict(descr=descr,fortran_order=False,shape=shape))+'\n').encode('latin1')
    length=len(header) if declared_header_size is None else declared_header_size
    return b'\x93NUMPY'+bytes(version)+length.to_bytes(2 if version==(1,0) else 4,'little')+header+payload


def replace_member(path, name, replacement):
    result=io.BytesIO()
    with zipfile.ZipFile(path) as source, zipfile.ZipFile(result,'w',compression=zipfile.ZIP_DEFLATED) as target:
        for member in source.namelist():
            target.writestr(member,replacement if member==name else source.read(member))
    return result.getvalue()


class ContractTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(api, "authoring request/capability API must exist")
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.body = self.root/'body.npz'
        self.fit = self.root/'fit.json'
        np.savez_compressed(self.body,**arrays())
        self.fit.write_bytes((HERE/'fit99.json').read_bytes())

    def resource(self):
        return api.BodyResource(self.body,digest(self.body),self.fit,digest(self.fit))

    def request(self,**kw):
        return api.RenderRequest(dict.fromkeys(SKILLS,1),**kw)

    def test_complete_levels_reject_missing_unknown_and_invalid(self):
        valid=dict.fromkeys(SKILLS,1)
        for bad in ({}, {**valid,'energy':1}, {k:v for k,v in valid.items() if k!='chest'},
                    {**valid,'chest':True}, {**valid,'chest':1.5}, {**valid,'chest':'99'},
                    {**valid,'chest':0}, {**valid,'chest':100}):
            with self.subTest(bad=bad), self.assertRaises(api.InvalidInput):
                api.RenderRequest(bad)

    def test_canonical_order_immutable_and_asymmetry(self):
        values=dict.fromkeys(SKILLS,1)
        a=api.RenderRequest({**values,'chest':99})
        b=api.RenderRequest(dict(reversed(list({**values,'back':99}.items()))))
        self.assertNotEqual(a.canonical(),b.canonical())
        self.assertEqual(a.canonical(),api.RenderRequest(dict(reversed(list({**values,'chest':99}.items())))).canonical())
        values['chest']=80
        self.assertEqual(self.request().canonical()['levels']['chest'],1)
        with self.assertRaises(TypeError):
            a.levels['chest']=1
        self.assertEqual(api.RenderRequest(dict.fromkeys(SKILLS,99)).canonical()['stages'],dict.fromkeys(SKILLS,20))

    def test_capabilities_all_six_and_unknown_equipment(self):
        self.assertEqual(set(api.capabilities()['poses']),{'standing','restless','seated','unpacked','fire','camped'})
        for pose in ('restless','unpacked','fire','camped'):
            with self.subTest(pose=pose), self.assertRaises(api.UnsupportedCapability):
                self.request(pose=pose)
        with self.assertRaises(api.InvalidInput): self.request(pose='unknown')
        with self.assertRaises(api.UnsupportedCapability): self.request(equipped_item_ids=('new_hat',))
        with self.assertRaises(api.UnsupportedCapability): self.request(finish='realistic')
        self.assertEqual(self.request().canonical()['kit'],{'fixed_linen':True,'equipped_item_ids':[]})
        self.assertEqual(self.request(equipped_item_ids=('ironbound_barbell',)).canonical()['kit']['equipped_item_ids'],['ironbound_barbell'])
        with self.assertRaises(api.InvalidInput): self.request(equipped_item_ids=('ironbound_barbell','ironbound_barbell'))

    def test_dimension_camera_validation(self):
        for kw in ({'height_px':0},{'height_px':4097},{'height_px':True},{'width_px':0},{'width_px':1.2},
                   {'yaw_deg':float('nan')},{'yaw_deg':361},{'yaw_deg':True}):
            with self.subTest(kw=kw),self.assertRaises(api.InvalidInput): self.request(**kw)

    def test_valid_schema_and_hashes(self):
        verified=self.resource().verify()
        self.assertEqual(len(verified.arrays),47)
        self.assertEqual(verified.body_sha256,digest(self.body))
        self.assertEqual(verified.arrays['base'].shape,(6,3))

    def test_empty_unused_genital_mask_matches_retained_schema(self):
        data=arrays(); data['group:genitals'][:]=False
        np.savez_compressed(self.body,**data)
        self.assertFalse(self.resource().verify().arrays['group:genitals'].any())

    def test_missing_wrong_hash_and_no_environment_fallback(self):
        with self.assertRaises(api.InvalidInput): api.BodyResource(self.body,'0'*64,self.fit,digest(self.fit)).verify()
        with self.assertRaises(api.InvalidInput): api.BodyResource(self.body,digest(self.body),self.fit,'0'*64).verify()
        self.body.unlink()
        with self.assertRaises(api.InvalidInput): api.BodyResource(self.body,'0'*64,self.fit,digest(self.fit)).verify()
        from tools.character.pixel import mpfb_body
        with self.assertRaises(RuntimeError): mpfb_body.load()

    def test_fit_schema_missing_unknown_wrong_count_and_nonfinite(self):
        good=json.loads(self.fit.read_text())
        for bad in ({}, {**good,'unknown':[1]}, {**good,'chest':[0]}, {**good,'chest':[0,float('nan')]}, {**good,'chest':[True,0]}):
            self.fit.write_text(json.dumps(bad))
            with self.subTest(bad=bad),self.assertRaises(api.InvalidInput): self.resource().verify()
        self.fit.unlink()
        with self.assertRaises(api.InvalidInput): api.BodyResource(self.body,digest(self.body),self.fit,'0'*64).verify()

    def test_array_schema_rejects_bad_types_shape_bounds_and_rig(self):
        cases=[]
        a=arrays(); del a['target:back']; cases.append(a)
        a=arrays(); a['secret']=np.zeros(1); cases.append(a)
        a=arrays(); a['base']=a['base'].astype(np.float32); cases.append(a)
        a=arrays(); a['base'][0,0]=np.nan; cases.append(a)
        a=arrays(); a['faces'][0,0]=999; cases.append(a)
        a=arrays(); a['weights'][0]=0; cases.append(a)
        a=arrays(); a['weights'][0,0]=-1; cases.append(a)
        a=arrays(); a['parent'][1]=1; cases.append(a)
        a=arrays(); a['parent'][1]=2; a['parent'][2]=1; cases.append(a)
        a=arrays(); a['bones'][1]='root'; cases.append(a)
        a=arrays(); a['bones'][1]='missing'; cases.append(a)
        a=arrays(); a['group:body']=a['group:body'].astype(np.int32); cases.append(a)
        a=arrays(); a['pose:standing'][0,3,3]=0; cases.append(a)
        a=arrays(); a['bone_tail'][1]=a['bone_head'][1]; cases.append(a)
        a=arrays(); a['base']=np.array([object()],dtype=object); cases.append(a)
        for i,bad in enumerate(cases):
            np.savez_compressed(self.body,**bad)
            with self.subTest(case=i),self.assertRaises(api.InvalidInput): self.resource().verify()

    def test_same_path_changed_source_cannot_reuse_verified_arrays(self):
        first=self.resource().verify()
        changed=arrays(); changed['base'][0,0]-=.01
        np.savez_compressed(self.body,**changed)
        with self.assertRaises(api.InvalidInput): api.BodyResource(self.body,first.body_sha256,self.fit,digest(self.fit)).verify()
        second=self.resource().verify()
        self.assertNotEqual(first.body_sha256,second.body_sha256)
        self.assertNotEqual(first.arrays['base'][0,0],second.arrays['base'][0,0])

    def test_context_derived_state_is_scoped_released_and_nested(self):
        from tools.character.pixel import mpfb_body as mb
        one,two=object(),object()
        with mb.use_body(one):
            cached=mb.derived('sample',object)
            self.assertIs(mb.derived('sample',object),cached)
            with mb.use_body(two):
                self.assertIs(mb.load(),two)
                self.assertIsNot(mb.derived('sample',object),cached)
            self.assertIs(mb.load(),one)
            self.assertIs(mb.derived('sample',object),cached)
        with self.assertRaises(RuntimeError): mb.load()
        with self.assertRaises(ValueError):
            with mb.use_body(two): raise ValueError('cancel')
        with self.assertRaises(RuntimeError): mb.load()

    def test_key_covers_all_inputs_including_pipeline_and_environment(self):
        verified=self.resource().verify()
        original=api.cache_identity(self.request(),verified)
        for request in (self.request(height_px=65),self.request(width_px=55),self.request(pose='seated'),
                        self.request(yaw_deg=1),self.request(equipped_item_ids=('ironbound_barbell',)),
                        api.RenderRequest({**dict.fromkeys(SKILLS,1),'calves':99})):
            self.assertNotEqual(original,api.cache_identity(request,verified))
        self.fit.write_text(self.fit.read_text()+' ')
        self.assertNotEqual(original,api.cache_identity(self.request(),self.resource().verify()))
        self.assertNotEqual(original,api.cache_identity(self.request(),verified,pipeline_sha256='0'*64))

    def test_disk_cache_rejects_nonobject_and_false_array_metadata(self):
        request=self.request(height_px=48,width_px=48)
        shape=api._expected_shape(request)
        rgba=np.zeros(shape,dtype=np.uint8)
        directory=self.root/'cache'; key='a'*64
        expected={'cache_key':key,'schema':api.SCHEMA}
        receipt={**expected,'rgba_sha256':hashlib.sha256(rgba.tobytes()).hexdigest(),
                 'shape':list(shape),'dtype':'uint8'}
        api._cache_write(directory,key,rgba,receipt)
        self.assertIsNotNone(api._cache_read(directory,key,expected,request))
        for bad in ([], None, {**receipt,'shape':[1,1,4]}, {**receipt,'dtype':'float64'}):
            (directory/(key+'.json')).write_text(json.dumps(bad))
            with self.subTest(bad=bad):
                self.assertIsNone(api._cache_read(directory,key,expected,request))

    def test_cache_refuses_zip_disguised_as_array(self):
        request=self.request(height_px=48,width_px=48)
        directory=self.root/'cache'; directory.mkdir(); key='b'*64
        expected={'cache_key':key,'schema':api.SCHEMA}
        (directory/(key+'.json')).write_text(json.dumps(expected))
        with (directory/(key+'.npy')).open('wb') as handle:
            np.savez_compressed(handle,values=np.zeros(1))
        self.assertIsNone(api._cache_read(directory,key,expected,request))

    def test_two_bodies_do_not_reuse_anatomy_or_subdivision(self):
        from tools.character.pixel import mpfb_body as mb,mpfb_render as renderer,anatomy
        one=self.resource().verify()
        changed=arrays(); changed['base'][0,0]-=.01
        np.savez_compressed(self.body,**changed)
        two=self.resource().verify()
        with mb.use_body(mb.from_arrays(one.arrays,one.fit)):
            old_map=renderer.body_subdivision()
            old_anatomy=anatomy.base_setup()
            self.assertIs(old_map,renderer.body_subdivision())
        with mb.use_body(mb.from_arrays(two.arrays,two.fit)):
            self.assertIsNot(old_map,renderer.body_subdivision())
            self.assertIsNot(old_anatomy,anatomy.base_setup())
            self.assertEqual(mb.load().base[0,0],changed['base'][0,0])
        self.assertNotEqual(api.cache_identity(self.request(),one),api.cache_identity(self.request(),two))

    def test_changed_loaded_code_requires_interpreter_restart(self):
        from unittest.mock import patch
        with patch.object(api,'_IMPORTED_PIPELINE_DIGEST','0'*64):
            with self.assertRaisesRegex(api.InvalidInput,'restart interpreter'):
                api.render(self.request(),self.resource(),self.root/'cache')
        self.assertFalse((self.root/'cache').exists())

    def test_preimported_stale_dependency_code_requires_restart(self):
        from unittest.mock import patch
        from tools.character.pixel import mpfb_body as mb
        with patch.object(mb,'_LOADED_SOURCE_SHA256','0'*64,create=True):
            with self.assertRaisesRegex(api.InvalidInput,'restart interpreter'):
                api.render(self.request(),self.resource(),self.root/'cache')
        self.assertFalse((self.root/'cache').exists())

    def test_all_ten_channels_have_distinct_canonical_identity(self):
        values=dict.fromkeys(SKILLS,1)
        verified=self.resource().verify()
        keys={api.cache_identity(api.RenderRequest({**values,skill:99}),verified) for skill in SKILLS}
        self.assertEqual(len(keys),10)
        # Requested levels are retained even when two raw levels quantise alike.
        self.assertNotEqual(api.cache_identity(api.RenderRequest({**values,'chest':1}),verified),
                            api.cache_identity(api.RenderRequest({**values,'chest':2}),verified))
        source={**values,'chest':80}; request=api.RenderRequest(source); source['chest']=1
        self.assertEqual(request.levels['chest'],80)

    def test_changed_fit_rebuilds_body_without_retaining_previous_context(self):
        from tools.character.pixel import mpfb_body as mb
        one=self.resource().verify()
        fit=json.loads(self.fit.read_text()); fit['chest'][0]=.01
        self.fit.write_text(json.dumps(fit)); two=self.resource().verify()
        first=mb.from_arrays(one.arrays,one.fit); second=mb.from_arrays(two.arrays,two.fit)
        with mb.use_body(first):
            field=mb.fit_field(mb.load(),'chest')
            marker=mb.derived('old',object)
        with mb.use_body(second):
            self.assertIsNot(mb.derived('old',object),marker)
            self.assertFalse(np.array_equal(field,mb.fit_field(mb.load(),'chest')))
        self.assertNotEqual(api.cache_identity(self.request(),one),api.cache_identity(self.request(),two))

    def test_body_huge_declared_shape_rejected_before_materialisation(self):
        from unittest.mock import patch
        data=replace_member(self.body,'base.npy',declared_npy((10**100,3),'<f8'))
        self.assertLess(len(data),65536)
        with patch.object(api.np,'load',side_effect=AssertionError('NumPy allocation boundary crossed')) as load:
            with self.assertRaises(api.InvalidInput): api._arrays(data)
            load.assert_not_called()

    def test_body_truncated_trailing_object_payloads_rejected_before_load(self):
        from unittest.mock import patch
        for malformed in (declared_npy((6,3),'<f8',b'\0'),
                          declared_npy((1,),'|O',b'\0'*8),
                          declared_npy((1,),'<f8',b'\0'*9)):
            data=replace_member(self.body,'base.npy',malformed)
            with self.subTest(bytes=len(malformed)),patch.object(api.np,'load',side_effect=AssertionError('load must not run')) as load:
                with self.assertRaises(api.InvalidInput): api._arrays(data)
                load.assert_not_called()

    def test_header_versions_and_lengths_refused_before_load(self):
        from unittest.mock import patch
        cases=(declared_npy((1,),'|u1',b'\0',version=(3,0)),
               declared_npy((1,),'|u1',b'\0',version=(1,1)),
               declared_npy((1,),'|u1',b'\0',version=(2,0),declared_header_size=2**32-1),
               declared_npy((1,),'|u1',b'\0',declared_header_size=65535),
               b'\x93NUMPY\x01\x00\x01')
        for malformed in cases:
            data=replace_member(self.body,'base.npy',malformed)
            with self.subTest(header=malformed[:12]),patch.object(api.np,'load',side_effect=AssertionError('load must not run')) as load:
                with self.assertRaises(api.InvalidInput): api._arrays(data)
                load.assert_not_called()

    def test_cache_shape_dtype_and_payload_preflight_before_load(self):
        from unittest.mock import patch
        request=self.request(height_px=48,width_px=48); shape=api._expected_shape(request)
        directory=self.root/'cache'; directory.mkdir(); key='c'*64
        expected={'cache_key':key,'schema':api.SCHEMA}
        (directory/(key+'.json')).write_text(json.dumps({**expected,'shape':list(shape),'dtype':'uint8'}))
        for malformed in (declared_npy((10**100,1,4),'|u1'),
                          declared_npy((1,1,4),'|u1',b'\0'*4),
                          declared_npy(shape,'<f8',b'\0'*(int(np.prod(shape))*8)),
                          declared_npy(shape,'|u1',b'\0'),
                          declared_npy(shape,'|u1',version=(3,0))):
            (directory/(key+'.npy')).write_bytes(malformed)
            with self.subTest(bytes=len(malformed)),patch.object(api.np,'load',side_effect=AssertionError('load must not run')) as load:
                self.assertIsNone(api._cache_read(directory,key,expected,request))
                load.assert_not_called()

    def test_body_npy_versions_one_and_two_remain_supported(self):
        for version in ((1,0),(2,0)):
            out=io.BytesIO()
            with zipfile.ZipFile(out,'w',compression=zipfile.ZIP_DEFLATED) as archive:
                for name,array in arrays().items():
                    member=io.BytesIO();np.lib.format.write_array(member,array,version=version,allow_pickle=False)
                    archive.writestr(name+'.npy',member.getvalue())
            result=api._arrays(out.getvalue())
            np.testing.assert_array_equal(result['base'],arrays()['base'])

    def test_cache_npy_versions_one_and_two_remain_supported(self):
        request=self.request(height_px=48,width_px=48);shape=api._expected_shape(request)
        array=np.zeros(shape,dtype=np.uint8);directory=self.root/'cache';key='d'*64
        expected={'cache_key':key,'schema':api.SCHEMA}
        receipt={**expected,'shape':list(shape),'dtype':'uint8','rgba_sha256':hashlib.sha256(array.tobytes()).hexdigest()}
        api._cache_write(directory,key,array,receipt)
        for version in ((1,0),(2,0)):
            with (directory/(key+'.npy')).open('wb') as handle:
                np.lib.format.write_array(handle,array,version=version,allow_pickle=False)
            cached=api._cache_read(directory,key,expected,request)
            self.assertIsNotNone(cached)
            np.testing.assert_array_equal(cached[0],array)

    def test_archive_refuses_duplicate_members(self):
        import zipfile
        with zipfile.ZipFile(self.body,'a') as z:
            z.writestr('unexpected.txt',b'ignored?')
        with self.assertRaises(api.InvalidInput): self.resource().verify()


@unittest.skipUnless(os.environ.get('PIXEL_TEST_BODY'), 'explicit retained NPZ required for array qualification')
class RetainedBodyTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(api,'authoring API must exist')
        self.tmp=tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.resource=api.BodyResource(Path(os.environ['PIXEL_TEST_BODY']),os.environ['PIXEL_TEST_BODY_SHA256'],HERE/'fit99.json',digest(HERE/'fit99.json'))

    def test_original_equipped_baselines_unchanged(self):
        rows=json.loads(Path(os.environ.get('PIXEL_TEST_BASELINE',HERE/'tests/retained-baseline.json')).read_text())['samples']
        for row in rows:
            result=api.render(api.RenderRequest(row['levels'],pose=row['pose'],height_px=row['height'],width_px=row['width'],equipped_item_ids=('ironbound_barbell',)),self.resource)
            with self.subTest(name=row['name']):
                self.assertEqual(hashlib.sha256(result.rgba.tobytes()).hexdigest(),row['sha256'])
                self.assertEqual(list(result.rgba.shape),row['shape'])
                self.assertEqual(result.receipt['rgba_sha256'],row['sha256'])

    def test_cache_hit_corruption_and_equipment_real_array(self):
        request=api.RenderRequest(dict.fromkeys(SKILLS,1),height_px=48,width_px=48)
        first=api.render(request,self.resource,Path(self.tmp.name))
        second=api.render(request,self.resource,Path(self.tmp.name))
        self.assertFalse(first.cache_hit); self.assertTrue(second.cache_hit)
        np.testing.assert_array_equal(first.rgba,second.rgba)
        equipped=api.render(api.RenderRequest(dict.fromkeys(SKILLS,1),height_px=48,width_px=48,equipped_item_ids=('ironbound_barbell',)),self.resource)
        self.assertNotEqual(first.receipt['rgba_sha256'],equipped.receipt['rgba_sha256'])
        # The kit switch only removes the existing barbell; linen/body remain.
        from tools.character.pixel import mpfb_render as r,mpfb_body as mb
        verified=self.resource.verify()
        with mb.use_body(mb.from_arrays(verified.arrays,verified.fit)):
            unarmed=r.build_scene(dict(request.levels),'standing',include_barbell=False)
            armed=r.build_scene(dict(request.levels),'standing',include_barbell=True)
            self.assertLess(len(unarmed[1]),len(armed[1]))
            np.testing.assert_array_equal(unarmed[0],armed[0][:len(unarmed[0])])
        cache=Path(self.tmp.name)/first.receipt['cache_key']
        cache.with_suffix('.npy').write_bytes(b'broken')
        repaired=api.render(request,self.resource,Path(self.tmp.name))
        self.assertFalse(repaired.cache_hit)
        np.testing.assert_array_equal(first.rgba,repaired.rgba)
        receipt=json.loads(cache.with_suffix('.json').read_text()); receipt['rgba_sha256']='0'*64
        cache.with_suffix('.json').write_text(json.dumps(receipt))
        self.assertFalse(api.render(request,self.resource,Path(self.tmp.name)).cache_hit)


if __name__ == '__main__': unittest.main()
