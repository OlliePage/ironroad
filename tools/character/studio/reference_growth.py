"""Independent anatomical growth attached to the reference-led body itself."""
from functools import lru_cache
from pathlib import Path
import numpy as np
from geometry import Traveller, levels, mb, SOURCE
from reference_geometry import refine
from raster import vertex_normals


class ReferenceTraveller:
    skills = Traveller.skills
    stage_levels = Traveller.stage_levels

    def __init__(self, path):
        self.data = dict(np.load(Path(path)))
        if 'pose_linear' not in self.data:
            raise ValueError('Reference base needs its retained pose-linear mapping; rerun reference_base.py.')
        self.source_body = mb.load(SOURCE)
        if not np.array_equal(self.data['faces'], self.source_body.faces):
            raise ValueError('Source topology differs; vertex-wise anatomical transfer is unsafe.')
        self.raw = self.data['coords']
        self.base = refine(self.raw, self.data)
        self.visible = self.data['group:body'] & ~self.data['group:genitals']
        self.support = self.source_body.membership[:,:len(self.skills)]
        self.identity = (self.raw[:,2] > 1.515) | (self.raw[:,2] < .085)
        for name in ('ears','helper-l-eye','helper-r-eye'):
            self.identity |= self.data['group:'+name]
        hand_ids=[i for i,b in enumerate(self.data['bone_names'])
                  if str(b).startswith(('wrist','finger','metacarpal'))]
        hand=self.data['skin_weights'][:,hand_ids].sum(1)
        self.identity |= hand>.999
        self.hand_fade=1-mb.smoothstep(.05,.95,hand)
        faces=self.data['faces'][self.visible[self.data['faces']].all(1)]
        self.rest_normals=vertex_normals(self.data['rest_coords'],faces)
        # Macro targets also translate joints as proportions change. Training
        # grows tissue around the existing skeleton; it must not raise a chest
        # shelf or slide the pelvis simply because the macro moved a landmark.
        self.growth_fields={}
        for skill in self.skills:
            target=self.data['growth:target:'+mb.SKILL_TARGET[skill]]
            raw=self.data['growth:bulk']+.50*target
            radius=np.maximum(np.einsum('vi,vi->v',raw,self.rest_normals),0)
            radius=mb.smooth_field(radius[:,None],faces,12)[:,0]
            if skill=='forearms':
                radius*=mb.smoothstep(.80,1.06,self.raw[:,2])
            self.growth_fields[skill]=self.rest_normals*(radius*self.hand_fade)[:,None]

    @lru_cache(maxsize=256)
    def delta(self, skill, stage):
        if skill not in self.skills or not 1 <= stage <= 20:
            raise ValueError((skill,stage))
        if stage == 1:
            return np.zeros_like(self.base)
        w=(stage-1)/19
        amount=.8*w+3.2*w**1.45
        anatomical=self.growth_fields[skill]*amount
        anatomical*=self.support[:,self.skills.index(skill),None]
        posed = np.einsum('vij,vj->vi', self.data['pose_linear'], anatomical)
        delta = refine(self.raw+posed, self.data)-self.base
        delta[self.support[:,self.skills.index(skill)] == 0] = 0
        delta[self.identity] = 0
        return delta

    def coordinates(self, values):
        unknown = set(values)-set(self.skills)
        if unknown:
            raise ValueError(f'Unknown muscles: {sorted(unknown)}')
        out = self.base.copy()
        for skill in self.skills:
            stage = levels.stage(values.get(skill,1))
            if stage > 1:
                out += self.delta(skill,stage)
        return out
