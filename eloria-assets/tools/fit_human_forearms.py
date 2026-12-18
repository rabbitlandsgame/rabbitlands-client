"""Blend the exposed forearms of the six short sleeves into the fitted hands.

Keep the native shoulder, elbow, and upper edge of each skin panel. Retire
the two overlapping wrist shells below that, where slivers of one would show
through the other when gripping a weapon. Follow the hand's actual ring
positions, weights, and shading at the visible join.
"""

from functools import lru_cache
from pathlib import Path

import numpy as np

import equipment_authoring as ea
from fit_human_hands import HandCut, unit

CENTER = np.array([1.439, -0.068])
END = 0.564
COUNT = 36


@lru_cache(maxsize=4)
def wrist(sex, side):
    body = Path(__file__).resolve().parents[2] / "godot-client/assets/actors/native/races"
    d, b = ea.read_glb(body / f"luminous_{sex}.glb")
    skin = d["skins"][0]
    keys = [d["nodes"][i]["name"] for i in skin["joints"]]
    inv = ea.accessor_array(d, b, skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
    cut = HandCut(keys, inv.astype(float), sex, side)
    v, f, w, uv = cut.build()
    n = np.zeros_like(v)
    a, b, c = v[f].transpose(1, 0, 2)
    np.add.at(n, f, np.cross(b - a, c - a)[:, None])
    edge = slice(COUNT * 3, COUNT * 4)
    assert np.max(abs(abs(v[edge, 0]) - 0.717)) < 0.002
    return keys, v[edge], unit(n[edge]), w[edge], uv[edge]


def boundary(v, f, sign):
    """Find both closed loops where the new surface will start."""
    keep = np.max(sign * v[f, 0], axis=1) < END
    edges = f[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    _, index, counts = np.unique(
        np.sort(edges, axis=1), axis=0, return_inverse=True, return_counts=True
    )
    index = index.ravel()
    used = keep.repeat(3)
    n = np.bincount(index, used)
    seam = (n > 0) & (n < counts)
    assert np.all(counts[seam] == 2)
    pairs = edges[seam[index] & used]
    follow = dict(pairs)
    assert len(follow) == len(pairs)
    groups = []
    while follow:
        start = at = next(iter(follow))
        loop = []
        while at in follow:
            loop.append(at)
            at = follow.pop(at)
        assert at == start
        groups.append(np.asarray(loop))
    assert len(groups) == 2
    return sorted(groups, key=lambda i: np.linalg.norm(v[i, 1:] - CENTER, axis=1).mean())


def stitch(points, ring, dest):
    """Join a nonuniform section of the imported arm to a regular one."""
    y, z = (points[ring, 1:] - CENTER - [0.002, -0.004]).T
    phi = np.arctan2(-y * 38, z * 35)
    # Align the first pair, then advance the nearer edge midpoint.
    j = int(np.argmin(abs(phi)))
    order = np.roll(np.arange(len(ring)), -j)
    if np.diff(np.unwrap(phi[order])).sum() < 0:
        order = np.r_[order[:1], order[:0:-1]]
    t = np.unwrap(phi[order])

    lower = ring[order]
    mid = 0.5 * (t + np.r_[t[1:], t[0] + 2 * np.pi])
    a = b = 0
    while a < len(lower) or b < COUNT:
        x = lower[a % len(lower)]
        y = dest + b % COUNT
        if a < len(lower) and (b == COUNT or mid[a] < (b + 0.5) * 2 * np.pi / COUNT):
            a += 1
            yield x, lower[a % len(lower)], y
        else:
            b += 1
            yield x, dest + b % COUNT, y


def join(a, f, keys, sex):
    v = a["POSITION"]
    faces = [f[np.max(abs(v[f, 0]), axis=1) < END]]
    pieces = []
    size = len(v)
    for sign, side in [(1, "l"), (-1, "r")]:
        inner, outer = boundary(v, f, sign)
        bones, edge, normals, mix, uv = wrist(sex, side)
        assert keys == bones
        lower = keys.index("lowerarm_" + side)
        # Roll the hidden second layer inward, without crossing the wrist.
        stop = size
        cap = np.array([[sign * 0.608, *CENTER]])
        wall = list(zip(inner, np.roll(inner, 1), [stop] * len(inner)))
        faces.append(np.asarray(wall))
        size += 1
        # Shape the lateral bulge, taper into the wrist, and follow the
        # slant toward the thumb. Cross sections are in millimeters.
        angle = np.arange(COUNT) * 2 * np.pi / COUNT
        coord = np.column_stack((-np.sin(angle), np.cos(angle)))
        rows = [
            (589, 35, 38, 2, -4),
            (611, 33.5, 36.5, 1, -4),
            (634, 31.2, 34.8, 0, -3.5),
            (655, 29.3, 33.5, -0.5, -3),
            (674, 27.8, 32.7, -1, -2),
            (691, 26.7, 32.1, -1.7, -1),
            (704, 25.5, 31.2, -1.8, 0),
        ]
        strip = []
        for x, ry, rz, dy, dz in rows:
            yz = (coord * [ry, rz] + [dy, dz]) / 1000
            p = np.column_stack((np.full(COUNT, sign * x / 1000), yz + CENTER))
            # Move the last rows toward the matching asymmetric wrist.
            g = np.clip((x - 632) / 80, 0, 1)
            aim = edge[:, 1:] - coord * [0.024, 0.030]
            p[:, 1:] += g * (aim - CENTER)
            strip.append(p)
        strip.append(edge)
        tris = list(stitch(v, outer, size))
        for i in range(len(strip) - 1):
            for j in range(COUNT):
                first = size + i * COUNT + j
                after = size + i * COUNT + (j + 1) % COUNT
                tris += [(first, after, first + COUNT), (after, after + COUNT, first + COUNT)]
        tri = np.array(tris)
        faces.append(tri if sign > 0 else tri[:, ::-1])
        points = np.vstack([cap, *strip])
        weights = np.zeros((len(points), len(keys)))
        weights[:, lower] = 1
        for i, amount in enumerate([0.023, 0.10, 0.38, 1.0]):
            section = slice(len(points) - (4 - i) * COUNT, len(points) - (3 - i) * COUNT)
            weights[section] = weights[section] * (1 - amount) + mix * amount
        joints = np.argsort(-weights, axis=1, kind="stable")[:, :4]
        midpoint = uv.mean(0)
        # Reuse the wrist swatch across the whole forearm. A UV bridge
        # between the two separate atlas patches would cross face texels.
        tex = np.broadcast_to(midpoint, (len(points), 2)).copy()
        for i in range(len(strip)):
            tex[1 + i * COUNT : 1 + (i + 1) * COUNT] = midpoint + (uv - midpoint) * (
                (i + 1) / len(strip)
            )
        normal = np.zeros_like(points)
        normal[-COUNT:] = normals
        pieces.append(
            dict(
                POSITION=points,
                NORMAL=normal,
                TEXCOORD_0=tex,
                JOINTS_0=joints,
                WEIGHTS_0=np.take_along_axis(weights, joints, axis=1),
            )
        )
        size += len(points) - 1
    out = {
        key: np.vstack([values, *(part[key] for part in pieces)]).astype(values.dtype)
        for key, values in a.items()
    }
    swatch = out["TEXCOORD_0"][: len(v)]
    # The sleeveless top exposes more of the atlas than the rolled
    # sleeves. Normalize each span before placing it on the skin patch.
    span = np.maximum(np.ptp(swatch, axis=0), 1e-6)
    swatch[:] = midpoint + 0.004 * ((swatch - swatch.min(0)) / span - 0.5)
    assert out["TEXCOORD_0"].min() >= 0.0 and out["TEXCOORD_0"].max() <= 1.0
    assert size < 65536
    p = out["POSITION"].astype(float)
    F = np.vstack(faces).astype(int)
    new = np.vstack(faces[1:])
    # Check the outward facing of every visible triangle on the new bands.
    skin = new[(np.linalg.norm(p[new, 1:] - CENTER, axis=2) > 0.016).all(1)]
    x, y, z = p[skin].transpose(1, 0, 2)
    outward = ((x + y + z) / 3)[:, 1:] - CENTER
    assert np.all((np.cross(y - x, z - x)[:, 1:] * outward).sum(1) > 0)
    x, y, z = p[F].transpose(1, 0, 2)
    normal = np.zeros_like(p)
    np.add.at(normal, F, np.cross(y - x, z - x)[:, None])
    touched = np.unique(new)
    idx = touched[(touched < len(v)) | (np.linalg.norm(out["NORMAL"][touched], axis=1) < 0.5)]
    out["NORMAL"][idx] = unit(normal[idx])
    return out, F.astype(f.dtype)
