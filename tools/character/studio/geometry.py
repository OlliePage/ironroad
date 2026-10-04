"""Editable look-development body; preserves independent twenty-stage controls.

The original proof remains untouched. These are art-authoring controls, not a
replacement for Ironroad's production mesh/rig schema.
"""
from functools import lru_cache
from pathlib import Path
import sys
import os
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
SOURCE = ROOT / 'design/authoring/2026-10-04-traveller-studio/source_body.npz'
os.environ['TRAVELLER_MPFB_NPZ'] = str(SOURCE)
sys.path.insert(0, str(HERE.parent / 'pixel'))
import mpfb_body as mb
import levels


class Traveller:
    skills = mb.SKILLS
    stage_levels = tuple(next(n for n in range(1, 100) if levels.stage(n) == s) for s in range(1, 21))

    def __init__(self):
        self.body = mb.load(SOURCE)
        self.faces = mb.body_faces(self.body)
        self.original = mb.morph(self.body, {})
        self.base = self.original.copy()
        p = self.base
        # Restore adult proportions and reduce the proof's protruding ears.
        head = mb.smoothstep(0.70, 0.80, p[:, 2])
        p[:, 0] *= 1.0 - 0.08 * head
        p[:, 1] = p[:, 1] + 0.035 * head * (p[:, 1] + 0.04)
        ear = self.body.groups['ears']
        p[ear, 0] *= 0.88
        # A weedy waist still contains a rib cage and pelvis: avoid the wasp waist.
        waist = np.exp(-((p[:, 2] - 0.30) / 0.15)**4)
        waist *= self.body.membership[:, [0, 1]].sum(1)
        p[:, 0] *= 1.0 + 0.12 * waist
        # Carry a continuous flank into the pelvis instead of the proof's
        # pinched abdomen. This is identity/frame, not a trained muscle.
        p[:, 0] *= 1.0 + 0.12 * waist
        torso=self.body.membership[:, :2].sum(1)
        rib=np.exp(-((p[:,2]-.435)/.13)**4)*torso
        p[:,0]*=1-.12*rib
        p[:,1]*=1-.22*rib
        # Join the external oblique to the iliac crest continuously. The source
        # target has a local hollow here; merely widening the whole waist keeps
        # that hollow and exaggerates the crest below it.
        arm_indices=[i for i,n in enumerate(self.body.bones) if n.startswith(('upperarm','lowerarm','wrist','finger','metacarpal'))]
        trunk=1-np.clip(self.body.weights[:,arm_indices].sum(1),0,1)
        flank=.23*np.exp(-((p[:,2]-.31)/.072)**2)-.07*np.exp(-((p[:,2]-.20)/.055)**2)
        p[:,0]*=1+flank*trunk
        lips=self.body.groups['lips']
        mz=p[lips,2].mean()
        p[lips,2]=mz+.65*(p[lips,2]-mz)
        p[lips,1]+=.002
        x,y,z=p.T
        # A restrained brow ridge, with the inner ends lowered towards the
        # approved traveller's steady expression rather than raised arches.
        brow=np.exp(-((np.abs(x)-.027)/.032)**4-((z-.874)/.016)**4)*mb.smoothstep(-.08,-.12,y)
        p[:,1]-=.003*brow
        p[:,2]-=.0015*brow*(1-mb.smoothstep(.015,.045,np.abs(x)))

    @lru_cache(maxsize=256)
    def delta(self, skill, stage):
        level = self.stage_levels[stage-1]
        raw = mb.morph(self.body, {skill: level}) - self.original
        # Relax the mathematical dome seams without changing another muscle.
        soft = mb.smooth_field(raw, self.faces, 6)
        out = 0.28 * raw + 0.72 * soft
        if skill in ('chest', 'back'):
            # Retain width and progression, reduce the inflated front-to-back
            # macro contribution that made the early stages barrel-chested.
            out[:, 1] *= 0.78
            x,y,z=self.base.T
            front=mb.smoothstep(-.025,-.09,y)
            abs_shape=np.zeros(len(x))
            for zz in (.255,.312,.370,.426):
                abs_shape+=np.exp(-((np.abs(x)-.043)/.031)**4-((z-zz)/.024)**4)
            amount=(stage-1)/19
            out[:,1]-=.008*amount*front*abs_shape
        support = self.body.membership[:, self.skills.index(skill)] > 0
        out[~support] = 0.0
        out[self.body.base[:, 2] > 0.74] = 0.0
        return out

    def coordinates(self, values):
        unknown = set(values) - set(self.skills)
        if unknown:
            raise ValueError(f'Unknown muscles: {sorted(unknown)}')
        out = self.base.copy()
        for skill in self.skills:
            s = levels.stage(values.get(skill, 1))
            if s > 1:
                out += self.delta(skill, s)
        return out

    def matrices(self, values, pose='standing'):
        mats = mb.pose_matrices(self.body, pose, values).copy()
        # One adult-proportioned head in both finishes. The proof enlarged it
        # 36%; this figure keeps a restrained 6% allowance for small screens.
        mats = mb.scale_chain(self.body, mats, 'head', 1.06 / 1.36)
        if pose=='standing':
            w=mb.skill_weights(values)
            size=(w['back']+w['shoulders']+.5*(w['biceps']+w['triceps']))/3
            correction=8*(1-size)
            for side,sign in (('L',1),('R',-1)):
                mats=mb.rotate_chain(self.body,mats,f'clavicle.{side}',(0,1,0),-sign*correction)
                mats=mb.rotate_chain(self.body,mats,f'upperarm01.{side}',(0,1,0),sign*correction)
        for side in ('L', 'R'):
            w = levels.weight(values.get('forearms', 1))
            mats = mb.scale_chain(self.body, mats, f'wrist.{side}', 1.07 / (1.22 * (1.0 + 0.35*w)))
            w = levels.weight(values.get('calves', 1))
            mats = mb.scale_chain(self.body, mats, f'foot.{side}', 1.03 / (1.12 * (1.0 + 0.12*w)))
        return mats

    def posed(self, values, pose='standing'):
        rest = self.coordinates(values)
        mats = self.matrices(values, pose)
        h = np.c_[rest, np.ones(len(rest))]
        return np.einsum('vb,bij,vj->vi', self.body.weights, mats, h)[:, :3]
