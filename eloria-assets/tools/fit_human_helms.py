"""Fit the eye openings, faceplates and ear space of existing Human helms.

The source is assets/actors/native/equipment/variants from 25fc16ae. Use a
fresh staging directory. The stage contains only the affected GLBs at the
same relative paths. Textures stay external at their original URIs.
"""

import argparse
import hashlib
from pathlib import Path
import numpy as np
import equipment_authoring as ea

FILES = {
    113: "arcane_ethereal_circlet_05",
    127: "legendary_eloria_helm_03",
    131: "legendary_eloria_helm_07",
    134: "militia_helmet_02",
    137: "militia_helmet_05",
    **{140 + i: f"knightly_headgear_{i:02d}" for i in (1, 2, 3, 4, 8)},
}
SOURCE_SHA256 = "3734bedcaf632dfe76dd73b2c560a577f58c1156d25d98bad69fa11aeaf68782"
# Canonical equipment sockets in meters relative to the Head joint.
SOCKETS = {
    "male": [-0.0003285333513616804, 0.03865753503758951, -0.024350251905341333],
    "female": [0.001361720264017653, 0.035942543468070465, -0.013917721710820383],
}
# Male and female in mm. Ear relief, forward clearance, existing slit
# center and extra height on either side. The coif needs no slit adjustment.
FITS = {
    113: ((0, 0, 90, 1), (0, 0, 82, 1)),
    127: ((6, 23, 91, 3), (0, 2, 82, 3)),
    131: ((10, 17, 73, 2), (7, 10, 71, 3)),
    137: ((13, 0, 0, 0), (10, 0, 0, 0)),
    141: ((18, 11, 71, 6), (14, 11, 63, 6)),
    142: ((17, 1, 95, 4), (13, 4, 87, 4)),
    143: ((9, 26, 97, 6), (11, 12, 91, 6)),
    144: ((9, 0, 63, 0), (4, 0, 57, 0)),
    148: ((0, 0, 90, 1), (0, 0, 83, 1)),
}


def smooth(start, end, x):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def offset(points, which, sex):
    side, depth, slit, widen = FITS[which][sex == "female"]
    x, y, z = points.T * 1000.0
    # Open the shell around the pinna. Taper to zero at the brim,
    # crown and rear so a coif's drape still meets its original collar.
    ear = smooth(5, 64, abs(x)) * smooth(-155, -78, z) * smooth(90, 8, z)
    ear *= smooth(-86, 19, y) * smooth(184, 105, y)
    dx = side * ear * np.sign(x)
    # Carry the whole front together from chin to brow; keep the top of
    # the dome and the neck collar where they were.
    front = smooth(-44, 40, z) * smooth(-130, -27, y) * smooth(197, 103, y)
    dz = depth * front
    target = 67 if sex == "female" else 75
    dy = (target - slit + widen * np.tanh((y - slit) * 0.16)) * front if slit else np.zeros_like(y)
    return points + np.column_stack([dx, dy, dz]) * 0.001


def nasal_guard(points, normals, triangles, sex):
    """Taper the Leather Helm's nasal over the bridge and clear the nose tip."""
    xyz = points.astype(float) + SOCKETS[sex]
    # Follow just the metal, including the bevel and all UV seams. The
    # leather cap, ear flaps, edge rivets and socket keep their placement.
    _, weld = np.unique(points.round(6), axis=0, return_inverse=True)
    weld = weld.ravel()
    faces = weld[triangles]
    x, y, z = xyz.T
    selected = np.unique(weld[(abs(x) < 0.020) & (z > 0.090) & (y < 0.06)])
    while True:
        linked = np.unique(faces[np.isin(faces, selected).any(axis=1)])
        if np.array_equal(linked, selected):
            break
        selected = linked
    mask = np.isin(weld, selected)
    if mask.sum() != 58:
        raise ValueError("Expected the original Leather Helm nose guard")

    p = xyz[mask]
    base, shoulder = (0.060, 0.117) if sex == "male" else (0.057, 0.113)
    tip = p[:, 1].min()
    # The lower corners share the new tilt. Keep the thickened
    # edge and carry the ridge into the forehead plate.
    lower = p[:, 1] < 0.080
    change = np.eye(3)
    change[1, 1] = (shoulder - base) / (shoulder - tip)
    change[2, 1] = 0.011 / (shoulder - tip)
    p[lower, 1:] = (p[lower, 1:] - [shoulder, 0]) @ change[1:, 1:].T + [shoulder, 0]
    narrowing = np.where(lower, 0.57, 0.73)
    p[:, 0] = (p[:, 0] - SOCKETS[sex][0]) * narrowing
    n = normals[mask].astype(float)
    n[lower] = n[lower] @ np.linalg.inv(change)
    n[:, 0] /= narrowing
    normals[mask] = n / np.linalg.norm(n, axis=1, keepdims=True)
    points[mask] = p - SOCKETS[sex]


