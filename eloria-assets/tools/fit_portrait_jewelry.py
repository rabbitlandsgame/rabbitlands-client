"""Fit the imported shield inlay and rivet to the head's jewelry sockets.

Only connected, existing parts are retained. The source GLBs and the
equipment registry stay unchanged. Coordinates are normalized here so the
actor can use the same mesh on the two ear sizes, both sexes and every LOD.
"""
import json
from pathlib import Path

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

from equipment_authoring import accessor_array, read_glb

GAME = Path(__file__).resolve().parents[2] / "godot-client"
SOURCE = GAME / "assets/actors/native/equipment"
TARGET = GAME / "data/actors/portrait_jewelry.json"


def extract(name: str, centre, count: int, diameter) -> dict:
    doc, binary = read_glb(SOURCE / name)
    primitive = doc["meshes"][0]["primitives"][0]
    vertices = accessor_array(doc, binary, primitive["attributes"]["POSITION"])
    triangles = accessor_array(doc, binary, primitive["indices"]).reshape((-1, 3))
    # Join duplicate UV seams for a smooth, seamless metal cast.
    pts, ids = np.unique(vertices.round(5), axis=0, return_inverse=True)
    faces = ids.reshape(-1)[triangles]
    edges = np.vstack([faces[:, (0, 1)], faces[:, (1, 2)], faces[:, (2, 0)]])
    graph = coo_matrix((np.ones(len(edges)), tuple(edges.T)), shape=(len(pts), len(pts)))
    _, components = connected_components(graph, directed=False)
    candidates = []
    for part in np.unique(components):
        piece = faces[components[faces[:, 0]] == part]
        if len(piece) != count:
            continue
        indices = np.unique(piece)
        points = pts[indices].astype(np.float64)
        middle = (points.min(0) + points.max(0)) * 0.5
        if np.max(np.abs(middle - centre)) > 0.001:
            continue
        size = np.ptp(points, axis=0)
        if not np.allclose(size, diameter, atol=0.0006):
            continue
        points = (points - middle) / size
        # glTF uses CCW triangles. Godot looks at clockwise front faces.
        triangles = np.searchsorted(indices, piece[:, [0, 2, 1]])
        candidates.append({"source": name, "points": points.round(5).tolist(),
                           "indices": triangles.ravel().tolist()})
    if len(candidates) != 1:
        raise ValueError(f"Expected a single matching inlay in {name}, got {len(candidates)}")
    return candidates[0]


if __name__ == "__main__":
    parts = {
        "ring": extract("norman_kite_shield.glb", (0, 0.0335, 0.034), 276, (0.0432, 0.0444, 0.0046)),
        "stud": extract("parrying_buckler.glb", (-0.0651, 0.0015, 0.03655), 32, (0.0182, 0.0182, 0.0106)),
    }
    TARGET.write_text(json.dumps(parts, separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")
