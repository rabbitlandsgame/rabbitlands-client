"""Bake distant tree stands, outcrops and landmarks from published island cells.

Run after the final shared-mesh and texture passes. The outdoor meshes,
resident visual choices, authored poses and Godot's own levels are the sources.
Each compressed model is independent. A client reads only the models used
by a visible, nonresident cell. Changes to the source GLB invalidate that
cell without affecting resident geometry, gameplay or the distant ground.
"""

import argparse
import hashlib
import json
import os
import struct
import subprocess
import tempfile
import zlib
from collections import defaultdict
from pathlib import Path

import numpy as np

from bake_island_relief import HERE, ROOT, glb, regions

PROJECT = ROOT / "godot-client"
MESHES = HERE.parents[1] / "_shared/meshes"
OUT = HERE / "island-scenery.bin"
PACK = "res://tools/build_island_scenery.gd"
# The bridge deck, stairs and boats are parts of the active shoreline.
# A partial deck, floating boat or stairway would imply a missing crossing.
LOCAL = (
    "vineyard",
    "-bridge",
    "trestle",
    "-causeway",
    "canal-fall",
    "-boat",
    "-ferry",
    "-ship",
    "sloop",
    "undergrowth",
    "waterfall",
    "-ramp-",
    "-deck-",
    "-stair-",
    "-breakwater-",
)
FACADES = ("tower", "sw-curtain", "townhouse", "sw-wall", "windmill", "gatehouse")


def metadata(key, name):
    path = MESHES / (key + ".glb")
    model, _ = glb.load(path, prototypes=False)
    primitives = model["meshes"][0]["primitives"]
    bounds = [model["accessors"][p["attributes"]["POSITION"]] for p in primitives]
    extent = np.max([q["max"] for q in bounds], axis=0) - np.min([q["min"] for q in bounds], axis=0)
    return extent, name, len(primitives)


def visual_id(slot, region, cell, building):
    """Match IsleScenery.choice for this placement, including blank originals."""
    if "buildings" in slot:
        return slot["buildings"].get(region + "__chunk_" + cell, {}).get(building)
    choices = slot.get(region, slot.get("default"))
    if not choices:
        return None
    # Godot String.hash() uses unsigned 32-bit DJB2 on the prototype name.
    seed = 5381
    for char in slot["name"]:
        seed = (seed * 33 + ord(char)) & 0xffffffff
    x, y = map(int, cell.split("_"))
    return choices[(x + 2 * y + seed) % len(choices)]


def collect():
    slots = json.loads((PROJECT / "data/world/isle-scenery.json").read_bytes())
    catalog = json.loads((PROJECT / "data/world/isle-art.json").read_bytes())
    visuals, digests = {}, {}
    models = {}
    cells = {}
    retired = PROJECT / "data/assets/retired_procedural_models.json"
    excluded = set(json.loads(retired.read_bytes())["retiredMapPrototypes"])
    for region, manifest in regions():
        for entry in manifest["streamingChunks"]["chunks"]:
            path = (region / entry["manifest"]).with_name("world.glb")
            doc, _ = glb.load(path, prototypes=False)
            poses, _ = glb.hierarchy(doc)
            groups = defaultdict(list)
            parents = {i: n.get("name", "") for n in doc["nodes"] for i in n.get("children", [])}
            for i, node in enumerate(doc.get("nodes", [])):
                key = node.get("extras", {}).get("eloria", {}).get("prototype")
                name = node.get("name", "")
                if (
                    not key
                    or key in excluded
                    or not name.startswith("kit-")
                    or any(label in name for label in LOCAL)
                ):
                    continue
                if key not in models:
                    models[key] = metadata(key, name)
                extent, _, surfaces = models[key]
                pose = poses[i][:3, :]
                if np.abs(pose[1, :3]) @ extent < 4.5:
                    continue
                if surfaces != 1 or not np.isfinite(pose).all() or np.linalg.det(pose[:, :3]) <= 0:
                    raise ValueError(f"Unsupported island placement {name} in {path}")
                # Preserve the original eligibility, cell and pose. Only the drawn
                # model changes when a resident tree or house has a fitted variant.
                if key in slots:
                    slot = slots[key]
                    art = visual_id(slot, manifest["asset"]["id"], entry["id"], parents.get(i))
                    if art:
                        if art not in digests:
                            source = PROJECT / catalog[art].removeprefix("res://")
                            digest = hashlib.sha256(source.read_bytes()).hexdigest()
                            visuals[digest] = source
                            digests[art] = digest
                        key = digests[art]
                        models[key] = extent, slot["name"], surfaces
                groups[key].append(np.asarray(pose.T, dtype="<f4").tobytes())
            if groups:
                suffix = manifest["asset"]["id"] + "_" + entry["id"]
                cells[suffix] = hashlib.sha256(path.read_bytes()).hexdigest(), groups
    names = {k: models[k][1] for k in sorted({key for _, group in cells.values() for key in group})}
    return names, cells, visuals