def remap(points, normals, which, sex):
    p = points.astype(float) + SOCKETS[sex]
    step = 0.00001
    derivatives = np.stack(
        [(offset(p + d, which, sex) - offset(p - d, which, sex)) / (2 * step) for d in np.eye(3) * step],
        axis=1,
    )
    if np.min(np.linalg.det(derivatives)) <= 0:
        raise ValueError("Inside-out shell")
    n = np.linalg.solve(derivatives, normals[:, :, None])[:, :, 0]
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    return offset(p, which, sex) - SOCKETS[sex], n


def reconnect_collar(doc, data, other):
    # Both Sallets have identical vertex order, UVs and rivets. The male
    # mesh is missing the index range for the plate the rivets sit on.
    # Use only the matching connectivity. Positions stay the male fit.
    ref, blob = ea.read_glb(other)
    p = doc["meshes"][0]["primitives"][0]
    q = ref["meshes"][0]["primitives"][0]
    uv = ea.accessor_array(doc, data, p["attributes"]["TEXCOORD_0"])
    other_uv = ea.accessor_array(ref, blob, q["attributes"]["TEXCOORD_0"])
    faces = ea.accessor_array(doc, data, p["indices"]).reshape(-1, 3)
    whole = ea.accessor_array(ref, blob, q["indices"]).reshape(-1, 3)
    missing = set(map(tuple, whole)) - set(map(tuple, faces))
    if not np.array_equal(uv, other_uv) or len(missing) != 303 or len(whole) != len(faces) + 303:
        raise ValueError("The Sallet topology has changed")
    if np.intersect1d(faces, np.array(list(missing))).size:
        raise ValueError("The collar no longer has its own island")
    indices = doc["accessors"][p["indices"]]
    view = doc["bufferViews"][indices["bufferView"]]
    if view["byteOffset"] + view["byteLength"] != len(data) or whole.dtype != faces.dtype:
        raise ValueError("Unexpected Sallet index buffer")
    indices["count"] = whole.size
    view["byteLength"] = whole.nbytes
    return data[: view["byteOffset"]] + whole.tobytes()


def fit(source: Path, stage: Path) -> None:
    if stage.exists():
        raise FileExistsError(stage)
    files = {
        (i, sex): Path("human_" + sex) / (name + ".glb") for i, name in FILES.items() for sex in SOCKETS
    }
    digest = hashlib.sha256()
    for path in files.values():
        digest.update((source / path).read_bytes())
    if digest.hexdigest() != SOURCE_SHA256:
        raise ValueError("Expected the original fitted Human helm variants")
    for (which, sex), path in files.items():
        doc, binary = ea.read_glb(source / path)
        data = bytearray(binary[: doc["buffers"][0]["byteLength"]])
        if which == 144 and sex == "male":
            data = reconnect_collar(doc, data, source / files[144, "female"])
        p = doc["meshes"][0]["primitives"][0]
        attrs = p["attributes"]
        points = ea.accessor_array(doc, data, attrs["POSITION"])
        normals = ea.accessor_array(doc, data, attrs["NORMAL"])
        triangles = ea.accessor_array(doc, data, p["indices"]).reshape(-1, 3)

        def area(v):
            a, b, c = v[triangles].transpose(1, 0, 2)
            return np.cross(b - a, c - a)

        before = area(points)
        if which == 134:
            nasal_guard(points, normals, triangles, sex)
        else:
            points[:], normals[:] = remap(points, normals, which, sex)
        if np.any(np.sum(area(points) * before, axis=1) < 0):
            raise ValueError(f"A triangle flipped in {path}")
        acc = doc["accessors"][attrs["POSITION"]]
        acc["min"] = points.min(axis=0).tolist()
        acc["max"] = points.max(axis=0).tolist()
        out = ea.EquipmentGLB()
        out.doc = doc
        out.binary = data
        out.write(stage / path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("stage", type=Path)
    args = parser.parse_args()
    fit(args.source, args.stage)
