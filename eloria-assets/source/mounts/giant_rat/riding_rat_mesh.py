"""Repair only the recorded riding-rat source and put its feet on the floor.

The vertex, face and seam indices refer to this exact provider revision.
Keep the original texture and UV corners, including the small lip islands.
All geometry operations before place() use millimetres in the source frame.
"""

from hashlib import sha256
import json
import struct

import numpy as np
from scipy import sparse
from scipy.interpolate import CubicSpline
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

SOURCE_SHA256 = "a766bc79f2eeda5dbbba4ab4b865ef40ce68f8c47bac60403b57b64cc96199ec"


def unpack(p):
    raw = p.read_bytes()
    if sha256(raw).hexdigest() != SOURCE_SHA256:
        raise ValueError("Riding rat requires the original neutral GLB, see source.json")
    magic, ver, n, x, tp = struct.unpack_from("<4sIII4s", raw)
    assert magic == b"glTF" and ver == 2 and n == len(raw) and tp == b"JSON"
    y, tp = struct.unpack_from("<I4s", raw, 20 + x)
    assert tp == b"BIN\0" and y + x + 28 == n
    d = json.loads(raw[20 : 20 + x])
    b = raw[28 + x :]
    return d, b


def grab(d, b, idx):
    a = d["accessors"][idx]
    v = d["bufferViews"][a["bufferView"]]
    kind = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
    assert "byteStride" not in v
    offset = a.get("byteOffset", 0) + v.get("byteOffset", 0)
    return np.frombuffer(b, kind, count=a["count"] * width, offset=offset).reshape(-1, width).copy()


def edges(f):
    return np.concatenate([f[:, i : i + 2] for i in [0, 1]] + [f[:, [2, 0]]])


def graph(f):
    sides = edges(f)
    u, inv, c = np.unique(np.sort(sides, axis=1), axis=0, return_inverse=True, return_counts=True)
    inv = inv.ravel()
    rows = np.concatenate([u[:, 0], u[:, 1]])
    cols = np.concatenate([u[:, 1], u[:, 0]])
    s = sparse.csr_matrix((np.ones(len(rows)), (rows, cols)), shape=(f.max() + 1,) * 2)
    _, lab = connected_components(s)
    return u, inv, c, s, lab


def unit(a):
    return a / np.maximum(1e-10, np.linalg.norm(a, axis=-1, keepdims=True))


def norms(p, f):
    t = p[f]
    return np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])


def decompose(p, tri):
    """Separate disconnected fans at a pinched vertex before solving the skin."""
    f = tri.copy()
    counts = np.bincount(f.ravel(), minlength=len(p))
    table = np.argsort(f.ravel(), kind="stable")
    end = counts.cumsum()
    pp = p.tolist()
    for i, (n0, k) in enumerate(zip(counts, end)):
        if n0 == 0:
            continue
        neighbours = table[k - n0 : k] // 3
        touch = f[neighbours]
        touch = touch[touch != i].reshape(-1, 2)
        groups = {}
        for x, y in touch:
            group = groups.get(x, {x}) | groups.get(y, {y})
            groups.update({id1: group for id1 in group})
        if len(groups) == len(next(iter(groups.values()))):
            continue
        seen = set()
        for a, b in touch:
            if a in seen:
                continue
            patch = groups[a]
            use = neighbours[np.isin(touch[:, 0], list(patch))]
            coord = p[i] * 0.88 + p[list(patch)].mean(0) * 0.12
            if not seen:
                pp[i] = coord.tolist()
            else:
                f[use] = np.where(f[use] == i, len(pp), f[use])
                pp.append(coord.tolist())
            seen |= patch
    return np.array(pp), f


def repair(r, fs, tri):
    # Replace a stray inner triangle with the missing triangles under the
    # muzzle, matching each UV to the same island as its adjacent face.
    pad = np.array([[7948, 7972, 8436], [7972, 7973, 8436], [7966, 7948, 8436]])
    u = r.copy()
    F = fs.copy()
    # split between the outside of the chin and the inside of the lip
    top = [15820, 15822, 15824, 15826, 15828, 15830, 15831, 15944, 15946, 15947, 16086]
    cut = [8011, 8066, 8094, 8030]
    u = np.r_[u, u[cut]]
    for j, i in enumerate(cut):
        F[top] = np.where(F[top] == i, j + 8440, F[top])
    u[cut, 1] -= 0.9
    u[8440:, 1] += 1.1
    cap = np.array([[8011, 8030, 8066], [8066, 8030, 8094], [8440, 8441, 8443], [8441, 8442, 8443]])
    UVP = np.array([[10661, 10713, 10733], [10713, 10689, 10733], [10662, 10661, 10733]])
    UVC = np.array(
        [[10646, 10773, 10647], [10852, 10773, 10774], [10642, 10648, 10639], [10648, 10652, 10639]]
    )
    mask = np.arange(len(fs)) != 5751
    faces = np.vstack((F[mask], pad, cap))
    uvid = np.vstack((tri[mask], UVP, UVC))
    _, _, c, ma, lab = graph(faces)
    assert (c == 2).all()
    assert len(np.unique(edges(faces), axis=0)) == 3 * len(faces)
    return u, faces, uvid, ma, lab


