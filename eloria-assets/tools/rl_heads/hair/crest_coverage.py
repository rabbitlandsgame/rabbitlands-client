"""Geometry checks for module 23, whose sides are intentionally exposed.

The ordinary full-scalp occlusion rule applies to hair caps. A mohawk needs a
continuous strip with embedded footings, no side shell and a rising tip.
Check stored geometry independently of the fitting step.
"""

import itertools

import numpy as np

import rlglb
from conform_crest_base_normals import native_fit_digest
from fit_bare_mohawk import (
    CENTER,
    LOCK_SIZES,
    RIDGE_WIDTHS,
    HEADS,
    sample,
    scalp,
    skull,
    sha,
)


def gap(points, triangles, center=CENTER):
    """Signed distance to the outside of the scalp, along a ray from inside."""
    face, weights = sample(triangles, points, center)
    hit = (triangles[face] * weights[:, :, None]).sum(axis=1)
    return np.linalg.norm(points - center, axis=1) - np.linalg.norm(
        hit - center, axis=1
    )


def morphs(doc, blob, lod):
    mesh = doc["meshes"][lod]
    if len(mesh["primitives"]) != 1:
        raise ValueError("Extra layer alongside the crest")
    piece = mesh["primitives"][0]

    def read(i):
        return rlglb.accessor(doc, blob, i)

    channels = {k: read(i) for k, i in piece["attributes"].items()}
    triangles = read(piece["indices"]).astype(int).reshape(-1, 3)
    shapes = {
        name: read(target["POSITION"])
        for name, target in zip(
            mesh.get("extras", {}).get("targetNames", []),
            piece.get("targets", []),
            strict=True,
        )
    }
    return piece, channels, triangles, shapes


def interiors(t, roots):
    """Probe each root triangle just inside the edge, including end caps."""
    near = np.isin(t, roots)
    edges = near.sum(axis=1) >= 2
    weight = np.where(near[edges], 1.0, 0.048)
    return t[edges], weight / weight.sum(axis=1, keepdims=True)


def levels(doc, blob, sex, lod):
    body, attr, t, shapes = morphs(doc, blob, lod)
    x = attr["POSITION"]
    c = attr["COLOR_0"]
    h, f, identity = scalp(sex, lod)
    if len(identity) != 46 or not identity.keys() <= shapes.keys():
        raise ValueError(f"lod{lod} must follow all 46 head shapes")
    if not np.isfinite(x).all() or np.abs(x[:, 0]).max() > 0.022:
        raise ValueError("Crest extends beyond the center strip")
    if (c[:, 0] < 0.25).any() or not (c[: 29 * LOCK_SIZES[lod], 3] > 0.999).all():
        raise ValueError("Alpha threshold hides primary locks")
    start = body["extras"]["partVertexRanges"]["denseBasalRidge"][0]
    rows = np.arange(start, len(x) - 2).reshape(-1, RIDGE_WIDTHS[lod])
    if len(rows) != (22, 15, 9)[lod]:
        raise ValueError(f"lod{lod} has an incomplete base")
    locks = np.arange(29 * LOCK_SIZES[lod]).reshape(29, -1)
    # Use all base vertices of each main lock and edge midpoints around
    # their footings. The four sizing fields must never lift these roots.
    roots = locks[c[locks, 1] < 0.001].reshape(29, -1)
    for shape in ["hl_length_n", "hl_length_p"]:
        if np.abs(shapes[shape][roots]).max() > 1.0e-6:
            raise ValueError("Raising or lowering a lock lifts its base")
    z0 = np.r_[roots.ravel(), rows.ravel(), len(x) - 2, len(x) - 1]
    # The first and last vertex of each ridge cross section form its
    # longitudinal seam. Test both sides of this seam between stations.
    foot = np.r_[roots.ravel(), rows[:, 0], rows[:, -1], z0[-2:]]
    triangles, bary = interiors(t, foot)
    if len(triangles) != 29 * (roots.shape[1] - 1) + 2 * (len(rows) + 1):
        raise ValueError("Missing lower triangles around the roots")
    # Independent -1, 0, +1 for each control that can move a lock root.
    controls = sorted(
        {key[:-2] for key in identity if np.max(np.abs(shapes[key])) > 1.0e-5}
    )
    if not set(controls) <= {"id_brow_height", "id_brow_ridge"}:
        raise ValueError(f"Unreviewed crest influences {controls}")

    def cases():
        for values in itertools.product([-1, 0, 1], repeat=len(controls)):
            points = x.copy()
            head = h.copy()
            for field, value in zip(controls, values):
                if not value:
                    continue
                key = field + ("_p" if value > 0 else "_n")
                head += identity[key]
                points += shapes[key]
            yield points, head[f], CENTER
        native, center = skull("luminous_" + sex)
        yield x + shapes["hl_native_fit"], native, center

    worst = -np.inf
    count = 0
    for base, tri, center in cases():
        for width in [0, shapes["hl_volume_p"], shapes["hl_volume_n"]]:
            points = base + width
            interior = (points[triangles] * bary[:, :, None]).sum(axis=1)
            d = gap(np.vstack((points[z0], interior)), tri, center)
            checks = [
                d[: roots.size].max(),
                d[roots.size : roots.size + rows.size]
                .reshape(rows.shape)
                .min(axis=1)
                .max(),
                d[roots.size + rows.size :].max(),
            ]
            worst = max(worst, max(checks))
            count += 1
    if worst > -0.00015:
        raise ValueError(
            f"lod{lod} exposed base in a fitted pose ({worst*1000:.3f} mm)"
        )
    rises = []
    for move in (shapes["hl_length_n"], 0, shapes["hl_length_p"]):
        posed = x + move
        rises.append(round(float(1000 * (posed[:, 1].max() - h[:, 1].max())), 2))
        if not np.isfinite(posed).all():
            raise ValueError(f"lod{lod} has a nonfinite point")
    if not (8 <= rises[0] < 16 and 36 < rises[1] < 49 and 120 < rises[2] < 150):
        raise ValueError(f"lod{lod} height range changed {rises}")
    return {
        "poses": count,
        "locks": len(locks),
        "sections": len(rows),
        "interiorSamplesPerPose": len(triangles),
        "rootInsetMM": round(float(-1000 * worst), 3),
        "riseMM": rises,
        "vertices": len(x),
        "triangles": len(t),
    }


def check(path):
    doc, blob = rlglb.read(path)
    h = doc["asset"]["extras"]["rlHair"]
    sex = h["sex"]
    if h["style"] != "feathered_mohawk_" + sex or not h["grooming"].get("crestOnly"):
        raise ValueError("Expected bare-sided feathered mohawk")
    if len(doc["meshes"]) != 3 or [m["name"] for m in doc["materials"]] != [
        "rl_hair_clump_crest"
    ]:
        raise ValueError("Expected a single crest material at three levels")
    if native_fit_digest(doc, blob) != h["nativeFit"]["deltaSHA256"]:
        raise ValueError("Native corrective does not match its stored digest")
    if sha(HEADS / f"rl_head_{sex}.glb") != h["headSHA256"]:
        raise ValueError("Recheck the scalp against the current head")
    return [levels(doc, blob, sex, lod) for lod in range(3)]
