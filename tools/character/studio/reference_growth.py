"""Independent anatomical growth attached to the reference-led body itself."""
from functools import lru_cache
from pathlib import Path
import numpy as np
from geometry import Traveller, levels, mb, SOURCE
from reference_geometry import refine
from reference_leg_growth import shape_leg_growth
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
        self.body_faces = faces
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
        delta = self._shape_growth(skill, delta, w)
        delta = shape_leg_growth(self.base, delta, skill, w)
        # Calibrate the visible tissue range against the developed reference.
        # The earlier fourfold macro expansion made even smooth fields read
        # as inflated blocks. Keep every independent stage, with less volume.
        delta *= .65
        if skill in ('shoulders', 'biceps', 'triceps', 'chest', 'back'):
            x, _, z = self.base.T
            transition = mb.smoothstep(.10, .16, abs(x))
            transition *= mb.smoothstep(1.28, 1.35, z)*(1-mb.smoothstep(1.47, 1.53, z))
            # A local smoothing pass is linear in the deltas, so the ten
            # regional shapes still add independently in mixed builds.
            rounded = mb.smooth_field(delta, self.body_faces, 6)
            delta += .65*transition[:, None]*(rounded-delta)
        delta[self.support[:,self.skills.index(skill)] == 0] = 0
        delta[self.identity] = 0
        return delta

    def _shape_growth(self, skill, delta, progress):
        """Sculpt growth in the reference's fixed standing anatomical frame.

        MPFB's radial fields remain the source. Corrections reshape their
        direction and taper at anatomical endpoints; they never introduce
        growth outside a skill's existing support. Depth/width compression is
        concentrated late in progression so intermediate stages retain mass.
        """
        out = delta.copy()
        x, y, z = self.base.T
        late = float(mb.smoothstep(.35, 1., progress))
        if skill == 'shoulders':
            # The lateral deltoid belly lies below the acromion. The previous
            # field widened the top as much as the belly and lifted it 40 mm.
            # Round the cap around z1.43, then fade into its humeral insertion.
            top = mb.smoothstep(1.430, 1.505, z)
            insertion = .70+.30*mb.smoothstep(1.320, 1.395, z)
            cap_taper = insertion*(1-.58*top*(.30+.70*late))
            for axis, radius in ((0, .070), (1, .050)):
                compressed = radius*np.tanh(out[:, axis]/radius)
                out[:, axis] += late*(compressed-out[:, axis])
                out[:, axis] *= cap_taper
            # Tissue can thicken over the joint without raising a second
            # horizontal shoulder shelf above the fixed clavicle/neck.
            out[:, 2] = np.where(out[:, 2] > 0,
                                  .022*np.tanh(out[:, 2]/.022), .65*out[:, 2])
            out[:, 2] *= insertion
        elif skill == 'chest':
            # Pectoral tissue spreads across the rib cage rather than moving
            # the whole upper chest upward. Flatten the largest forward peaks
            # into a broad plane, preserving the source's lower pec boundary.
            front = mb.smoothstep(.025, .090, -y)
            compressed = .055*np.tanh(out[:, 1]/.055)
            out[:, 1] += front*late*(compressed-out[:, 1])
            out[:, 0] *= 1+.12*front
            out[:, 2] *= 1-.80*front
            # Blend the inferior pec into the rib cage along a shallow bow.
            # A straight clipped lower edge made the softened chest look like
            # one rigid plate; this modest transition retains separate pecs.
            lower_edge = 1.335+.018*((abs(x)-.067)/.090)**2
            lower = np.exp(-((z-lower_edge)/.026)**2-((abs(x)-.070)/.074)**4)
            out[:, 1] -= .009*progress**1.2*lower*front*self.support[:, self.skills.index(skill)]
        elif skill in ('biceps', 'triceps', 'forearms'):
            # The source elbows are around z1.235. Preserve that articulation
            # while retaining each muscle belly and the existing wrist fade.
            elbow = np.exp(-((z-1.235)/.048)**2)
            taper = 1-.20*elbow
            if skill == 'forearms':
                # A long distal taper and a shorter proximal taper leave the
                # peak in the upper third below the elbow, not at the wrist.
                taper *= mb.smoothstep(.955, 1.145, z)
                taper *= 1-.22*mb.smoothstep(1.165, 1.265, z)
                slope = .085
            else:
                taper *= .85+.15*mb.smoothstep(1.215, 1.315, z)
                slope = .165
            # Remove most expansion along the arm's length. This preserves
            # radial muscle mass without changing the joint-to-joint span.
            axis = np.column_stack((np.sign(x)*slope,
                                    np.full(len(x), -.10), -np.ones(len(x))))
            axis /= np.linalg.norm(axis, axis=1)[:, None]
            longitudinal = np.einsum('vi,vi->v', out, axis)
            out -= .65*longitudinal[:, None]*axis
            out *= taper[:, None]
        if skill in ('chest', 'back'):
            # A trained abdominal wall develops shallow paired planes. These
            # share the existing core support of chest and back, so either
            # skill can develop it without creating a separate hidden stat.
            front = mb.smoothstep(.075, .125, -y)
            core = mb.smoothstep(1.135, 1.175, z)*(1-mb.smoothstep(1.315, 1.355, z))
            central = np.exp(-((abs(x)-.039)/.033)**4)
            rows = sum(h*np.exp(-((z-height)/width)**4) for height,width,h in
                       ((1.290,.032,1.), (1.233,.029,.92), (1.178,.027,.65)))
            oblique = np.exp(-((abs(x)-(.098+.16*(z-1.19)))/.027)**4
                             -((z-1.230)/.085)**4)
            support = self.support[:, self.skills.index(skill)]
            detail = (.018*rows*central+.006*oblique)*front*core*progress**1.2
            out[:, 1] -= detail*support
            # Rounded lateral waist swell hides the oblique transition. Keep
            # some thickness but soften that pre-existing macro bulge.
            flank = np.exp(-((z-1.14)/.085)**4)*mb.smoothstep(.075,.140,abs(x))
            out[:, 0] *= 1-.45*flank
        return out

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
