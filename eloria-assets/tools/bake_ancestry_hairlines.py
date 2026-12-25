"""Bake the front hairline of existing, fitted ancestry meshes.

Run from the repository with Python, NumPy, SciPy, trimesh and rtree.
Only the JSON lookup is written. No rig, atlas or source GLB is changed.
The in-game reader is godot-client/src/actors/ancestry_hair.gd.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import sys
import zlib
from pathlib import Path

import numpy as np
import trimesh
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).resolve().parent / "tpose_bodies" / "vendor"))
import glbkit as glb  # noqa: E402

CLIENT = Path(__file__).resolve().parents[2] / "godot-client"
ACTORS = CLIENT / "data" / "actors"


def surface(doc, blob, part):
    points = glb.accessor(doc, blob, part["attributes"]["POSITION"])
    indices = glb.accessor(doc, blob, part["indices"]).astype(int).reshape(-1, 3)
    return points * 1000, indices


def head(path):
    """Sample the skull, excluding the independent horns and crest surfaces."""
    doc, blob = glb.read(path)
    meshes = {m["name"]: m["primitives"] for m in doc["meshes"]}
    skin = next(p for p in meshes["body"] if doc["materials"][p["material"]]["name"] == "Race head")
    parts = []
    for primitive in (skin, meshes["scalp"][0], meshes["eyes"][0]):
        points, faces = surface(doc, blob, primitive)
        parts.append(trimesh.Trimesh(points, faces, process=False))
    eyes = parts[-1].bounds[:, 1]
    return trimesh.util.concatenate(parts), int(round(eyes.mean()))


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-10)


def normals(x, faces):
    a, b, c = x[faces].transpose(1, 0, 2)
    return np.cross(b - a, c - a)


def ramp(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return (3 - 2 * t) * t * t


def rim(points, faces):
    # Ignore UV splits and the sub-micron discrepancies at atlas seams.
    _, first, groups = np.unique(points.round(3), axis=0, return_index=True, return_inverse=True)
    triangles = first[groups.reshape(-1)[faces]]
    pairs = np.vstack([triangles[:, [i - 1, i]] for i in range(3)])
    edges, counts = np.unique(np.sort(pairs, axis=1), axis=0, return_counts=True)
    return np.unique(edges[counts == 1])


def clearance(roots, skull, origin):
    rays = unit(roots - origin)
    hits, rows, _ = skull.ray.intersects_location(roots + 20 * rays, -rays, multiple_hits=True)
    gaps = np.full(len(roots), 60.)
    np.minimum.at(gaps, rows, np.sum((roots[rows] - hits) * rays[rows], axis=1))
    gaps[gaps > 40] = 10  # Fitted clearance on either side of small cuts.
    return gaps


def contact(points, faces, skull, origin, short):
    """Measure clearance from the open rim inward along the original scalp radius."""
    roots = points[rim(points, faces)]
    shift = np.clip(clearance(roots, skull, origin) + 1.8, 0, 34)

    # Blend across the forehead and taper away from the open edge. Leave
    # the hanging lengths, lower sideburns, ear tucks and nape free.
    distance, indices = cKDTree(roots).query(points, k=24)
    weights = np.exp(-((distance / 10) ** 2))
    depth = (shift[indices] * weights).sum(axis=1) / np.maximum(weights.sum(axis=1), 1e-20)
    delta = points - origin
    depth *= ramp(np.maximum(31, 2 * depth), 0, distance[:, 0])
    if short:
        # The front lip can stand several millimetres proud even after the
        # innermost row touches. Thin it gently toward the contact edge.
        width = distance[:, 0]
        near = (width < 34) & (delta[:, 2] > 45) & (delta[:, 1] > 15)
        actual = clearance(points[near], skull, origin)
        target = 1.25 + 10 * ramp(0, 33, width[near])
        extra = np.clip(actual - depth[near] - target, 0, .64 * width[near])
        depth[near] += extra * ramp(45, 64, delta[near, 2]) * ramp(34, 22, width[near])
    else:
        # Loose fringes fold over themselves and include open edges up
        # at the crown. Keep their volume above the skull and under horns.
        depth *= .50 * ramp(.89, .59, unit(delta)[:, 1])
    temple = .30 + .70 * ramp(17, 57, delta[:, 2])
    depth *= ramp(-42, -7, delta[:, 1]) * ramp(-27, 23, delta[:, 2]) * temple
    return np.clip(depth / np.linalg.norm(delta, axis=1), 0, .49)


def quantize(points, faces, origin, shift):
    """One byte per point. Constrain thin triangles after the rounding step."""
    _, groups = np.unique(points, axis=0, return_inverse=True)
    groups = groups.reshape(-1)
    requested = np.round(shift * 510)
    original = normals(points, faces)
    valid = np.linalg.norm(original, axis=1) > .00001
    source = points.astype(np.float32) / 1000
    axis = origin.astype(np.float32) / 1000 - source
    for _ in range(100):
        amounts = np.bincount(groups, requested) / np.maximum(1, np.bincount(groups))
        code = np.round(amounts)[groups].astype(np.uint8)
        fitted = source + axis * (code.astype(np.float32) / 510)[:, None]
        n = normals(fitted.astype(np.float64) * 1000, faces)
        angle = np.sum(unit(n) * unit(original), axis=1)
        projected = np.sum(n * original, axis=1)
        bad = faces[valid & ((angle < .11) | (projected < .10 * np.sum(original ** 2, axis=1)))]
        if not len(bad):
            return code
        # The same fractional movement at all three corners scales the
        # triangle about the pivot, preserving its orientation exactly.
        for face in bad:
            merge = np.unique(groups[face])
            groups[np.isin(groups, merge)] = merge[0]
    raise ValueError("Hairline would reverse a triangle")


def bake(model):
    def local(resource):
        return CLIENT / resource.removeprefix("res://")

    skull, eye = head(local(model["scene"]))
    record = {"pivot_mm": eye}
    for style in range(1, 9):  # The mohawk has no open cap.
        doc, blob = glb.read(local(model["hairStyles"][style]))
        points, faces = surface(doc, blob, doc["meshes"][0]["primitives"][0])
        digest = hashlib.sha256((points / 1000).astype("<f4").tobytes()).hexdigest()
        # The three tied styles reuse the short cap. Their other surfaces
        # carry the original ponytail, braid and knot.
        if style in (6, 7, 8):
            if record["4"]["positions"] != digest:
                raise ValueError(f"Style {style} no longer shares the short cap")
            continue
        origin = np.array([0., eye, 0.])
        code = quantize(points, faces, origin, contact(points, faces, skull, origin, style == 4))
        record[str(style)] = {"positions": digest, "count": len(points),
                              "taper": base64.b64encode(zlib.compress(code.tobytes(), 9)).decode("ascii")}
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ACTORS / "ancestry_hairlines.json")
    args = parser.parse_args()
    models = json.loads((ACTORS / "models.json").read_bytes())["models"]
    fits = {}
    for name, model in sorted(models.items()):
        if model.get("hairSkinned") and model["culture"] != "luminous":
            fits[name] = bake(model)
            print(name, "5 fitted caps, 3 shared", flush=True)
    args.out.write_bytes((json.dumps(fits, indent=2) + "\n").encode("utf-8"))


if __name__ == "__main__":
    main()