def source(key, name, visuals, folder):
    path = visuals[key] if key in visuals else MESHES / (key + ".glb")
    model, body = glb.load(path, prototypes=False)
    primitive = model["meshes"][0]["primitives"][0]
    paint = model["materials"][primitive["material"]]["pbrMetallicRoughness"]
    slot = paint["baseColorTexture"]["index"]
    image = model["images"][model["textures"][slot]["source"]]
    # Several distinct houses can share a street. One 128 px mip chain per
    # variant keeps the densest Landfall street inside the 5 MiB handoff.
    size = 128
    if key not in visuals:
        if any(label in name for label in FACADES):
            size = 256
        albedo = (path.parent / image["uri"]).resolve()
        factor = 1.0
    else:
        # The fitted models are self-contained. Hand Godot their original
        # compressed image for the same mip generation as an external albedo.
        if image["mimeType"] != "image/jpeg":
            raise ValueError(f"Unexpected paint format in {path}")
        view = model["bufferViews"][image["bufferView"]]
        start = view.get("byteOffset", 0)
        albedo = folder / (key + ".jpg")
        albedo.write_bytes(body[start:start + view["byteLength"]])
        r, g, b, _ = paint["baseColorFactor"]
        if not 0 < r == g == b <= 1:
            raise ValueError(f"Expected a neutral model tint in {path}")
        factor = r
    return dict(id=key, mesh=path.as_posix(), albedo=albedo.as_posix(), size=size, factor=factor)


def reduce_models(engine, folder, names, visuals):
    job = folder / "job.json"
    items = [source(key, name, visuals, folder) for key, name in names.items()]
    job.write_text(json.dumps({"output": folder.as_posix(), "items": items}), encoding="utf-8")
    command = [engine, "--headless", "--path", PROJECT, "--script", PACK, "--", job]
    subprocess.run(command, check=True)
    return {item["id"]: item["factor"] for item in items}


def area(points, faces):
    a, b, c = points[faces].transpose(1, 0, 2)
    return np.linalg.norm(np.cross(b - a, c - a), axis=1).sum()


def choose(name, points, levels):
    # Keep foliage in the crown and the foot on the ground. Some last
    # levels are little more than a twig. Preserve sharper eaves and bands
    # on skyline landmarks, where a tiny deviation changes the silhouette.
    threshold = 0.44
    if any(label in name for label in ("broadleaf", "banyan", "fir-tree")):
        threshold = 0.65
    if any(label in name for label in FACADES):
        threshold = 0.90
    limit = area(points, levels[0]) * threshold
    low, high = points.min(axis=0), points.max(axis=0)
    error = 0.09 * max(high - low)
    for faces in reversed(levels[1:]):
        cloud = points[np.unique(faces)]
        if (
            cloud[:, 1].min() - low[1] <= 0.26
            and np.all(cloud.min(axis=0) - low <= error)
            and np.all(high - cloud.max(axis=0) <= error)
            and area(points, faces) >= limit
        ):
            return faces
    return levels[0]


