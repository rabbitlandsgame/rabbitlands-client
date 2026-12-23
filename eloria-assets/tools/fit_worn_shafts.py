"""Seat imported boot and trouser shafts around the animated calf.

Read only the approved GLBs and the pose samples from sample_equipment_poses.gd.
The output is a short, smooth curve for each side. A second set of poses
keeps unsupported openings, skirts and articulated guards on their own fit.
"""
from __future__ import annotations

import argparse
from functools import lru_cache
import json
from pathlib import Path

import numpy as np

from equipment_joint_fit import limbs, rig_for, sections
from fit_worn_wardrobe import CLIENT, FIT, REVIEW, accessor_array, read_glb

# 80 to 530 mm, every 15 mm. Samples are in the rest frame of the calf.
Y = np.arange(31) * .015 + .080
SIDES = ("l", "r")
INSPECT = {4: np.linspace(.14, .45, 12), 6: np.linspace(.14, .23, 12)}


def skin(points, joints, weights, matrices):
    if matrices is None:
        return points
    transform = np.einsum("nk,nkij->nij", weights, matrices[joints])
    return np.einsum("nij,nj->ni", transform, np.column_stack([points, np.ones(len(points))]))


class Calf:
    def __init__(self, sex, side, poses):
        self.rig = rig_for(sex)
        self.names = poses["bones"]
        assert self.rig.joint_names == self.names
        selected = [self.names.index(name + "_" + side) for name in ("thigh", "calf", "foot", "ball")]
        belongs = (self.rig.weights * np.isin(self.rig.joints, selected)).sum(1) > .35
        self.faces = self.rig.faces[belongs[self.rig.faces].all(1)]
        self.frame = {None: None}
        for sample in FIT + REVIEW:
            clip, index = sample
            transforms = np.tile(np.eye(4), (len(self.names), 1, 1))
            transforms[:, :3] = np.array(poses["clips"][clip][index]["skin"]).reshape(-1, 3, 4)
            self.frame[sample] = (np.linalg.inv(transforms[selected[1]]) @ transforms)[:, :3]

    @lru_cache(maxsize=128)
    def reference(self, sample, heights):
        r = self.rig
        actual = skin(r.positions, r.joints, r.weights, self.frame[sample])
        return sections(actual, self.faces, np.array(heights))


def main_shell(points, faces, labels, sign):
    own = points[:, 0] * sign > 0
    def score(key):
        side = (labels == key) & own
        return np.count_nonzero(side) * np.ptp(points[side, 1])

    key = max(np.unique(labels[own]), key=score)
    return faces[(labels[faces] == key).all(1) & (points[faces, 0].mean(1) * sign > 0)]


def solve(residual, valid, part):
    # A translated cross section preserves circumference, trim and the laces.
    # Penalize shear and especially curvature. Fix both ends, leaving soles
    # and knees exactly where the equipment artist put them.
    eye = np.eye(len(Y))
    mid = (Y > .090) & (Y < .521)
    trust = valid * (np.clip((Y - .114) / .018, 0., 1.) if part == 6 else np.clip((.477 - Y) / .06, 0., 1.))
    system = np.vstack((np.diag(trust), .35 * np.diff(eye, axis=0), 1.1 * np.diff(eye, 2, axis=0),
                        .24 * eye, 5 * np.diag((~mid).astype(float))))
    target = np.vstack((residual * trust[:, None], np.zeros((len(system) - len(Y), 2))))
    field = np.linalg.lstsq(system, target, rcond=None)[0]
    field[~mid] = 0.
    field *= np.minimum(1., .0134 / (np.linalg.norm(field, axis=1) + 1.e-12))[:, None]
    for indices, step in ((range(1, len(Y) - 1), 1), (range(len(Y) - 2, 0, -1), -1)):
        for i in indices:
            delta = field[i] - field[i-step]
            length = np.linalg.norm(delta)
            if length > .0048:
                field[i] = field[i-step] + delta * (.0048 / length)
    result = np.rint(field * 10000) / 10000
    assert np.linalg.norm(np.diff(result, axis=0), axis=1).max() < .005
    assert not result[~mid].any()
    return result


def moved(points, offsets):
    # Blend near the centre line. The derivative of this 60 mm smoothstep
    # stays below 25 per metre, so even opposite 13.5 mm offsets cannot fold.
    t = np.clip(points[:, 0] / .060 + .5, 0, 1)[:, None]
    t = t * t * (3. - 2. * t)
    shifts = [np.stack([np.interp(points[:, 1], Y, col) for col in field.T], axis=1) for field in offsets]
    result = points.copy()
    result[:, (0, 2)] += t * shifts[0] + (1 - t) * shifts[1]
    return result


