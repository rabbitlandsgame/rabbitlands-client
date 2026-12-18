"""Build every Human cape from the fourteen staged Godot captures.

Run with Python 3.11+, NumPy and SciPy. See docs/human-equipment-fit.md.
"""

from concurrent.futures import ProcessPoolExecutor
import argparse
import os
from pathlib import Path
import struct
import sys

# Parallelize over outfits. Each worker needs only a single BLAS lane.
if __name__ == "__main__":
    for key in ("OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "OMP_NUM_THREADS"):
        os.environ[key] = "1"

import numpy as np
from capture import fade, stage
from riding import riding_fit
from stations import fit, pins as pin_rows
from sleeves import Sleeves
from tailor import (
    bow_transfer,
    clearance,
    detail_clearance,
    face_normals,
    fastening,
    fitting_poses,
    pattern,
    pin_fit,
    refine,
    retopo,
    settle,
    shoulder_panel,
    yoke_faces,
)


def build(pair):
    sex, id = pair
    armor = id != 0
    original = retopo(*shoulder_panel(sex, id, riding=True)[:5])
    outer, j, w, u, s, S, X = shoulder_panel(sex, id)
    # The garment has a different contact line from the reference cloth used
    # by the fitter. Leave room for the sides of the rib cage on a long step.
    if armor:
        flank = (
            fade(0.10, 0.17, abs(X)) * fade(-0.338, -0.217, S) * fade(-0.053, -0.143, S)
        )
        outer[:, :, 2] -= 0.004 * flank
    close = fastening(sex, id, outer, j, w, u, s, S)
    standing = detail_clearance(sex, id, close, j, w, u, s, S)
    draw = clearance(sex, id, standing, j, w, S)
    draw = detail_clearance(sex, id, draw, j, w, u, s, S, "draw")
    standing, draw = bow_transfer(sex, id, standing, draw, j, w, u, s, S)
    reach = detail_clearance(sex, id, standing, j, w, u, s, S, "reach")
    # Keep a separate, tighter cut when supporting a stock. The rear
    # shoulder stays low while the opposite elbow moves around the clasp.
    stock = detail_clearance(sex, id, close, j, w, u, s, S, "stock")
    idle = settle(sex, id, standing, j, w, u, s, S)

    def adjust(panel, pose):
        moves = fitting_poses(sex, id, pose)
        return refine(sex, id, panel, j, w, u, s, S, moves, pose)

    standing = adjust(standing, "travel")
    draw = adjust(draw, "draw")
    reach = adjust(reach, "reach")
    idle = adjust(idle, "idle")
    stock = adjust(stock, "stock")
    shoulders = Sleeves(sex, id, j, w, u, s, S)
    draw, low, standing = shoulders.fit(draw, standing)
    stock, trigger, support, crossing = shoulders.fit(stock)

    def fasten(resting):
        return pin_fit(
            sex,
            id,
            standing,
            j,
            w,
            u,
            s,
            S,
            variants=(draw, low, reach, stock, trigger, support, crossing, resting),
        )

    score, pins = fasten(idle)
    if armor:
        # A crease between two raised plates can tip the fastener onto
        # its side. Compare a smooth bridge against the closer cut in
        # every pose, retaining the one with better support and alignment.
        rounded = refine(
            sex,
            id,
            idle.copy(),
            j,
            w,
            u,
            s,
            S,
            fitting_poses(sex, id, "idle"),
            "idle",
            soften=True,
        )
        other, seats = fasten(rounded)
        if other < score:
            idle, pins = rounded, seats

    def shape(panel):
        # Take in the side seams where they pass the hands, then open
        # the hem again. Shape the outer panel before rolling the trim
        # and offsetting the lining so the edge keeps its thickness.
        panel = panel.copy()
        height = panel[:, :, 1]
        taper = fade(1.223, 0.668, height) * (0.81 + 0.19 * fade(0.292, 0.594, height))
        panel[:, :, 0] *= 1.0 - 0.148 * taper
        return fit(retopo(panel, j, w, u, s, S, pins))

    # The correction order here matches HumanCapeFit.CORRECTIONS. All
    # the moving seams share their station IDs and skin with the base.
    foot = {
        "travel": shape(standing),
        "draw": shape(draw),
        "reach": shape(reach),
        "idle": shape(idle),
        "stock": shape(stock),
        "trigger": shape(trigger),
        "support": shape(support),
        "crossing": shape(crossing),
        "low": shape(low),
    }
    active, reins = riding_fit(sex, id, fit(original))
    rider = {"saddle": fit(active, rider=True), "reins": fit(reins, rider=True)}
    record = f"{sex}-{id}", foot, rider
    check_lining(record, id)
    return record


def check_lining(record, item):
    """Reject folded lining or reversed lighting across the neckline and trim."""
    name, *outfits = record
    faces = yoke_faces(pattern(bool(item))[4])
    for outfit in outfits:
        for label, (p, n, _) in outfit.items():
            assert p[pin_rows, 1].min() > 1.36 and p[pin_rows, 2].min() > -0.01, (
                name,
                label,
            )
            outer = face_normals(p, faces)
            inner = face_normals(p - 0.0034 * n, faces)
            for side in (outer, inner):
                assert np.min((side[:, None] * n[faces]).sum(-1)) > 0.0, (name, label)
            assert np.min((outer * inner).sum(-1)) > 0.0, (name, label)


def emit(fd, a):
    assert a.dtype in (np.dtype("<f4"), np.dtype("<i4")) and np.isfinite(a).all()
    fd.write(a.tobytes())


def text(fd, s):
    b = s.encode()
    fd.write(struct.pack("<I", len(b)))
    fd.write(b)


def pack(folder, key, records, rider=False):
    outfits = [rec[2 if rider else 1] for rec in records]
    data = [next(iter(outfit.values())) for outfit in outfits]
    if rider:
        key = "rider-" + key
    v, n, parts = data[0]
    # Reuse identical rows of the drape. Order the shared skin elements before the anchors.
    start = min(
        np.flatnonzero(np.any((v != v1) | (n != n1), axis=1))[0]
        for v1, n1, _ in data[1:]
        if np.any((v != v1) | (n != n1))
    )
    print(key, "fixed", start, "control count", len(v))
    with (folder / (key + ".compact")).open("wb") as fd:
        fd.write(struct.pack("<III", len(data), start, len(v) - start))
        emit(fd, v[:start])
        emit(fd, n[:start])
        perms = []
        for part, (idx, uv, f, j, w) in enumerate(parts):
            union = np.zeros((len(idx), 17))
            locations = np.arange(len(idx))[:, None]
            for _, _, layers in data:
                ii, uu, ff, jj, ww = layers[part]
                assert (
                    np.array_equal(ii, idx)
                    and np.array_equal(uu, uv)
                    and np.array_equal(f, ff)
                )
                np.maximum.at(union, (locations, jj), ww)
            joints = np.argsort(-union, axis=1)[:, :8].astype("i")
            variable = np.zeros(len(idx), bool)
            permutations = []
            for _, _, layers in data:
                ii, uu, ff, jj, ww = layers[part]
                palette = np.zeros_like(union)
                np.add.at(palette, (locations, jj), ww)
                ww = np.take_along_axis(palette, joints, axis=1).astype("f")
                lost = 1.0 - ww.sum(1)
                assert lost.max() < 0.00051, lost.max()
                ww[:, 0] += lost
                if not permutations:
                    common = ww
                variable |= np.any(common != ww, axis=1)
                permutations.append(ww)
            perm = np.argsort(variable, kind="stable")
            fixed = int((~variable).sum())
            inv = np.argsort(perm)
            print("surface", part, "fixed", fixed, "anchors", int(variable.sum()))
            fd.write(struct.pack("<III", len(idx), f.size, fixed))
            for a in [
                idx[perm],
                uv[perm],
                inv[f].astype("i"),
                joints[perm],
                common[perm[:fixed]],
            ]:
                emit(fd, a)
            perms.append([skin[perm[fixed:]] for skin in permutations])
        for i, ((name, _, _), (vs, ns, _)) in enumerate(zip(records, data)):
            text(fd, ("rider-" if rider else "") + name)
            emit(fd, vs[start:])
            emit(fd, ns[start:])
            for surface in perms:
                emit(fd, surface[i])
            adjustments = list(outfits[i].values())[1:]
            for positions, normals, _ in adjustments:
                # stations.fit already snaps every point and normal. Rounding
                # the difference again can turn over a narrow lining triangle.
                for source, target in [(vs, positions), (ns, normals)]:
                    delta = target - source
                    assert np.array_equal(source + delta, target)
                    assert np.max(abs(delta[:start])) == 0.0
                    emit(fd, delta[start:])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path, help="The same folder used by capture.gd")
    parser.add_argument(
        "--jobs", type=int, default=2, help="Number of concurrent outfits"
    )
    args = parser.parse_args()
    os.environ["RL_CAPE_STAGE"] = str(args.stage.resolve(strict=True))
    if not __debug__ or sys.byteorder != "little":
        parser.error("Use little-endian Python without -O so all checks are enabled")
    for slot in (
        "base",
        "melee",
        "bow",
        "draw",
        "activity",
        "playback",
        "armed",
        "flurry",
        "paired",
        "heavy",
        "pole",
        "stock",
        "transfer",
        "rider",
    ):
        if not (stage() / slot).is_dir():
            parser.error(f"Missing {slot} input")
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for name, items in [("shirt", [0]), ("armor", range(184, 248))]:
            pairs = [(sex, item) for sex in ("female", "male") for item in items]
            results = []
            for record in pool.map(build, pairs):
                results.append(record)
                print(f"{len(results)}/{len(pairs)} {record[0]}", flush=True)
            pack(stage(), name, results)
            pack(stage(), name, results, True)


if __name__ == "__main__":
    main()
