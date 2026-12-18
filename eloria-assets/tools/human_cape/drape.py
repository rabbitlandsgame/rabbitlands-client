"""Fit the last folds from the motion of a staged Human cape.

Usage: python drape.py <capture folder> <staged fit folder> <new folder> --jobs 4
The first two directories may be the same. Run pack.gd on the new folder.
"""

from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import argparse
import os
import shutil
import sys

if __name__ == "__main__":
    for key in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS"):
        os.environ[key] = "1"

import numpy as np
from scipy.ndimage import label, maximum_filter, gaussian_filter as smooth

from bake import check_lining, pack
from capture import Contact, frame, pressure, fade
from stations import num, total
from tailor import normal_direction, pattern, neck_lift, quads, collar_diagonals, unit

# Keep the order of the base garment and HumanCapeFit.CORRECTIONS.
SHAPES = (
    "travel",
    "draw",
    "reach",
    "idle",
    "stock",
    "trigger",
    "support",
    "crossing",
    "low",
)
RUNS = {"worn": 37, "guard": 8, "raise": 4, "lower": 4, "aim": 7, "ready": 7}


def palette(parts):
    joints = np.zeros((total, 8), np.int32)
    weights = np.zeros((total, 8))
    for idx, _, _, jj, ww in parts:
        valid = idx >= 0
        joints[idx[valid], : jj.shape[1]] = jj[valid]
        weights[idx[valid], : ww.shape[1]] = ww[valid]
    assert np.max(abs(weights.sum(1) - 1.0)) < 0.0001
    return joints, weights


def recorded(directory, sex, item):
    poses = []
    blends = []
    for run in RUNS:
        folder = directory / run
        files = sorted(folder.glob(f"{sex}-{item}-*.bin"))
        if len(files) != RUNS[run]:
            raise ValueError(f"Missing {run} poses for {sex}-{item}")
        for f in files:
            poses.append(frame(sex, item, f.stem.split("-")[-1], slot=folder))
            w = (
                np.fromfile(f.with_suffix(".weights"), "<f")
                .reshape(16, len(SHAPES) - 1)
                .astype(float)
            )
            blends.append(np.column_stack([1.0 - w.sum(1), w]))
    p = np.vstack(poses)
    w = np.vstack(blends)
    assert len(p) == len(w) and w.min() >= -0.00002 and w.max() <= 1.00002
    return p, w


def surface(tailor, lining=True):
    """Evaluate both sides with the same thickness as the game."""
    return np.stack(
        [
            (v[:num] - 0.0034 * n[:num] if lining else v[:num])
            for v, n, _ in [tailor[key] for key in SHAPES]
        ]
    )


def blended(patch, points, weights):
    return sum(
        frac[:, None, None] * patch.move(layer)
        for frac, layer in zip(weights.T, points)
        if frac.max() > 0.0
    )


