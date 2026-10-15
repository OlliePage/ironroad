"""Source-only pixel authoring interface; no artwork approval or runtime adoption.

Run as a module. Body/fit inputs and their SHA256 declarations are mandatory.
Only NumPy and the standard library are used; no Blender/Pillow discovery.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import io
import json
import math
from pathlib import Path
import platform
import re
import sys
import tempfile
from types import MappingProxyType
from typing import Mapping
import zipfile

import numpy as np

from . import levels as levelmap
from . import mpfb_body as mb
from . import mpfb_render as renderer

SCHEMA = 'ironroad.pixel-authoring.v1'
POSES = ('standing', 'restless', 'seated', 'unpacked', 'fire', 'camped')
SUPPORTED_POSES = ('standing', 'seated')
BARBELL = 'ironbound_barbell'  # EquipmentCatalog.ironboundBarbell.id.rawValue
FINISH = 'pixel-v1'
MAX_DIMENSION = 1024
MAX_ARCHIVE_BYTES = 64 * 1024 * 1024
MAX_UNPACKED_BYTES = 128 * 1024 * 1024
MAX_NPY_HEADER_BYTES = 4096
SUPPORTED_NPY_VERSIONS = ((1, 0), (2, 0))
MAX_CACHE_BYTES = 128 * 1024 * 1024  # explicit failure at capacity, never deletes other runs
PIPELINE_FILES = ('levels.py', 'mpfb_body.py', 'anatomy.py', 'raster.py', 'relief.py',
                  'subdiv.py', 'mpfb_render.py', 'render_request.py')
FIT_LENGTHS = {'shoulders': 3, 'triceps': 4, 'forearms': 3, 'back': 4, 'chest': 2, 'glutes': 2}
TARGETS = ('chest', 'back', 'shoulders', 'upperarm', 'forearms', 'upperleg', 'glutes', 'calves')
GROUPS = ('body', 'helper-l-eye', 'helper-r-eye', 'lips', 'ears', 'scalp', 'nipple', 'fingernails', 'toenails', 'genitals')
REQUIRED_BONES = {'root', 'spine01', 'spine02', 'spine03', 'spine04', 'spine05', 'neck01', 'head'} | {
    f'{part}.{side}' for side in ('L', 'R') for part in (
        'pelvis', 'upperleg01', 'upperleg02', 'lowerleg01', 'lowerleg02', 'foot', 'clavicle',
        'shoulder01', 'upperarm01', 'upperarm02', 'lowerarm01', 'lowerarm02', 'wrist')}


class InvalidInput(ValueError):
    """Malformed, undeclared, changed or unsupported input schema."""


class UnsupportedCapability(InvalidInput):
    """Known feature without an implemented authoring result; never substitutes."""


def capabilities():
    return dict(schema=SCHEMA, poses={p: p in SUPPORTED_POSES for p in POSES},
                equipped_item_ids=[BARBELL], fixed_linen=True, finishes=[FINISH],
                output='uint8 RGBA NumPy array', max_dimension=MAX_DIMENSION,
                png=False, blender_export=False, external_light=False,
                runtime_adoption=False)


def _json(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False)


def _sha(data):
    return hashlib.sha256(data).hexdigest()


@dataclass(frozen=True)
class RenderRequest:
    levels: Mapping[str, int]
    equipped_item_ids: tuple[str, ...] = ()
    pose: str = 'standing'
    height_px: int = 150
    width_px: int | None = None
    yaw_deg: float = 0.0
    finish: str = FINISH

    def __post_init__(self):
        if not isinstance(self.levels, Mapping) or set(self.levels) != set(mb.SKILLS):
            raise InvalidInput('complete account request requires exactly ten muscle skills')
        if any(type(v) is not int or not 1 <= v <= 99 for v in self.levels.values()):
            raise InvalidInput('levels must be integers in 1...99 (no booleans/coercion)')
        object.__setattr__(self, 'levels', MappingProxyType({s: self.levels[s] for s in mb.SKILLS}))
        if not isinstance(self.pose, str) or self.pose not in POSES:
            raise InvalidInput('unknown camp pose')
        if self.pose not in SUPPORTED_POSES:
            raise UnsupportedCapability(f'pose {self.pose!r} has no exported matrices/renderer')
        if not isinstance(self.equipped_item_ids, (tuple, list)) or any(type(s) is not str for s in self.equipped_item_ids):
            raise InvalidInput('equipped_item_ids must be an explicit item ID array')
        if len(set(self.equipped_item_ids)) != len(self.equipped_item_ids):
            raise InvalidInput('duplicate equipped item')
        if set(self.equipped_item_ids) - {BARBELL}:
            raise UnsupportedCapability('only equipped ironbound_barbell is implemented')
        object.__setattr__(self, 'equipped_item_ids', tuple(sorted(self.equipped_item_ids)))
        if self.finish != FINISH:
            raise UnsupportedCapability('only existing pixel-v1 finish is implemented')
        for name, value in (('height_px', self.height_px), ('width_px', self.width_px)):
            if name == 'width_px' and value is None:
                continue
            if type(value) is not int or not 1 <= value <= MAX_DIMENSION:
                raise InvalidInput(f'{name} must be integer 1...{MAX_DIMENSION}')
        if type(self.yaw_deg) not in (int, float) or not math.isfinite(self.yaw_deg) or not -360 <= self.yaw_deg <= 360:
            raise InvalidInput('yaw_deg must be finite in -360...360')
        object.__setattr__(self, 'yaw_deg', float(self.yaw_deg) + 0.0)

    def canonical(self):
        return dict(levels=dict(self.levels), stages={s: levelmap.stage(v) for s, v in self.levels.items()},
                    kit=dict(fixed_linen=True, equipped_item_ids=list(self.equipped_item_ids)),
                    pose=self.pose, height_px=self.height_px, width_px=self.width_px,
                    yaw_deg=self.yaw_deg, finish=self.finish)


def _read_declared(path, expected, limit):
    if type(expected) is not str or not re.fullmatch('[0-9a-f]{64}', expected):
        raise InvalidInput('declare a lowercase SHA256 for every resource')
    try:
        path = Path(path)
        if not path.is_file() or path.stat().st_size > limit:
            raise InvalidInput(f'resource missing or exceeds {limit} bytes: {path}')
        with path.open('rb') as handle:
            data = handle.read(limit + 1)
        if len(data) > limit or _sha(data) != expected:
            raise InvalidInput(f'resource SHA256 mismatch or oversized: {path}')
        return data
    except (OSError, TypeError) as error:
        raise InvalidInput(f'cannot read declared resource: {path}') from error


def _fit(data):
    try:
        value = json.loads(data, object_pairs_hook=_unique_object)
    except (ValueError, UnicodeError) as error:
        raise InvalidInput('invalid fit JSON') from error
    if not isinstance(value, dict) or set(value) != set(FIT_LENGTHS):
        raise InvalidInput('fit must declare the six existing fitted skills exactly')
    for skill, count in FIT_LENGTHS.items():
        row = value[skill]
        if not isinstance(row, list) or len(row) != count or any(type(v) not in (int, float) or not math.isfinite(v) for v in row):
            raise InvalidInput(f'invalid fit coefficients for {skill}')
    return value


def _unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise InvalidInput(f'duplicate JSON key: {key}')
        result[key] = value
    return result


def _preflight_npy(stream, member_bytes, *, expected_shape=None, expected_dtype=None):
    """Bound the NPY declaration before NumPy can materialise an array.

    Support only NPY 1.0/2.0 (Latin-1 header dictionaries). The length prefix
    is checked before reading/parsing its header, including 2.0's uint32.
    No allocation is based on an unchecked shape or dtype. NPZ members must
    contain exactly one plain, non-object NPY payload with no trailing bytes.
    """
    magic = stream.read(8)
    if len(magic) != 8 or magic[:6] != b'\x93NUMPY':
        raise InvalidInput('invalid or truncated NPY magic')
    version = tuple(magic[6:])
    if version not in SUPPORTED_NPY_VERSIONS:
        raise InvalidInput('only NPY versions 1.0 and 2.0 are supported')
    length_bytes = 2 if version == (1, 0) else 4
    length = stream.read(length_bytes)
    if len(length) != length_bytes:
        raise InvalidInput('truncated NPY header length')
    header_bytes = int.from_bytes(length, 'little')
    prefix_bytes = 8 + length_bytes
    if not 1 <= header_bytes <= MAX_NPY_HEADER_BYTES or prefix_bytes + header_bytes > member_bytes:
        raise InvalidInput('NPY header exceeds bounded member/header length')
    header = stream.read(header_bytes)
    if len(header) != header_bytes:
        raise InvalidInput('truncated NPY header')
    # Public parsers see at most 4100 bytes here. In particular, never pass
    # an unchecked uint32 length to a NumPy header reader or np.load.
    reader = (np.lib.format.read_array_header_1_0 if version == (1, 0)
              else np.lib.format.read_array_header_2_0)
    try:
        shape, fortran, dtype = reader(io.BytesIO(length + header), max_header_size=MAX_NPY_HEADER_BYTES)
    except (ValueError, TypeError, EOFError) as error:
        raise InvalidInput('invalid NPY header dictionary/dtype') from error
    if (not 1 <= len(shape) <= 3 or any(type(n) is not int or n <= 0 for n in shape)
            or type(fortran) is not bool or dtype.hasobject or dtype.fields is not None
            or dtype.subdtype is not None or dtype.kind not in 'biufU' or dtype.itemsize <= 0):
        raise InvalidInput('NPY requires a positive 1D...3D plain non-object array')
    # Python integer arithmetic does not overflow on adversarial shape sizes.
    payload_bytes = math.prod(shape) * dtype.itemsize
    if (payload_bytes > MAX_UNPACKED_BYTES
            or payload_bytes != member_bytes - prefix_bytes - header_bytes):
        raise InvalidInput('NPY declared payload does not match bounded member bytes')
    if expected_shape is not None and shape != expected_shape:
        raise InvalidInput('cached NPY declared shape differs from requested RGBA shape')
    if expected_dtype is not None and dtype != np.dtype(expected_dtype):
        raise InvalidInput('cached NPY declared dtype differs from uint8 RGBA')


def _arrays(data):
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            names = archive.namelist()
            if len(names) != len(set(names)) or any(not n.endswith('.npy') or '/' in n or '\\' in n for n in names):
                raise InvalidInput('NPZ must have unique flat NPY members only')
            members = archive.infolist()
            if sum(info.file_size for info in members) > MAX_UNPACKED_BYTES:
                raise InvalidInput('NPZ expands beyond declared schema limit')
            for member in members:
                with archive.open(member) as stream:
                    _preflight_npy(stream, member.file_size)
        with np.load(io.BytesIO(data), allow_pickle=False) as archive:
            out = {key: archive[key] for key in archive.files}
        _validate_arrays(out)
        return out
    except (ValueError, OSError, EOFError, zipfile.BadZipFile, KeyError) as error:
        raise InvalidInput(f'invalid body NPZ: {error}') from error


def _validate_arrays(d):
    """Schema v1: typed mesh, 24 targets, ten masks, rig and two actual poses.

    Variable vertex/bone counts permit small tests; all cross-array shapes,
    required rig names, index bounds, nonempty landmark groups and finite
    numeric values are checked before any body construction or cache lookup.
    """
    fixed = {'base','bulk','bulk_heavy','faces','bones','weights','bone_head','bone_tail','parent','rig_offset','check:standing'}
    keys = fixed | {'target:'+t+s for t in TARGETS for s in ('','_decr','_size')} | {'group:'+g for g in GROUPS} | {'pose:'+p for p in SUPPORTED_POSES}
    if set(d) != keys:
        raise InvalidInput('body array names do not match schema v1')
    base, faces, bones = d['base'], d['faces'], d['bones']
    if base.ndim != 2 or base.shape[1] != 3 or not 3 <= len(base) <= 100000:
        raise InvalidInput('base must be V by 3, V in 3...100000')
    if bones.ndim != 1 or not 1 <= len(bones) <= 1024 or bones.dtype.kind != 'U':
        raise InvalidInput('bones must be a Unicode name vector')
    names = bones.tolist()
    if len(set(names)) != len(names) or not REQUIRED_BONES <= set(names) or any(not n for n in names):
        raise InvalidInput('rig has duplicate/empty/missing required bone names')
    v, b = len(base), len(bones)
    schema = {k: ((v,3), np.dtype('float64')) for k in ('base','bulk','bulk_heavy','check:standing')}
    schema.update({k: ((v,3), np.dtype('float64')) for k in d if k.startswith('target:')})
    schema.update({k: ((v,), np.dtype('bool')) for k in d if k.startswith('group:')})
    schema.update({k: ((b,4,4), np.dtype('float64')) for k in d if k.startswith('pose:')})
    schema.update(weights=((v,b),np.dtype('float32')), bone_head=((b,3),np.dtype('float64')),
                  bone_tail=((b,3),np.dtype('float64')), parent=((b,),np.dtype('int64')), rig_offset=((3,),np.dtype('float32')))
    for key, (shape, dtype) in schema.items():
        array = d[key]
        if array.shape != shape or array.dtype != dtype:
            raise InvalidInput(f'{key}: expected {shape} {dtype}')
        if dtype.kind == 'f' and not np.isfinite(array).all():
            raise InvalidInput(f'{key}: nonfinite values')
    if faces.ndim != 2 or faces.shape[1] != 3 or not 1 <= len(faces) <= 200000 or faces.dtype != np.dtype('int32') or faces.min() < 0 or faces.max() >= v:
        raise InvalidInput('faces must be bounded int32 triangles')
    if any(len(set(row)) != 3 for row in faces.tolist()):
        raise InvalidInput('face repeats a vertex')
    # Only groups used as landmarks/geometry must contain vertices. The retained
    # modesty-covered body intentionally has an empty genitals mask.
    for group in ('body', 'helper-l-eye', 'helper-r-eye', 'lips'):
        if not d['group:'+group].any():
            raise InvalidInput(f'empty required group: {group}')
    if not d['group:body'][faces].all(1).any():
        raise InvalidInput('no body faces')
    if (d['weights'] < 0).any() or (d['weights'].sum(1) <= 0).any():
        raise InvalidInput('weights must be nonnegative with positive vertex sums')
    parent = d['parent']
    if (parent < -1).any() or (parent >= b).any() or not (parent == -1).any():
        raise InvalidInput('parent indices out of bounds/no root')
    for start in range(b):
        seen = set()
        while start != -1:
            if start in seen:
                raise InvalidInput('cyclic bone parents')
            seen.add(start); start = int(parent[start])
    for pose in SUPPORTED_POSES:
        if not np.allclose(d['pose:'+pose][:,3,:], [0,0,0,1], rtol=0, atol=1e-12):
            raise InvalidInput('pose matrices must be affine')
    if (np.linalg.norm(d['bone_tail'] - d['bone_head'], axis=1) <= 1e-12).any():
        raise InvalidInput('zero-length bone axis')
    if not np.any(d['target:glutes']):
        raise InvalidInput('glute partition target cannot be zero')


@dataclass(frozen=True)
class VerifiedInputs:
    arrays: dict
    fit: dict
    body_sha256: str
    fit_sha256: str


@dataclass(frozen=True)
class BodyResource:
    body_path: Path
    body_sha256: str
    fit_path: Path
    fit_sha256: str

    def verify(self):
        # Hash and validate fresh bytes every invocation, including disk-cache hits.
        # Arrays are loaded from those exact verified bytes (no path reopen race).
        body = _read_declared(self.body_path, self.body_sha256, MAX_ARCHIVE_BYTES)
        fit = _fit(_read_declared(self.fit_path, self.fit_sha256, 65536))
        return VerifiedInputs(_arrays(body), fit, self.body_sha256, self.fit_sha256)


def pipeline_sources():
    here = Path(__file__).resolve().parent
    return {name: _sha((here/name).read_bytes()) for name in PIPELINE_FILES}


def pipeline_digest():
    return _sha(_json(pipeline_sources()).encode())


_IMPORTED_PIPELINE_DIGEST = pipeline_digest()


def _environment():
    return dict(python=platform.python_version(), implementation=platform.python_implementation(),
                numpy=np.__version__, system=platform.system(), machine=platform.machine())


def cache_identity(request, inputs, *, pipeline_sha256=None):
    manifest = dict(schema=SCHEMA, request=request.canonical(), body_sha256=inputs.body_sha256,
                    fit_sha256=inputs.fit_sha256, pipeline_sha256=pipeline_sha256 or pipeline_digest(),
                    environment=_environment())
    return _sha(_json(manifest).encode())


@dataclass(frozen=True)
class RenderResult:
    rgba: np.ndarray
    receipt: dict
    cache_hit: bool


def _expected_shape(request):
    _, _, width, height = renderer.raster_frame(request.height_px, request.width_px, request.pose)
    return (height//renderer.SUPERSAMPLE, width//renderer.SUPERSAMPLE, 4)


def _cache_read(directory, key, expected, request):
    try:
        receipt_path, array_path = directory/(key+'.json'), directory/(key+'.npy')
        if directory.is_symlink() or receipt_path.is_symlink() or array_path.is_symlink():
            return None
        with receipt_path.open('rb') as handle:
            raw_receipt = handle.read(1024*1024+1)
        if len(raw_receipt) > 1024*1024:
            return None
        receipt = json.loads(raw_receipt, object_pairs_hook=_unique_object)
        if not isinstance(receipt, dict) or any(receipt.get(k) != v for k,v in expected.items()):
            return None
        limit = MAX_DIMENSION * (MAX_DIMENSION+64) * 4 + 65536
        with array_path.open('rb') as handle:
            raw_array = handle.read(limit+1)
        if len(raw_array) > limit:
            return None
        _preflight_npy(io.BytesIO(raw_array), len(raw_array),
                       expected_shape=_expected_shape(request), expected_dtype=np.uint8)
        array = np.load(io.BytesIO(raw_array), allow_pickle=False)
        if not isinstance(array, np.ndarray):
            array.close()
            return None
        if (array.dtype != np.uint8 or array.shape != _expected_shape(request)
                or receipt.get('shape') != list(array.shape) or receipt.get('dtype') != str(array.dtype)
                or _sha(array.tobytes()) != receipt.get('rgba_sha256')):
            return None
        return array, receipt
    except (OSError, ValueError, EOFError, TypeError, zipfile.BadZipFile):
        return None


def _cache_write(directory, key, array, receipt):
    directory.mkdir(parents=True, exist_ok=True)
    if directory.is_symlink() or any(p.is_symlink() for p in directory.iterdir()):
        raise InvalidInput('cache must be a dedicated directory without symlinks')
    size = sum(p.stat().st_size for p in directory.iterdir() if p.is_file())
    if size + array.nbytes + len(_json(receipt)) + 4096 > MAX_CACHE_BYTES:
        raise InvalidInput('dedicated cache capacity reached; choose another scoped cache')
    for suffix, write in (('.npy', lambda f: np.save(f,array,allow_pickle=False)),
                          ('.json', lambda f: f.write((_json(receipt)+'\n').encode()))):
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(dir=directory,delete=False) as handle:
                temporary = Path(handle.name); write(handle)
            temporary.replace(directory/(key+suffix))
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)


def render(request: RenderRequest, resource: BodyResource, cache_dir: Path | None = None):
    if not isinstance(request, RenderRequest) or not isinstance(resource, BodyResource):
        raise InvalidInput('render requires explicit RenderRequest and BodyResource')
    current = pipeline_digest()
    stale_dependencies = any(
        getattr(sys.modules.get(__package__ + '.' + Path(name).stem), '_LOADED_SOURCE_SHA256', None) != value
        for name, value in pipeline_sources().items() if name != 'render_request.py')
    if current != _IMPORTED_PIPELINE_DIGEST or stale_dependencies:
        # A digest change cannot reload already-imported Python numerical code.
        # Refuse both disk and process caches until a fresh interpreter loads it.
        raise InvalidInput('pipeline source changed since import; restart interpreter')
    verified = resource.verify()
    key = cache_identity(request, verified, pipeline_sha256=current)
    expected = dict(schema=SCHEMA, cache_key=key, request=request.canonical(),
                    body_sha256=verified.body_sha256, fit_sha256=verified.fit_sha256,
                    pipeline_sha256=current, pipeline_sources=pipeline_sources(), environment=_environment())
    if cache_dir is not None:
        cached = _cache_read(Path(cache_dir),key,expected,request)
        if cached is not None:
            return RenderResult(cached[0],cached[1],True)
    # All body construction and derived anatomy/subdivision live in this context.
    # No loaded body/fit/default-path/process lru survives into the next request.
    with mb.use_body(mb.from_arrays(verified.arrays,verified.fit)):
        rgba = renderer.render(dict(request.levels), request.height_px,request.width_px,
                               request.pose,request.yaw_deg,include_barbell=BARBELL in request.equipped_item_ids)
    if rgba.dtype != np.uint8 or rgba.shape != _expected_shape(request):
        raise RuntimeError('renderer result violated declared array contract')
    receipt = dict(expected, rgba_sha256=_sha(rgba.tobytes()), shape=list(rgba.shape), dtype=str(rgba.dtype))
    if cache_dir is not None:
        _cache_write(Path(cache_dir),key,rgba,receipt)
    return RenderResult(rgba,receipt,False)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--capabilities',action='store_true')
    parser.add_argument('--request',type=Path)
    parser.add_argument('--body',type=Path)
    parser.add_argument('--body-sha256')
    parser.add_argument('--fit',type=Path)
    parser.add_argument('--fit-sha256')
    parser.add_argument('--cache',type=Path)
    args = parser.parse_args(argv)
    if args.capabilities:
        print(_json(capabilities())); return 0
    if any(v is None for v in (args.request,args.body,args.body_sha256,args.fit,args.fit_sha256,args.cache)):
        parser.error('request/body/body-sha256/fit/fit-sha256/cache are explicit required inputs')
    try:
        values = json.loads(args.request.read_text(),object_pairs_hook=_unique_object)
        if not isinstance(values,dict):
            raise InvalidInput('request must be a JSON object')
        result = render(RenderRequest(**values),BodyResource(args.body,args.body_sha256,args.fit,args.fit_sha256),args.cache)
        print(_json(dict(result.receipt,cache_hit=result.cache_hit)))
        return 0
    except (OSError,ValueError,TypeError) as error:
        print(_json(dict(error=type(error).__name__,detail=str(error))),file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