def polish(u, ma, ll):
    """Soften the two distorted tufts and the bottom lip without joining shells."""
    out = u.copy()
    xx, yy, zz = u.T
    p = ma.multiply(1 / np.maximum(1, np.diff(ma.indptr))[:, None])

    def smooth(index, n, strength):
        for _ in range(n):
            v = p @ out
            out[index] += strength * (v[index] - out[index])

    # Only smooth at distorted tufts and lower lip. Separate upper and lower lip.
    smooth((xx > 95) & (zz > 261) & (zz < 302) & (yy > 290) & (yy < 321), 3, 0.46)
    smooth((abs(xx - 11) < 10) & (yy > 395) & (yy < 411) & (abs(zz - 344) < 11), 3, 0.53)
    smooth((yy > 286) & (yy < 309) & (abs(xx + 6) < 34) & (zz >= 384) & (zz < 427) & (ll == 0), 3, 0.27)
    return out


def guide(points):
    c = np.asarray(points, dtype=float)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=-1))]
    curve = CubicSpline(s, c, bc_type="natural")
    t = np.linspace(0, s[-1], 1001)
    c = curve(t)
    path = np.r_[0, np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=-1))]
    return CubicSpline(path, c, bc_type="natural"), path[-1]


def trail(points):
    a, l = guide(
        [
            [4, 184, -313],
            [4, 146, -343],
            [4, 113, -370],
            [4, 90, -400],
            [4, 77, -422],
            [3, 70, -452],
            [1, 65, -478],
            [-10, 62, -496],
            [-27, 56, -515],
            [-53, 47, -526],
            [-71, 38, -526],
            [-94, 32, -517],
            [-113, 22, -496],
            [-122, 18, -478],
            [-127, 13, -458],
            [-130, 14, -433],
        ]
    )
    b, k = guide(
        [
            [4, 184, -313],
            [4, 146, -343],
            [4, 113, -370],
            [4, 90, -400],
            [4, 77, -422],
            [4, 70, -452],
            [2, 65, -478],
            [-3, 61, -515],
            [-13, 57, -550],
            [-24, 51, -592],
            [-27, 44, -631],
            [-17, 42, -671],
            [4, 53, -704],
        ]
    )
    t = np.linspace(0, l, 6001)
    use = np.where(points[:, 2] < -305)[0]
    src = points[use]
    _, h = cKDTree(a(t)).query(src)
    u = t[h]
    # Hold the proximal attachment intact, transport original rings through
    # a gentler lateral bend. The final upturn reads clearly side-on.
    v = u + (k - l) * smooth(164, l, u)

    def frame(t):
        z = unit(t)
        x = unit(np.cross(z, [0.0, 1.0, 0.0]))
        y = np.cross(z, x)
        return Rotation.from_matrix(np.stack((x, y, z), axis=2))

    B = frame(b(v, 1)) * frame(a(u, 1)).inv()
    result = points.copy()
    delt = b(v) + B.apply(src - a(u)) - src
    result[use] += smooth(93, 168, u)[:, None] * delt
    s = np.zeros(len(result))
    s[use] = v
    return result, s, b, k


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def place(p):
    u, s, b, k = trail(p)
    X, Y, Z = u.T
    # Center neutral between the shoulders and haunches. Each pad has its own
    # local floor measured on the imported surface.
    shift = np.where(Z > 0, 8.301, np.where(X < 0, 0.488, 0.0))
    dy = (1 - smooth(35, 120, Y)) * shift * smooth(-316, -245, Z)
    v = u.copy()
    v[:, 0] -= 2.1
    v[:, 1] -= dy
    v[:, 2] -= 7
    v *= 0.0041
    return v, s, b, k


def load_mesh(source):
    """Return the repaired neutral body, tail path, topology and painted surface."""
    doc, blob = unpack(source)
    m = doc["meshes"][0]["primitives"][0]
    positions = grab(doc, blob, m["attributes"]["POSITION"])
    uv = grab(doc, blob, m["attributes"]["TEXCOORD_0"])
    points, ix = np.unique(positions, axis=0, return_inverse=True)
    tri = grab(doc, blob, m["indices"]).reshape(-1, 3)
    # Animal left is +X and the snout points along +Z in the mounted skeleton.
    x, y, z = points.astype(float).T * 1000
    native = np.column_stack((-z, y + 222.412, x - 38.0))
    split, reindexed = decompose(native, ix.ravel()[tri])
    neutral, faces, corners, adjacency, parts = repair(split, reindexed, tri)
    shape = place(polish(neutral, adjacency, parts))
    img = doc["bufferViews"][doc["images"][0]["bufferView"]]
    texture = blob[img["byteOffset"] : img["byteOffset"] + img["byteLength"]]
    return shape, faces, corners, adjacency, parts, uv, texture
