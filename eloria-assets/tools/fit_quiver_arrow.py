"""Fit the seated arrow from the Basic Quiver and the Militia Short Spear's point.

Supply a new GLB destination. All three islands retain the source topology
and UVs. Sample the two painted materials at their UV corners to share a
single surface on the bow and in flight, without two additional atlases.
"""

import argparse
import hashlib
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

import equipment_authoring as ea


REPO = Path(__file__).resolve().parents[2]
QUIVER = REPO / "eloria-assets/source/quivers/rl-quiver-basic.glb"
SPEAR = REPO / "godot-client/assets/actors/native/equipment/militia_short_spear.glb"


def imported(path, expected):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f"Unexpected source {path.name}")
    doc, data = ea.read_glb(path)
    part = doc["meshes"][0]["primitives"][0]
    attrs = {k: ea.accessor_array(doc, data, a) for k, a in part["attributes"].items()}
    faces = ea.accessor_array(doc, data, part["indices"]).reshape(-1, 3)
    # Weld only to identify complete islands. UV and hard edge splits are
    # still present in the export.
    _, weld = np.unique(attrs["POSITION"].round(5), axis=0, return_inverse=True)
    weld = weld.ravel()
    edges = weld[faces][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    graph = coo_matrix((np.ones(len(edges)), edges.T), shape=(weld.max() + 1,) * 2)
    _, groups = connected_components(graph, directed=False)
    islands = groups[weld]
    view = doc["bufferViews"][doc["images"][0]["bufferView"]]
    start = view.get("byteOffset", 0)
    with Image.open(BytesIO(data[start : start + view["byteLength"]])) as img:
        pixels = np.asarray(img.convert("RGB"))
    uv = attrs["TEXCOORD_0"]
    x, y = np.rint(uv * [pixels.shape[1] - 1, pixels.shape[0] - 1]).astype(int).T
    srgb = pixels[y, x] / 255.0
    attrs["COLOR_0"] = np.where(srgb <= 0.04045, srgb / 12.92, ((srgb + 0.055) / 1.055) ** 2.4)

    def island(corner, count):
        select = islands == islands[corner]
        triangles = faces[select[faces[:, 0]]]
        if select.sum() != count or not select[triangles].all():
            raise ValueError("Incomplete island")
        new = np.cumsum(select) - 1
        return {key: val[select] for key, val in attrs.items()}, new[triangles]

    return island


def fit(target):
    if target.exists():
        raise FileExistsError(target)
    quiver = imported(QUIVER, "4339558d97cb525ece8ba9858a3fccda5673411bd26fd2293dcf62d912c15371")
    spear = imported(SPEAR, "27f75abf41b1691cf62ac85458b8b10028a899d120ff94269f49d3298e968f5e")
    shaft, feather, tip = quiver(145, 127), quiver(307, 126), spear(44, 263)
    # This seated shaft has two rings, with its nock on the upper one.
    # Its feather's broad axis becomes the fin plane in flight (-Z).
    wood = shaft[0]["POSITION"].astype(float)
    end = wood[wood[:, 1] > 0].mean(0)
    axis = end - wood[wood[:, 1] < 0].mean(0)
    axis /= np.linalg.norm(axis)
    fin = feather[0]["POSITION"].astype(float) - end
    across = np.linalg.svd(fin - np.outer(fin @ axis, axis), full_matrices=False)[2][0]
    if across[0] < 0:
        across *= -1
    frame = np.stack((np.cross(across, axis), across, axis), axis=1)
    parts = []
    faces = []

    def place(piece, origin, basis, scale, offset):
        attrs, triangles = piece
        matrix = basis * scale
        if np.linalg.det(matrix) <= 0:
            raise ValueError("Reflected island")
        attrs["POSITION"] = (attrs["POSITION"] - origin) @ matrix + offset
        ns = attrs["NORMAL"] @ np.linalg.inv(matrix).T
        attrs["NORMAL"] = ns / np.linalg.norm(ns, axis=1, keepdims=True)
        faces.append(triangles + sum(len(p["POSITION"]) for p in parts))
        parts.append(attrs)

    lengths = (wood - end) @ axis
    factor = 0.754 / np.ptp(lengths)
    place(shaft, end, frame, [0.69, 0.69, factor], [0, 0, -factor * lengths.max()])
    # Narrow the nocking end between the drawing fingers. Blend back
    # to the original shaft before the vane, carrying the normals with it.
    wood = parts[0]["POSITION"]
    normals = parts[0]["NORMAL"]
    t = np.clip((wood[:, 2] + 0.044) / 0.021, 0.0, 1.0)
    reduction = 0.20 / 0.69
    scale = 1.0 - reduction * t * t * (3.0 - 2.0 * t)
    slope = -reduction * 6.0 * t * (1.0 - t) / 0.021
    normals[:, :2] /= scale[:, None]
    normals[:, 2] -= slope * np.sum(wood[:, :2] * normals[:, :2], axis=1)
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    wood[:, :2] *= scale[:, None]
    place(feather, end, frame, [0.50, 0.42, 0.64], [0, 0, -0.068])
    # The ferrule sits over the last 12 mm of wood.
    blade = tip[0]["POSITION"]
    place(
        tip,
        [0, blade[:, 1].min(), 0],
        np.array([[0, 1, 0], [0, 0, -1], [-1, 0, 0]]),
        [0.235, 0.084 / np.ptp(blade[:, 1]), 0.192],
        [0, 0, -0.742],
    )
    out = ea.EquipmentGLB("Rabbit Lands imported quiver and spear fit")
    attrs = {}
    for key in ("POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0"):
        values = np.vstack([p[key] for p in parts]).astype("<f4")
        if not np.isfinite(values).all():
            raise ValueError(f"Non-finite {key}")
        attrs[key] = out.accessor(values, f"VEC{values.shape[1]}", target=34962, bounds=key == "POSITION")
    indices = out.accessor(np.vstack(faces).astype("<u2").ravel(), "SCALAR", target=34963)
    out.doc["materials"].append(
        {
            "name": "Ash, feather and steel",
            "doubleSided": True,
            "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.68},
        }
    )
    out.doc["meshes"].append(
        {"name": "FletchedArrow", "primitives": [{"attributes": attrs, "indices": indices, "material": 0}]}
    )
    out.doc["nodes"].append({"name": "FletchedArrow", "mesh": 0})
    out.doc["scenes"][0]["nodes"].append(0)
    out.write(target)
    print(target.name, [len(f) for f in faces], hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path)
    fit(parser.parse_args().target)