class Drape:
    def __init__(self, sex, item, foot, poses, blend):
        # The normal to the simple curved pattern works along the back.
        # Blend toward the actual crease directions around the collar.
        self.sex, self.item = sex, item
        self.poses = poses
        self.blend = blend
        self.j, self.w = palette(foot["travel"][2])
        u, s, _, _, stations, *_ = pattern(bool(item))
        self.stations = neck_lift(sex, u, stations)
        self.axis = normal_direction(self.stations)
        average = np.mean(
            [foot[key][1][:num] for key in ("travel", "idle", "reach")], 0
        ).reshape(self.axis.shape)
        guide = unit(smooth(average, (1.45, 1.30, 0), mode="nearest"))
        follow = fade(0.023, 0.112, self.stations)[..., None]
        self.axis = unit(self.axis * (1.0 - follow) + guide * follow)
        self.top = fade(0.015, 0.070, self.stations)
        self.u = u
        index = np.arange(num).reshape(u.shape)[19:-1, :-1].ravel()
        m = u.shape[1]
        self.faces = quads(
            index,
            index + 1,
            index + m,
            index + m + 1,
            collar_diagonals(self.stations)[19:].ravel(),
        )

    def patch(self, indices):
        return Contact(
            self.sex,
            self.item,
            self.poses[indices],
            "torso",
            self.j[:num],
            self.w[:num],
            self.faces,
            self.axis,
        )

    def press(self, patch, blend, layer, gap):
        return pressure(
            blended(patch, layer, blend), patch.faces, *patch.surface, patch.axes, gap
        )

    def scan(self, layer, gap):
        samples = []
        for start in range(0, len(self.poses), 64):
            selected = slice(start, start + 64)
            patch = self.patch(selected)
            samples.append(self.press(patch, self.blend[selected], layer, gap))
        return np.vstack(samples)

    def deform(self, foot, shift):
        """Quantize before each new measurement, including the liner normal.

        The free fabric gets the same movement in all nine poses. The
        fastened edge only needs adjustment as it leaves or enters rest.
        Draw and stock shapes already follow the elbows independently.
        """
        result = {}
        for key, (v, n, parts) in foot.items():
            p = v.copy()
            normal = n.copy()
            surf = v[:num].reshape(self.u.shape + (3,)).astype(float)
            portion = (
                shift
                if key in ("travel", "reach", "idle")
                else shift * fade(0.074, 0.008, self.stations)[..., None]
            )
            moved = surf + portion
            m = np.rint(moved * 16384) / 16384
            change = np.abs(m - surf).max(-1) > 0.0
            if change.any():
                n1 = unit(np.cross(np.gradient(m, axis=0), np.gradient(m, axis=1)))
                old = n[:num].reshape(m.shape)
                n0 = unit(
                    np.cross(np.gradient(surf, axis=0), np.gradient(surf, axis=1))
                )
                smooth_norm = unit(old + (n1 - n0) * (1.0 - self.top[..., None]))
                norm = smooth_norm.reshape(-1, 3)
                live = maximum_filter(change, 3).ravel()
                p[:num] = m.reshape(-1, 3)
                # Pins are rigid. Find each pin's station from its rear rim
                # and translate the whole pin without stretching the design.
                if change[50:].any():
                    for first in (num, num + 222):
                        ring = v[first : first + 20].mean(0)
                        center = ring + 0.002 * unit(v[first + 220] - ring)
                        closest = np.argmin(
                            np.sum((surf.reshape(-1, 3) - center) ** 2, axis=-1)
                        )
                        assert (
                            np.linalg.norm(surf.reshape(-1, 3)[closest] - center)
                            < 0.00035
                        )
                        p[first : first + 222] += p[closest] - v[closest]
                normal[:num][live] = np.rint(norm[live] * 4096) / 4096
            result[key] = (p, normal, parts)
        return result

    def solve(self, original):
        mask = fade(-0.40, -0.27, self.stations)
        limit = 0.033 - 0.021 * fade(0.025, 0.115, self.stations)
        region = np.min(mask.ravel()[self.faces], axis=1)
        current = original
        offset = np.zeros_like(self.axis)
        # Scan whole clips, then keep just the frames pushing hardest on
        # each triangle. Limit the active set and never lift the hem.
        for _ in range(4):
            force = self.scan(surface(current), 0.00018)
            force[:, region == 0] = 0.0
            engaged = self.blend[:, [0, 2, 3]].sum(1)
            qualifying = engaged[:, None] + (1.0 - self.top.ravel()[self.faces].mean(1))
            force[qualifying < 0.04] = 0.0
            if force.max() < 0.00008:
                break
            frames, counts = np.unique(
                force[:, force.max(0) > 0.00006].argmax(0), return_counts=True
            )
            ids = frames[np.argsort(-counts)[:64]]
            active = self.patch(ids)
            for step in range(12):
                rows = self.press(active, self.blend[ids], surface(current), 0.00052)
                rows[qualifying[ids] < 0.04] = 0.0
                peak = rows.max(0)
                peak[region == 0] = 0.0
                lift = np.zeros_like(mask)
                np.maximum.at(lift.ravel(), self.faces, peak[:, None])
                if (lift * mask).max() < 0.00007:
                    break
                spread = (
                    1.22 * smooth(maximum_filter(lift, 3), (1.36, 1.58)) + 0.10 * lift
                )
                back = np.minimum(spread, 0.008)
                creases = lift * self.top
                proposed = (
                    offset + self.axis * (back * (1.0 - self.top) * mask)[..., None]
                )
                # Move adjacent points together in space even across the
                # narrow pleats on the inside of a gathered collar.
                groups, count = label(creases > 0.00006, structure=np.ones((3, 3)))
                for cluster in range(1, count + 1):
                    active_points = groups == cluster
                    influence = creases[active_points]
                    peak = np.minimum(influence.max() * 1.12, 0.0032)
                    axis = unit(influence @ self.axis[active_points])
                    p = original["travel"][0][:num].reshape(self.axis.shape)
                    center = np.average(p[active_points], axis=0, weights=influence)
                    radial = np.linalg.norm(p - center, axis=2)
                    change = peak * fade(0.122, 0.009, radial) * self.top
                    proposed += axis * change[..., None]
                size = np.linalg.norm(proposed, axis=-1)
                proposed *= np.minimum(1.0, limit / (size + 1e-12))[..., None]
                if np.max(abs(proposed - offset)) < 0.00002:
                    break
                offset = proposed
                current = self.deform(original, offset)
            if not step:
                break
        return current


