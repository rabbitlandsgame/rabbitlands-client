"""Refit the two existing Human Acolyte Hood jewels without moving their settings.

Pass an original fitted hood GLB and a new stage path. The original variants
are in the client at 25fc16ae, under assets/actors/native/equipment/variants/
human_{male,female}/arcane_ethereal_circlet_07.glb relative to godot-client.
"""

import argparse
import hashlib
from pathlib import Path

import numpy as np

from equipment_authoring import accessor_array, read_glb


# The two fitted hoods have the same facet layout, with different coordinates.
# Identify the complete island including split UV and hard-normal copies.
ORIGINALS = {
    "e1e5e4aca2887bdb898ed4a64b5f17e22ec1b66214efe01ec1fb1ce33f3ef11c",
    "1728e69afb1d1c8b5dc997ebaf84d3ba62e5f1f05df33b64aac5097769cb505e",
}
JEWEL = np.r_[899:910, 1382:1386, 1841]


def fit(source: Path, output: Path) -> None:
    raw = source.read_bytes()
    if hashlib.sha256(raw).hexdigest() not in ORIGINALS:
        raise ValueError("Expected an original Human Acolyte Hood")
    doc, binary = read_glb(source)
    data = bytearray(binary)
    primitive = doc["meshes"][0]["primitives"][0]
    attrs = primitive["attributes"]
    points = accessor_array(doc, data, attrs["POSITION"])
    normals = accessor_array(doc, data, attrs["NORMAL"])
    faces = accessor_array(doc, data, primitive["indices"]).reshape(-1, 3)
    selected = np.isin(faces, JEWEL)
    if not np.array_equal(selected.any(axis=1), selected.all(axis=1)):
        raise ValueError("Jewel shares a face with the hood")
    # Retain the two top corners at the link. The old point extends as far
    # as the lips. Center it under the link, ending just between the brows.
    # Keep the pentagonal girdle's width and slight hand-cut tilt. Flatten
    # its back to clear the bridge at the extremes of the facial controls.
    gem = points[JEWEL].copy()
    top = gem[:, 1].max()
    link = np.unique(gem[gem[:, 1] > top - 0.002], axis=0).mean(axis=0)
    tip = gem[:, 1] < top - 0.05
    girdle = ~tip & (gem[:, 1] < top - 0.002)
    middle = np.unique(gem[girdle], axis=0).mean(axis=0)
    gem[girdle] = link + [0, -0.012, 0.0042] + (gem[girdle] - middle) * [1.0, 1.0, 0.75]
    gem[tip] = link + [0, -0.026, 0.006]
    points[JEWEL] = gem
    bounds = doc["accessors"][attrs["POSITION"]]
    if np.any(gem < bounds["min"]) or np.any(gem > bounds["max"]):
        raise ValueError("New pendant exceeds the hood bounds")

    # Area-weighted normals within the original smoothing groups. Touch only
    # these records in the original buffer, preserving all other bytes.
    triangles = faces[selected.all(axis=1)]
    a, b, c = points[triangles].transpose(1, 0, 2)
    normal = np.cross(b - a, c - a)
    summed = np.zeros_like(normals)
    for corner in triangles.T:
        np.add.at(summed, corner, normal)
    lengths = np.linalg.norm(summed[JEWEL], axis=1)
    if np.any(lengths < 1e-9):
        raise ValueError("Degenerate jewel normal")
    normals[JEWEL] = summed[JEWEL] / lengths[:, None]
    if not raw.endswith(binary):
        raise ValueError("Unexpected GLB layout")
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("xb") as result:
        result.write(raw[: -len(binary)])
        result.write(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    fit(args.source, args.output)
