"""Regressions for the paired, bare-sided Mohawk assets."""

import json
import unittest

import numpy as np

from crest_coverage import gap, interiors, morphs
from fit_bare_mohawk import HEADS, NATIVE, sha, skull
import rlglb
import validate


class BareMohawk(unittest.TestCase):
    def test_registered_crests(self):
        for sex in ("female", "male"):
            with self.subTest(sex=sex):
                hair = HEADS / "hair" / f"feathered_mohawk_{sex}.glb"
                errors, info = validate.validate(hair)
                self.assertEqual(errors, [])
                errors, coverage = validate.coverage_check(hair, info)
                self.assertEqual(errors, [])
                self.assertTrue(coverage["crestOnly"])
                self.assertEqual(len(coverage["levels"]), 3)
                for level in coverage["levels"]:
                    self.assertEqual(level["poses"], 30)
                    self.assertGreater(level["rootInsetMM"], 1)
                    self.assertGreater(level["riseMM"][2], 120)
                self.assertEqual(info["joints"], 1)

    def test_fitted_styles(self):
        registry = NATIVE.parents[2] / "data" / "actors" / "models.json"
        models = json.loads(registry.read_text(encoding="utf-8"))["models"]
        count = 0
        for model, entry in models.items():
            styles = entry.get("hairStyles", [])
            if len(styles) < 10 or not styles[9]:
                continue
            count += 1
            with self.subTest(model=model):
                path = NATIVE.parents[2] / styles[9].removeprefix("res://")
                self.assertIn("_mohawk_", path.name)
                self.check_fitted(path, model)
        self.assertEqual(count, 16)

    def check_fitted(self, path, model):
        errors, info = validate.validate(path)
        self.assertEqual(errors, [])
        self.assertEqual(info["joints"], 77)
        doc, blob = rlglb.read(path)
        fit = doc["asset"]["extras"]["headFit"]
        self.assertEqual(fit["bodySHA256"], sha(NATIVE / "races" / f"{model}.glb"))
        self.assertTrue(fit["crestOnly"])
        self.assertEqual(len(doc["meshes"]), 1)
        _, attr, tris, shapes = morphs(doc, blob, 0)
        v = attr["POSITION"]
        self.assertLess(np.max(np.abs(v[:, 0])), 0.02)
        self.assertEqual(len(tris), 4992)
        self.assertEqual(fit["locks"], 8)
        self.assertTrue(np.allclose(attr["WEIGHTS_0"].max(axis=1), 1.0))
        head = doc["skins"][0]["joints"]
        joint = np.take_along_axis(
            attr["JOINTS_0"], attr["WEIGHTS_0"].argmax(1)[:, None], axis=1
        )
        self.assertEqual(
            {doc["nodes"][head[int(i)]]["name"] for i in np.unique(joint)}, {"Head"}
        )

        tr, center = skull(model)
        roots = np.flatnonzero(attr["TEXCOORD_0"][:, 1] < 0.001)
        self.assertEqual(len(roots), 8 * 29)
        ids, weights = interiors(tris, roots)
        self.assertGreaterEqual(len(ids), 8 * 28)
        # A shallow triangle can bridge a dip between Stoneborn plates.
        # Sample each root edge at 1/16 intervals, including either side
        # of its midpoint, and keep samples inside the triangles too.
        sides = np.vstack([tris[:, [i, (i + 1) % 3]] for i in range(3)])
        sides = np.unique(
            np.sort(sides[np.isin(sides, roots).all(axis=1)], axis=1), axis=0
        )
        t = np.arange(1, 16)[:, None] / 16.0
        shifts = [0]
        if model.startswith("luminous_"):
            self.assertEqual(
                set(shapes),
                {
                    "hl_length_p",
                    "hl_length_n",
                    "hl_volume_p",
                    "hl_volume_n",
                    "hl_swept",
                    "hl_tousled",
                },
            )
            for field in ["hl_length_p", "hl_length_n", "hl_swept", "hl_tousled"]:
                self.assertTrue(np.allclose(shapes[field][roots], 0.0))
            height = v[:, 1].max()
            self.assertGreater((v + shapes["hl_length_p"])[:, 1].max() - height, 0.085)
            self.assertLess((v + shapes["hl_length_n"])[:, 1].max() - height, -0.026)
            shifts.extend([shapes["hl_volume_p"], shapes["hl_volume_n"]])
        else:
            self.assertFalse(shapes)
        for change in shifts:
            pose = v + change
            sub = (pose[ids] * weights[:, :, None]).sum(axis=1)
            middle = pose[sides[:, 0], None] * t + pose[sides[:, 1], None] * (1 - t)
            samples = np.vstack([pose[roots], sub, middle.reshape(-1, 3)])
            self.assertLess(gap(samples, tr, center).max(), -0.001)


if __name__ == "__main__":
    unittest.main()