def unpack(path):
    """Read the unsmoothed Godot input, retaining the installed vertex order."""
    with path.open("rb") as fd:

        def row(count, columns, kind="<f"):
            if not 0 <= count <= 50000:
                raise ValueError("Invalid cape record length")
            return np.fromfile(fd, kind, count * columns).reshape(count, columns)

        def sizes():
            a, b, c = np.fromfile(fd, "<u4", 3)
            return int(a), int(b), int(c)

        count, shared, unique = sizes()
        if shared + unique != total or count not in (2, 128):
            raise ValueError("Expected an on-foot cape layout")
        base = [row(shared, 3) for _ in range(2)]
        parts = []
        for _ in range(3):
            n, nf, fixed = sizes()
            ids = row(n, 1, "<i").ravel()
            uv = row(n, 2)
            faces = row(nf // 3, 3, "<i")
            joints = row(n, 8, "<i")
            weights = row(fixed, 8)
            parts.append((ids, uv, faces, joints, weights))
        for _ in range(count):
            length = int.from_bytes(fd.read(4), "little")
            if length > 32:
                raise ValueError("Expected a cape ID")
            name = fd.read(length).decode()
            v, n = [np.vstack((a, row(unique, 3))) for a in base]
            layout = []
            for ids, uv, faces, joints, weights in parts:
                mixed = np.vstack((weights, row(len(ids) - len(weights), 8)))
                layout.append((ids, uv, faces, joints, mixed))
            foot = {"travel": (v, n, layout)}
            for key in SHAPES[1:]:
                points = v.copy()
                normals = n.copy()
                points[shared:] += row(unique, 3)
                normals[shared:] += row(unique, 3)
                foot[key] = (points, normals, layout)
            yield name, foot, {}
        if fd.read():
            raise ValueError("Unexpected extra cape data")


def finish(args):
    folder, record = args
    name, foot, _ = record
    sex, number = name.split("-")
    item = int(number)
    poses, blend = recorded(folder, sex, item)
    tool = Drape(sex, item, foot, poses, blend)
    fitted = tool.solve(foot)
    result = name, fitted, {}
    check_lining(result, item)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "capture", type=Path, help="Initial body, garment and rig captures"
    )
    parser.add_argument(
        "candidate", type=Path, help="Candidate layouts and the six worn passes"
    )
    parser.add_argument(
        "output", type=Path, help="A new folder for the adjusted layouts"
    )
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if not __debug__ or sys.byteorder != "little" or args.jobs < 1:
        parser.error("Use little-endian Python without -O and at least one worker")
    os.environ["RL_CAPE_STAGE"] = str(args.capture.resolve(strict=True))
    folder = args.candidate.resolve(strict=True)
    for run in RUNS:
        if not (folder / run).is_dir():
            parser.error(f"Missing {run} pass in {folder}")
    args.output.mkdir(parents=True)
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for layout in ("shirt", "armor"):
            rows = unpack(folder / (layout + ".compact"))
            tasks = ((folder, row) for row in rows)
            results = []
            for adjusted in pool.map(finish, tasks):
                print("Fitted", adjusted[0], flush=True)
                results.append(adjusted)
            pack(args.output, layout, results)
            seated = "rider-" + layout + ".compact"
            shutil.copyfile(folder / seated, args.output / seated)


if __name__ == "__main__":
    main()
