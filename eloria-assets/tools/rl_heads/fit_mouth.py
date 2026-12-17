"""Refit the two existing Human mouth meshes at talking detail levels.

Adjust the crowns and soft tissue in rl_mouth and the separate UV island
lining the mouth on rl_skin. Leave the lip seam and outer face intact. Keep
all topology, skin bindings, materials and original expression names.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import sys

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

sys.path.insert(0, str(Path(__file__).resolve().parent / "hair"))
import rlglb

# Already fitted to the corrected neck weights. Refuse other input because
# the reference heights, jaw pivots and proxy component counts are specific.
SOURCES = {
    "female": "f767679b773ed68071f0ad70d37cc17a7690425ef866707e52b96bfe1c7b76f6",
    "male": "6b3549331bacbb7ba1664f569b34a9babd57dd93b14345f627a9791231c53619",
}


def store(doc, edits, index, rows):
    """Rewrite an existing float attribute or sparse blend shape."""
    spec = doc["accessors"][index]
    x = np.asarray(rows, dtype="<f4")
    assert len(x) == spec["count"] and spec["componentType"] == 5126
    assert x.shape[1] == int(spec["type"][-1]) and np.isfinite(x).all()
    if "min" in spec:
        spec["min"] = x.min(0).tolist()
        spec["max"] = x.max(0).tolist()
    if "sparse" in spec:
        sparse = spec["sparse"]
        indices = np.flatnonzero(np.any(x, axis=1))
        assert len(indices) and sparse["indices"]["componentType"] == 5125
        sparse["count"] = len(indices)
        edits[sparse["indices"]["bufferView"]] = indices.astype("<u4").tobytes()
        edits[sparse["values"]["bufferView"]] = x[indices].tobytes()
    else:
        edits[spec["bufferView"]] = x.tobytes()


def write(path, doc, source, edits):
    """Repack just the modified buffer views. Keep all other bytes intact."""
    data = bytearray()
    for i, view in enumerate(doc["bufferViews"]):
        start = view.get("byteOffset", 0)
        payload = edits.get(i, source[start:start + view["byteLength"]])
        view.update(byteOffset=len(data), byteLength=len(payload))
        data.extend(payload)
        data.extend(bytes(-len(data) % 4))
    doc["buffers"][0]["byteLength"] = len(data)
    meta = json.dumps(doc, separators=(",", ":")).encode()
    meta += b" " * (-len(meta) % 4)
    path.write_bytes(struct.pack("<4s4I", b"glTF", 2, 28 + len(meta) + len(data), len(meta), 0x4E4F534A)
                     + meta + struct.pack("<I4s", len(data), b"BIN\0") + data)


def components(points, faces):
    # Weld only while finding the separate crowns, tongue and gums.
    ids = np.unique(points.round(4), axis=0, return_inverse=True)[1].ravel()
    welded = ids[faces]
    graph = coo_matrix((np.ones(faces.size), (welded.ravel(), np.roll(welded, 1, axis=1).ravel())),
                       shape=(int(welded.max()) + 1,) * 2)
    count, labels = connected_components(graph, directed=False)
    return [labels[ids] == i for i in range(count)]


def fade(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(v):
    return v / np.maximum(1e-10, np.linalg.norm(v, axis=-1, keepdims=True))


def align(v, n, color, faces, old, sex, lod):
    # Coordinates in millimeters, measured from 1.5 m in the rest pose.
    female = sex == "female"
    height, front = (70, 76) if female else (78.5, 70.6)
    pivot = np.array([0, height + 19, -5])
    angle = 0.437 if female else 0.411
    c, s = np.cos(angle), np.sin(angle)
    rotation = np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    tongue = color[:, 1] < 0.5
    gum = np.zeros(len(v), bool)
    upper = np.zeros(len(v), bool)
    lower = np.zeros(len(v), bool)
    parts = components(v, faces)
    assert len(parts) == 34 - lod
    for mask in parts:
        if mask.sum() > 300:
            gum |= mask
        elif not tongue[mask].any():
            fixed = old[mask, 1].mean() > -4
            if fixed:
                upper |= mask
            else:
                lower |= mask
            center = v[mask].mean(0)
            # Ease the flat facets on the front teeth into their arch.
            if abs(center[0]) < 20:
                v[mask, 0] = center[0] + (v[mask, 0] - center[0]) * 1.12
                if fixed:
                    # Keep a subtle curve and close the gingival gaps.
                    t = fade(height + 3, height + 10, v[mask, 1])
                    v[mask, 0] += t * (v[mask, 0] - center[0]) * 0.23
                    v[mask, 2] += t * 1.55
                    v[mask, 1] += t * 1.4

                radial = unit(np.c_[v[mask, 0] * 0.7, (v[mask, 1] - center[1]) * 0.5,
                                    v[mask, 2] - front + 18])
                n[mask] = unit(n[mask] * 0.40 + radial * 0.60)
    assert (upper | lower | tongue | gum).all()
    # An overbite at the lip line, tapering toward the back teeth.
    exposure = fade(front - 33, front - 7, v[:, 2])
    v[:, 1] -= (4.3 if female else 3.9) * exposure
    v[upper, 2] -= (3.7 if female else 3.4) * fade(7, 16, np.abs(v[upper, 0]))
    v[lower, 2] -= 1.9 * exposure[lower]
    v[gum, 2] -= 2.4 * exposure[gum]
    v[gum, 2] -= 4.6 * exposure[gum] * fade(9, 17, np.abs(v[gum, 0]))
    v[tongue, 2] -= 5.0
    v[tongue, 1] -= 4.0 + 4.8 * fade(front - 9, front - 40, v[tongue, 2])
    # Warm ivory in front, deeper tones on the molars and lower row.
    shade = 0.015 + 0.985 * fade(front - 29, front - 2, v[:, 2])
    shade[lower] *= 0.64
    color[:, :3] *= shade[:, None]
    color[gum, :3] = [0.037, 0.007, 0.009] + shade[gum, None] * [0.175, 0.048, 0.044]
    depth = fade(front - 30, front - 7, v[tongue, 2])
    color[tongue, :3] = [0.043, 0.009, 0.014] + depth[:, None] * [0.46, 0.115, 0.121]
    # The maxilla stays with the skull and each lower tooth follows one
    # jaw hinge. Ease the soft tissue either side of the joint.
    weight = np.zeros(len(v))
    weight[lower] = 1.0
    weight[gum] = fade(0, 10, -old[gum, 1])
    weight[tongue] = 0.67
    full = (v - pivot) @ rotation.T + pivot
    travel = (full - v) * weight[:, None]
    turn = unit(n + (n @ rotation.T - n) * weight[:, None]) - n
    turn[weight == 0] = 0
    return travel, turn


def fit_lining(doc, blob, edits, mesh, sex):
    """Clear the inner cheek behind thin lips, even at full jaw travel.

    Only the inside of the mouth moves. Keep both copies of the UV seam,
    every exterior vertex and every identity offset bit-for-bit intact.
    """
    from scipy.spatial import cKDTree

    skin = mesh["primitives"][0]
    assert doc["materials"][skin["material"]]["name"] == "rl_skin"
    pos = skin["attributes"]["POSITION"]
    uv = rlglb.accessor(doc, blob, skin["attributes"]["TEXCOORD_0"])
    p = rlglb.accessor(doc, blob, pos)
    v = (p - [0, 1.5, 0]) * 1000
    a, b = (0.06, 0.21) if sex == "female" else (0, 0.156)
    interior = (uv[:, 0] > a) & (uv[:, 0] < b) & (uv[:, 1] < 0.21)
    exterior = ((uv[:, 0] < 0.745) & (uv[:, 1] > 0.34)) | ((uv[:, 0] > 0.746) & (uv[:, 1] < 0.47))
    gap = cKDTree(v[exterior]).query(v)[0]
    lining = interior & (gap > 0.01)
    # Ease into the original rim over 5 mm. Leave the throat alone.
    weight = np.clip((gap - 0.01) / 5, 0, 1) * np.clip((v[:, 2] - 5) / 34, 0, 1)
    pivot = [0, 70 if sex == "female" else 79, 16]
    p[lining] -= 0.00009 * (v[lining] - pivot) * weight[lining, None]
    store(doc, edits, pos, p)
    # Allow for the jaw narrowing behind the lower lip when open.
    target = skin["targets"][mesh["extras"]["targetNames"].index("ex_jaw_open")]["POSITION"]
    opening = rlglb.accessor(doc, blob, target)
    side = np.clip((np.abs(v[:, 0]) - 12) / 10, 0, 1) * np.clip(-opening[:, 1] / 0.01, 0, 1)
    amount = 0.004 * side * np.clip((gap - 0.1) / 6, 0, 1)
    opening[lining, 0] -= (np.sign(v[:, 0]) * amount)[lining]
    store(doc, edits, target, opening)


def fit(source, output, sex):
    if hashlib.sha256(source.read_bytes()).hexdigest() != SOURCES[sex]:
        raise ValueError(f"Expected the original fitted {sex} head")
    doc, blob = rlglb.read(source)
    edits = {}
    for lod, mesh in enumerate(doc["meshes"][:2]):
        fit_lining(doc, blob, edits, mesh, sex)
        part = next(p for p in mesh["primitives"] if doc["materials"][p["material"]]["name"] == "rl_mouth")
        attrs = part["attributes"]
        jaw = part["targets"][mesh["extras"]["targetNames"].index("ex_jaw_open")]

        def data(index):
            return rlglb.accessor(doc, blob, index).astype(np.float64)

        points = (data(attrs["POSITION"]) - [0, 1.5, 0]) * 1000
        normals = data(attrs["NORMAL"])
        colors = data(attrs["COLOR_0"])
        faces = rlglb.accessor(doc, blob, part["indices"]).astype(int).reshape(-1, 3)
        travel, turn = align(points, normals, colors, faces, data(jaw["POSITION"]) * 1000, sex, lod)
        store(doc, edits, attrs["POSITION"], points / 1000 + [0, 1.5, 0])
        store(doc, edits, attrs["NORMAL"], normals)
        store(doc, edits, attrs["COLOR_0"], colors)
        store(doc, edits, jaw["POSITION"], travel / 1000)
        store(doc, edits, jaw["NORMAL"], turn)
    if output.resolve() == source.resolve():
        raise ValueError("Choose a separate output path")
    write(output, doc, blob, edits)
    print(sex, hashlib.sha256(output.read_bytes()).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("heads", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    if not __debug__:
        parser.error("Run without -O to preserve validation")
    if args.heads.resolve() == args.out.resolve():
        parser.error("Provide a separate review folder")
    args.out.mkdir(exist_ok=True, parents=True)
    for gender in SOURCES:
        name = f"rl_head_{gender}.glb"
        fit(args.heads / name, args.out / name, gender)
