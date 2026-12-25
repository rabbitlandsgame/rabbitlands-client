"""Assign the existing automaton's 84 metal and crystal pieces to rigid joints.

Run fit_automaton_skin.py OUTPUT.json with NumPy and SciPy. IDs refer to
connected components ordered by first welded point in x, y, z order.
"""
import argparse
import hashlib
import json
from pathlib import Path

import fit_mount_skins as fit
import numpy as np
from scipy import sparse
from shrink_actor_textures import read_glb, view_bytes

POSITIONS = "9a9cbe49c9efbdd640278fbc7d9507049de07d925aa353d0c14e0ffc4f720653"
# Tips are support markers and do not deform the metal.
BIND = {
    "case": [14, 20, 23, 24, 26, 29, 30, 31, 37, 41, 42, 43, 45, 54, 55, 56, 57, 60, 62, 65, 68],
    "collar": [44, 47, 48, 49, 58],
    "meridian": [18, 25, 27, 28, 38, 39],
    "axis": [46, 52, 53],
    "orb": [33, 34, 35, 36],
    "hoop": [5, 11, 15, 50, 51, 76, 80],
    "shard_r": [0, 1],
    "shard_l": [82, 83],
    "fore_r": [21, 32, 40],
    "pad_fore_r": [16, 17, 19],
    "tip_fore_r": [],
    "mid_r": [4, 6, 12],
    "pad_mid_r": [2, 3],
    "tip_mid_r": [],
    "hind_r": [9, 13, 22],
    "pad_hind_r": [7, 8, 10],
    "tip_hind_r": [],
    "fore_l": [59, 61, 64],
    "pad_fore_l": [63, 66, 70],
    "tip_fore_l": [],
    "mid_l": [72, 74, 79],
    "pad_mid_l": [78, 81],
    "tip_mid_l": [],
    "hind_l": [67, 69, 73],
    "pad_hind_l": [71, 75, 77],
    "tip_hind_l": [],
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    model = Path(__file__).resolve().parents[1] / "assets/actors/native/creatures/arcane_crystal_automaton.glb"
    doc, blob = read_glb(model)
    part = doc["meshes"][0]["primitives"][0]

    def get(index, fmt):
        entry = doc["accessors"][index]
        buf = view_bytes(doc, blob, entry["bufferView"])
        return np.frombuffer(buf, fmt, offset=entry.get("byteOffset", 0))

    points = get(part["attributes"]["POSITION"], "<f4").reshape(-1, 3)
    if hashlib.sha256(points.tobytes()).hexdigest() != POSITIONS:
        raise ValueError("The automaton changed. Inspect its component assignments.")
    triangles = get(part["indices"], "<u2").reshape(-1, 3)
    unique, indices = np.unique(points.round(5), axis=0, return_inverse=True)
    faces = indices.ravel()[triangles]
    links = np.concatenate([faces[:, [i, (i + 1) % 3]] for i in range(3)])
    graph = sparse.csr_matrix((np.ones(len(links)), links.T), shape=(len(unique), len(unique)))
    count, parts = sparse.csgraph.connected_components(graph, directed=False)
    assert count == 84 and sorted(p for group in BIND.values() for p in group) == list(range(count))
    mapping = np.empty(count, int)
    for bind, members in enumerate(BIND.values()):
        mapping[members] = bind
    joint = mapping[parts[indices.ravel()]]
    assert (joint[triangles] == joint[triangles[:, :1]]).all()
    joints = np.zeros((len(points), 4), int)
    weights = np.zeros_like(joints, float)
    joints[:, 0] = joint
    weights[:, 0] = 1.
    row, _ = fit.records(points, joints, weights, np.arange(len(points)), joints, weights, list(BIND), prune=-1)
    args.output.write_text(json.dumps(row, indent=2) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