def fit(calves, part, path):
    doc, raw = read_glb(path)
    mesh = doc["meshes"][0]
    if len(mesh["primitives"]) != 1 or mesh["primitives"][0].get("targets"):
        return None, {}
    prim = mesh["primitives"][0]
    def attr(name):
        return accessor_array(doc, raw, prim["attributes"][name])

    points = attr("POSITION")
    if points[:, 1].max() < .215 or points[:, 1].min() > .175:
        return None, {}
    faces = accessor_array(doc, raw, prim["indices"]).reshape(-1, 3)
    assert [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]] == calves[0].names
    labels = limbs.components(points, faces)
    joints = attr("JOINTS_0").astype(int)
    weights = attr("WEIGHTS_0").astype(float)
    weights /= weights.sum(1)[:, None]
    offsets, panels = [], []
    for calf, sign in zip(calves, [1, -1]):
        own = main_shell(points, faces, labels, sign)
        if not len(own):
            return None, {}
        panels.append(own)
        residual = []
        for sample in [None] + FIT:
            actual = skin(points, joints, weights, calf.frame[sample])
            delta = calf.reference(sample, tuple(Y)) - sections(actual, own, Y)
            if sample is None:
                valid = np.isfinite(delta).all(1) & (np.linalg.norm(delta, axis=1) < .04)
                if valid.sum() < 5:
                    return None, {}
            residual.append(np.where(np.isfinite(delta), delta, 0))
        offsets.append(solve(np.median(residual, axis=0), valid, part))

    # Discard an ambiguous shell, an already well-seated pair, or a solution
    # that fails to improve BOTH legs in motion. Evaluate quantized offsets.
    adjusted = moved(points, offsets)
    stats = {}
    accept = True
    for side, calf, own in zip(SIDES, calves, panels):
        levels = INSPECT[part]
        top = min(.45 if part == 4 else .42, points[own, 1].max() - .01)
        heights = np.unique(np.r_[levels, np.linspace(.15, top, 17)])
        errors = []
        for sample in [None] + REVIEW:
            both = []
            for p in [points, adjusted]:
                posed = skin(p, joints, weights, calf.frame[sample])
                diff = calf.reference(sample, tuple(heights)) - sections(posed, own, heights)
                both.append(np.linalg.norm(diff, axis=1))
            errors.append(both)
        distances = np.stack(errors) * 1000
        test = distances[0][:, np.isin(heights, levels)]
        if np.isfinite(test).sum() < 20 or not np.isfinite(distances[1:]).any():
            return None, {}
        rest = np.nanmean(test, axis=1)
        held = np.nanmean(distances[1:], axis=(0, 2))
        stats[side] = {"bind_mm": rest.round(3).tolist(), "moving_mm": held.round(3).tolist()}
        accept &= (rest[0] < 28 and held[0] < 32 and rest[1] < rest[0] - .5 and held[1] < held[0] - .5)
    if not accept or max(row["bind_mm"][0] for row in stats.values()) < (8 if part == 4 else 5):
        return None, stats
    entry = {"file": path.name, "vertices": int(np.unique(faces).size),
             "axes": np.rint(np.stack(offsets) * 10000).astype(int).ravel().tolist()}
    return entry, stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("poses", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    poses = json.loads(args.poses.read_text())
    outfits = json.loads((CLIENT / "data/actors/equipment.json").read_text(encoding="utf-8"))["models"]
    results, report = {}, {}
    for sex in ("female", "male"):
        calves = [Calf(sex, side, poses[sex]) for side in SIDES]
        for part in (4, 6):
            # Some sabatons live in an earlier ID range. Use the same canonical
            # variants as the equipment loader, including non-contiguous IDs.
            ids = sorted(int(key.split(":")[1]) for key, model in outfits.items()
                         if key.startswith(f"{part}:") and model.get("fitProfile") == "canonical"
                         and "canonical_human_" + sex in model.get("variants", {}))
            for visual in ids:
                scene = outfits[f"{part}:{visual}"]["variants"]["canonical_human_" + sex]["scene"]
                key = f"{sex}_{part}_{visual}"
                entry, stats = fit(calves, part, CLIENT / scene.removeprefix("res://"))
                report[key] = {"fitted": bool(entry), **stats}
                if entry:
                    results[key] = entry
            print(sex, part, len(results), "cumulative fits", flush=True)
    rows = [f'  "{key}": ' + json.dumps(value, separators=(",", ":")) for key, value in results.items()]
    args.output.write_text("{\n" + ",\n".join(rows) + "\n}\n", encoding="utf-8", newline="\n")
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
