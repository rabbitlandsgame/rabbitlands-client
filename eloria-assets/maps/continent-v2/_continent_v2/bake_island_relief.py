"""Distant Landfall relief for the play camera.

Read the published 2 m walk meshes, in continent space. Pack a single
low-resolution terrain relief for the whole archipelago. RGB is the island
vertex palette, alpha is the elevation in whole metres above the sea.
A distant view only, separate from the geometry and navigation of each cell.
"""
import argparse
import json
import sys
import zlib
from pathlib import Path

import numpy as np
from scipy.ndimage import minimum_filter, uniform_filter

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(HERE.parents[1] / "nymara-regions/_toolkit"))
import glb_reader as glb  # noqa: E402

# See island_relief.gdshader. The walk lattice is at odd x and z.
ORIGIN = (1, 4801)
SIZE = (448, 416)
STEP = 5
OUT = HERE / "island-relief.bin"


def regions():
    path = ROOT / "godot-client/world_authoring/continent-v2/territories.json"
    for entry in json.loads(path.read_bytes())["entries"]:
        package = HERE.parent / entry["id"] / "client"
        yield package, json.loads((package / "world.json").read_bytes())


def read_terrain(folder, region):
    for cell in region["streamingChunks"]["chunks"]:
        path = (folder / cell["manifest"]).with_name("world.glb")
        doc, body = glb.load(path, prototypes=False)
        for mesh in doc.get("meshes", []):
            if not mesh.get("name", "").startswith("Terrain_"):
                continue
            for primitive in mesh["primitives"]:
                keys = primitive["attributes"]
                xyz = glb.accessor(doc, body, keys["POSITION"])
                rgb = glb.accessor(doc, body, keys["COLOR_0"])[:, :3]
                if rgb.dtype != np.uint8:
                    raise ValueError(f"Unexpected terrain colours in {path}")
                yield xyz, rgb


def build():
    width, height = SIZE
    grid = np.zeros((height * STEP, width * STEP, 4), dtype="f")
    for folder, region in regions():
        for points, colours in read_terrain(folder, region):
            cells = (points[:, [0, 2]] - ORIGIN) * 0.5
            if not np.allclose(cells, cells.round(), atol=0.01, rtol=0.0):
                raise ValueError(f"{folder}: terrain off the continent lattice")
            x, z = cells.round().astype(int).T
            if x.min() < 0 or z.min() < 0 or x.max() >= grid.shape[1] or z.max() >= grid.shape[0]:
                raise ValueError(f"{folder}: terrain outside the relief")
            grid[z, x, :3] = colours
            grid[z, x, 3] = np.maximum(points[:, 1], 0)
    return reduce(grid)


def reduce(grid):
    # Suppress narrow teeth along the coast and keep the distant view
    # beneath the full slopes along the outer ring of resident terrain.
    result = uniform_filter(grid, size=(STEP, STEP, 1), mode="constant")[::STEP, ::STEP].copy()
    low = minimum_filter(grid[..., 3], size=STEP * 2 + 1, mode="constant")[::STEP, ::STEP]
    result[..., 3] = result[..., 3] * 0.63 + low * 0.37
    if not np.isfinite(result).all() or result.max() > 255:
        raise ValueError("Unexpected terrain values")
    return np.clip(result, 0, 255).round().astype("u1")


def current(path, expected):
    if not path.is_file():
        return False
    try:
        return zlib.decompress(path.read_bytes()) == expected
    except zlib.error:
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    data = build()
    raw = data.tobytes()
    if current(OUT, raw):
        print("Landfall relief is current")
    elif args.check:
        raise SystemExit("Stale island relief")
    else:
        staging = OUT.with_suffix(".bin.tmp")
        staging.write_bytes(zlib.compress(raw, 9))
        staging.replace(OUT)
        print(f"Landfall relief {SIZE}, {np.count_nonzero(data[..., 3]):,} land samples, {OUT.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
