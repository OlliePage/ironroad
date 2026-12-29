"""Source-fidelity checks for the USDZ derivative, not approval of the source art."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from pxr import Gf, Usd, UsdGeom, UsdSkel
import export_proof as proof


class RuntimeExportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory(prefix="ironroad-proof-test-")
        cls.output = Path(cls.directory.name)
        proof.export(cls.output)
        cls.manifest = json.loads((cls.output / "AvatarProofManifest.json").read_text())
        cls.body = proof.GLB(proof.ROOT / proof.BODY)
        cls.rig = proof.skeleton_data(cls.body)

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def stage(self, kind):
        return Usd.Stage.Open(str(self.output / f"AvatarProof{kind.title()}.usdz"))

    def test_all_assets_use_identical_canonical_skeleton_and_units(self):
        for kind in ("body", "armour", "weapon"):
            stage = self.stage(kind)
            rig = UsdSkel.Skeleton(stage.GetPrimAtPath("/Avatar/Skeleton"))
            self.assertEqual(list(rig.GetJointsAttr().Get()), self.rig["joints"])
            self.assertEqual(list(rig.GetRestTransformsAttr().Get()), self.rig["rest"])
            self.assertEqual(list(rig.GetBindTransformsAttr().Get()), self.rig["bind"])
            self.assertEqual(UsdGeom.GetStageMetersPerUnit(stage), 1)
            self.assertEqual(UsdGeom.GetStageUpAxis(stage), "Y")

    def test_body_and_armour_preserve_vertices_topology_skin_and_all_growth_offsets(self):
        for kind, path in (("body", proof.BODY), ("armour", proof.ARMOUR)):
            source = proof.GLB(proof.ROOT / path)
            stage = self.stage(kind)
            for node in source.doc["nodes"]:
                if "mesh" not in node:
                    continue
                for index, primitive in enumerate(source.doc["meshes"][node["mesh"]]["primitives"]):
                    mesh = UsdGeom.Mesh(stage.GetPrimAtPath(f"/Avatar/{kind}_{node['name']}_{index}"))
                    attrs = primitive["attributes"]
                    self.assertEqual([tuple(p) for p in mesh.GetPointsAttr().Get()], source.accessor(attrs["POSITION"]))
                    self.assertEqual(list(mesh.GetFaceVertexIndicesAttr().Get()), source.accessor(primitive["indices"]))
                    binding = UsdSkel.BindingAPI(mesh.GetPrim())
                    self.assertEqual(list(binding.GetJointIndicesPrimvar().Get()), [j for row in source.accessor(attrs["JOINTS_0"]) for j in row])
                    self.assertEqual(list(binding.GetJointWeightsPrimvar().Get()), [w for row in source.accessor(attrs["WEIGHTS_0"]) for w in row])
                    self.assertEqual(list(binding.GetBlendShapesAttr().Get()), proof.KEYS)
                    for target, offset in zip(binding.GetBlendShapeTargetsRel().GetTargets(), primitive["targets"]):
                        shape = UsdSkel.BlendShape(stage.GetPrimAtPath(target))
                        self.assertEqual([tuple(p) for p in shape.GetOffsetsAttr().Get()], source.accessor(offset["POSITION"]))

    def test_spear_is_bound_to_real_weapon_socket_and_hand(self):
        stage = self.stage("weapon")
        source = proof.GLB(proof.ROOT / proof.SPEAR)
        for node in source.doc["nodes"]:
            if "mesh" not in node:
                continue
            primitive = source.doc["meshes"][node["mesh"]]["primitives"][0]
            mesh = UsdGeom.Mesh(stage.GetPrimAtPath(f"/Avatar/weapon_{node['name']}_0"))
            expected = source.accessor(primitive["attributes"]["POSITION"])
            for point, local in zip(mesh.GetPointsAttr().Get(), expected):
                bind = Gf.Vec3d(*local)  # source positions are already in canonical bind space
                self.assertLess((Gf.Vec3d(*point) - bind).GetLength(), 1e-6)
            binding = UsdSkel.BindingAPI(mesh.GetPrim())
            self.assertEqual(set(binding.GetJointIndicesPrimvar().Get()), {self.rig["names"].index("hand_R")})
            self.assertEqual(set(binding.GetJointWeightsPrimvar().Get()), {1})

    def test_clips_keep_sampled_joint_rotations_without_animating_growth(self):
        stage = self.stage("body")
        animation = UsdSkel.Animation(stage.GetPrimAtPath("/Avatar/Motion"))
        source = proof.GLB(proof.ROOT / proof.CLIPS)
        self.assertEqual(animation.GetBlendShapeWeightsAttr().GetTimeSamples(), [])
        for clip in source.doc["animations"]:
            if clip["name"] not in proof.SEGMENTS:
                continue
            start, count = proof.SEGMENTS[clip["name"]]
            for channel in clip["channels"]:
                if channel["target"]["path"] != "rotation":
                    continue
                values = source.accessor(clip["samplers"][channel["sampler"]]["output"])
                joint = self.rig["indices"].index(channel["target"]["node"])
                for frame in range(count):
                    q = animation.GetRotationsAttr().Get(start + frame)[joint]
                    self.assertEqual((*q.GetImaginary(), q.GetReal()), values[frame])
            for frame in range(count + 1):
                self.assertEqual(tuple(animation.GetTranslationsAttr().Get(start + frame)[0]), (0, 0, 0))

    def test_provenance_and_committed_outputs_are_reproducible(self):
        for path, digest in self.manifest["sourceHashes"].items():
            self.assertEqual(hashlib.sha256((proof.ROOT / path).read_bytes()).hexdigest(), digest)
        self.assertEqual(self.manifest["converterHash"], hashlib.sha256(Path(proof.__file__).read_bytes()).hexdigest())
        committed = proof.ROOT / "app/sources/iOS/Resources/AvatarProof"
        for asset in self.manifest["assets"]:
            fresh = (self.output / asset["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(fresh).hexdigest(), asset["sha256"])
            self.assertEqual(fresh, (committed / asset["file"]).read_bytes())
        self.assertEqual(self.manifest, json.loads((committed / "AvatarProofManifest.json").read_text()))


if __name__ == "__main__":
    unittest.main()
