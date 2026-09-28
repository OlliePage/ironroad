"""Exercise the exact projection header included by the Metal curtain shader."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[3]
PROBE = r'''
#include "PhoneCurtainFoldMath.h"
#include <cmath>
#include <iostream>
#include <string>
using namespace curtain_fold;

bool near(float a, float b, float tolerance = 0.0003f) {
    return std::abs(a - b) <= tolerance;
}
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    const std::string check = argv[1];
    auto require = [](bool valid, const char *message) {
        if (!valid) std::cerr << message << '\n';
        return valid;
    };
    if (check == "closed") {
        const State s = state(0);
        if (!require(near(s.width, 1) && near(s.offset, 0) &&
                     near(s.gather, 0) && near(s.amplitude, 0), "Closed state does not cover the opening")) return 1;
        for (int i = 0; i <= 200; ++i) {
            const float u = i / 200.0f;
            const float x = projected(u, s.amplitude);
            if (!require(near(sourceCoordinate(x, s), u), "Closed fold loses its material coordinates")) return 1;
        }
        if (!require(std::abs(projected(0.125f, s.amplitude) - 0.125f) > 0.01f,
                     "Closed cloth has no broad fold projection")) return 1;
    } else if (check == "monotonic") {
        for (int p = 0; p <= 100; ++p) {
            const State s = state(p / 100.0f);
            if (!require(near(projected(0, s.amplitude), 0) &&
                         near(projected(1, s.amplitude), 1), "Projection endpoints move")) return 1;
            float previous = projected(0, s.amplitude);
            for (int i = 1; i <= 1000; ++i) {
                const float x = projected(i / 1000.0f, s.amplitude);
                if (!require(x > previous, "Projection folds backward or becomes singular")) return 1;
                previous = x;
            }
        }
    } else if (check == "clear") {
        const State s = state(1);
        if (!require(s.width > 0 && s.offset + s.width < 0,
                     "Open bundle remains inside the viewport")) return 1;
    } else if (check == "nonuniform") {
        const State s = state(0.7f);
        const float step = 1.0f / 16.0f;
        const float first = projected(step, s.amplitude) - projected(0, s.amplitude);
        const float second = projected(2 * step, s.amplitude) - projected(step, s.amplitude);
        if (!require(first > second * 2, "Gathered folds are too narrow or uniformly compressed")) return 1;
    } else if (check == "roundtrip") {
        for (int p = 0; p <= 100; ++p) {
            const State s = state(p / 100.0f);
            for (int i = 0; i <= 300; ++i) {
                const float u = i / 300.0f;
                const float x = s.offset + s.width * projected(u, s.amplitude);
                if (!require(near(sourceCoordinate(x, s), u), "Material roundtrip exceeds 0.0003")) return 1;
            }
        }
    } else if (check == "clamped") {
        for (float p : {-100.0f, -0.1f, 1.1f, 100.0f}) {
            const State s = state(p), endpoint = state(p < 0 ? 0 : 1);
            if (!require(near(s.width, endpoint.width) && near(s.offset, endpoint.offset) &&
                         near(s.gather, endpoint.gather) && near(s.amplitude, endpoint.amplitude),
                         "Out-of-range progress changes settled state")) return 1;
        }
        if (!require(near(inverse(-1, 0.84f), 0) && near(inverse(2, 0.84f), 1),
                     "Out-of-range sampling is not clamped")) return 1;
        if (!require(near(smooth(0.2f, 0.8f, 0), 0) && near(smooth(0.2f, 0.8f, 1), 1) &&
                     near(smooth(0.2f, 0.8f, 0.5f), 0.5f), "Smooth transition endpoints or midpoint differ")) return 1;
    } else return 2;
    return 0;
}
'''


class CurtainFoldMathTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        compiler = shutil.which("clang++")
        if compiler is None:
            raise unittest.SkipTest("clang++ is required to test the shared Metal/C++ math")
        cls.scratch = tempfile.TemporaryDirectory(
            prefix="curtain-fold-tests-", dir=os.environ.get("TMPDIR")
        )
        cls.addClassCleanup(cls.scratch.cleanup)
        source = Path(cls.scratch.name) / "probe.cpp"
        cls.executable = Path(cls.scratch.name) / "probe"
        source.write_text(PROBE)
        result = subprocess.run(
            [compiler, "-std=c++17", "-Wall", "-Wextra", "-Werror", "-I",
             str(ROOT / "Apps/iOS"), str(source), "-o", str(cls.executable)],
            capture_output=True, text=True, check=False,
        )
        if result.returncode:
            raise AssertionError(f"Shared projection header did not compile:\n{result.stderr}")

    def check_projection(self, name):
        result = subprocess.run(
            [str(self.executable), name], capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_closed_cloth_has_broad_folds_and_full_coverage(self):
        self.check_projection("closed")

    def test_projection_is_monotonic_at_every_progress(self):
        self.check_projection("monotonic")

    def test_open_bundle_fully_clears_viewport(self):
        self.check_projection("clear")

    def test_gathered_material_has_nonuniform_projection(self):
        self.check_projection("nonuniform")

    def test_material_roundtrip_within_tolerance(self):
        self.check_projection("roundtrip")

    def test_out_of_range_inputs_clamp_to_endpoints(self):
        self.check_projection("clamped")


if __name__ == "__main__":
    unittest.main()