def model_bytes(path, name, factor):
    raw = path.read_bytes()
    n = struct.unpack_from("<I", raw)[0]
    xyz = np.frombuffer(raw, "<f4", 3 * n, 4).reshape(-1, 3)
    normals = np.frombuffer(raw, "<f4", 3 * n, 4 + 12 * n).reshape(-1, 3)
    uv = np.frombuffer(raw, "<f4", 2 * n, 4 + 24 * n).reshape(-1, 2)
    start = 4 + 32 * n
    count = struct.unpack_from("<I", raw, start)[0]
    start += 4
    levels = []
    for _ in range(count):
        size = struct.unpack_from("<I", raw, start)[0]
        levels.append(np.frombuffer(raw, "<i4", size, start + 4).reshape(-1, 3))
        start += 4 + size * 4
    faces = choose(name, xyz, levels)
    used, indices = np.unique(faces.ravel(), return_inverse=True)
    w, h = struct.unpack_from("<II", raw, start)
    if (
        not 3 <= len(used) <= 12288
        or not 3 <= indices.size <= 49152
        or not 1 <= min(w, h) <= max(w, h) <= 256
        or not all(np.isfinite(chunk[used]).all() for chunk in (xyz, normals, uv))
        or indices.size % 3
    ):
        raise ValueError(f"Invalid overview mesh {name}")
    width, height, size = w, h, 0
    while True:
        size += width * height * 3
        if width == height == 1:
            break
        width, height = max(1, width >> 1), max(1, height >> 1)
    if start + 8 + size != len(raw):
        raise ValueError(f"Invalid overview mip chain {name}")
    # The archive stores RGB only. Apply the resident material's linear
    # albedo multiplier to its sRGB mip chain once at bake time.
    pixels = raw[start + 8:]
    if factor != 1.0:
        x = np.arange(256) / 255.0
        linear = np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4) * factor
        rgb = np.where(linear <= 0.0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - 0.055)
        pixels = pixels.translate(np.rint(rgb * 255).astype("u1").tobytes())
    # RLS1. Godot winding, float32 vertices, unit normals, UVs, int32
    # indices and the RGB8 mip tail. No collision or named nodes.
    return (
        struct.pack("<IIII", len(used), indices.size, w, h)
        + xyz[used].tobytes()
        + normals[used].tobytes()
        + uv[used].tobytes()
        + indices.astype("<i4").tobytes()
        + pixels
    )


def pack(folder, names, cells, factors):
    # Keep producer limits aligned with island_scenery_archive.gd. A
    # successful bake must be readable with a completely cold cache.
    if len(names) > 512 or len(cells) > 4096:
        raise ValueError("Island scenery index exceeds the client limits")
    body = bytearray()
    index = {"models": [], "cells": {}}
    identifiers = {k: i for i, k in enumerate(names)}
    for key, name in names.items():
        raw = model_bytes(folder / (key + ".levels"), name, factors[key])
        data = zlib.compress(raw, 9)
        if max(len(raw), len(data)) > 1024 * 1024:
            raise ValueError(f"Oversize scenery model {name}")
        index["models"].append([key, len(body), len(data), len(raw)])
        body.extend(data)
    total = 0
    for suffix, (digest, groups) in sorted(cells.items()):
        start = len(body)
        allocated = sum(index["models"][identifiers[key]][3] for key in groups)
        if allocated > 5 * 1024 * 1024 or sum(map(len, groups.values())) > 256:
            raise ValueError(f"Oversize scenery group in {suffix}")
        # The player sees the landmarks first, even in a town which exceeds
        # the drawing budget. Break ties by content key for a stable bake.
        order = sorted(groups, key=lambda key: (not any(label in names[key] for label in FACADES), key))
        for key in order:
            transforms = groups[key]
            total += len(transforms)
            body.extend(struct.pack("<II", identifiers[key], len(transforms)))
            body.extend(b"".join(transforms))
        index["cells"][suffix] = [digest, start, len(body) - start]
    directory = json.dumps(index, separators=(",", ":")).encode("ascii")
    if len(directory) > 256 * 1024 or len(directory) + len(body) + 8 > 32 * 1024 * 1024:
        raise ValueError("Island scenery file exceeds the client limits")
    print(f"{len(names)} models, {total} placements, {len(cells)} cells, {len(body):,} data bytes")
    return b"RLS1" + struct.pack("<I", len(directory)) + directory + body


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--apply", action="store_true")
    modes.add_argument("--check", action="store_true")
    args = parser.parse_args()
    names, cells, visuals = collect()
    with tempfile.TemporaryDirectory(prefix="rl-island-scenery-") as directory:
        folder = Path(directory)
        factors = reduce_models(args.godot, folder, names, visuals)
        result = pack(folder, names, cells, factors)
    if args.apply:
        staging = OUT.with_suffix(".bin.tmp")
        staging.write_bytes(result)
        staging.replace(OUT)
    elif not OUT.exists() or result != OUT.read_bytes():
        raise SystemExit("Stale island scenery. Rebuild from the finished cell packages with --apply.")


if __name__ == "__main__":
    main()
