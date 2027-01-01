"""Bake the small, directed routing graph used for continent map clicks.

Run from the client checkout after publish_links.py, or when storage moves.
Add --check to verify the committed index without writing it.

    python godot-client/tools/build_exterior_walk.py --server <rabbitlands-server>

Only the authoring tool needs the served-grid codec, NumPy and SciPy. The
runtime picks MOVE_TO destinations, never steps the player or loads terrain.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import struct
import sys
import zlib

import numpy as np
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import connected_components

ROOT = Path(__file__).resolve().parents[2]
PACKAGES = ROOT / "eloria-assets/maps/continent-v2"
MAPS = ROOT / "godot-client/data/maps"
SURVEY = MAPS / "exterior_connections-continent-v2.json"
OUTPUT = MAPS / "exterior-walk-continent-v2.bin"
BLOCK = 32

sys.path.insert(0, str(PACKAGES / "_continent_v2"))
from export_collision import legal_steps, server_codec  # noqa: E402


def sectors(codes, climb, departures, offset):
    """Contract mutually reachable tiles within each block into one vertex.

    Blocking a departure as an ordinary vertex is critical. Walking onto it
    changes maps immediately. Keep its legal incoming steps separately, even
    if the step starts on the other side of a block boundary.
    """
    height, width = codes.shape
    ground = codes != 0
    for x, y in departures:
        ground[y, x] = False
    y, x = np.nonzero(ground)
    blocks = (y // BLOCK) * ((width + BLOCK - 1) // BLOCK) + x // BLOCK
    index = np.full(codes.shape, -1, np.int32)
    index[y, x] = np.arange(len(x))
    sources, targets = [], []
    entries = []
    for (dy, dx), legal in legal_steps(codes, climb).items():
        sy, sx = np.nonzero(legal & ground)
        src, dst = index[sy, sx], index[sy + dy, sx + dx]
        terminal = dst == -1
        entries.extend(zip(src[terminal], sx[terminal] + dx, sy[terminal] + dy))
        sources.append(src[~terminal])
        targets.append(dst[~terminal])

    src, dst = np.concatenate(sources), np.concatenate(targets)
    inside = blocks[src] == blocks[dst]
    graph = csr_matrix((np.ones(inside.sum(), np.uint8), (src[inside], dst[inside])),
                       shape=(len(x), len(x)))
    # A diagonal can be legal in only one direction on a slope.
    count, labels = connected_components(graph, directed=True, connection="strong")
    # Use real tiles nearest the centres. Sorting by the first tile also
    # makes the numbering independent of SciPy's component numbering.
    first = np.full(count, len(x))
    np.minimum.at(first, labels, np.arange(len(x)))
    labels = first.argsort().argsort()[labels]
    size = np.bincount(labels)
    dx = x - (np.bincount(labels, x) / size)[labels]
    dy = y - (np.bincount(labels, y) / size)[labels]
    order = np.lexsort((dx * dx + dy * dy, labels))
    centres = order[np.cumsum(size) - size]
    points = np.column_stack((x[centres], y[centres]))
    labels += offset + 1  # 0 means no ordinary ground.
    tiles = np.zeros(codes.shape, np.int32)
    tiles[y, x] = labels
    a, b = labels[src], labels[dst]
    edges = np.unique(np.column_stack((a[a != b], b[a != b])), axis=0)
    approaches = defaultdict(set)
    for start, tx, ty in entries:
        approaches[int(tx), int(ty)].add(int(labels[start]))
    return tiles, points, edges, approaches


def build(server: Path) -> bytes:
    codec = server_codec(server)
    from eloria.collision import CollisionMap, with_storage_collision

    crossing = json.loads((PACKAGES / "_continent_v2/crossings.json").read_bytes())
    survey = SURVEY.read_bytes()
    if json.loads(survey)["connections"] != crossing["exteriorConnections"]:
        raise ValueError("refresh the client land survey before building walk routes")
    departures = defaultdict(dict)
    for region, x, y, far, ax, ay in crossing["portals"]:
        departures[region][x, y] = far, ax, ay

    regions, grids, approaches = {}, {}, {}
    nodes, edges = [], []
    count = 0
    for name, entry in sorted(crossing["inputs"]["maps"].items()):
        folder = PACKAGES / name / "client"
        raw = (folder / "served-grid.escg.gz").read_bytes()
        if hashlib.sha256(raw).hexdigest() != entry["servedGridSha256"]:
            raise ValueError(f"{name}: land survey does not match the served grid")
        manifest = json.loads((folder / "world.json").read_bytes())
        storage = [row["serverTile"] for row in manifest["interactives"] if row["type"] == "storage"]
        grid = codec.served_grid.decode_file(raw)
        frame = entry["frame"]
        if [grid.width, grid.height] != frame["cells"] or grid.climb_units != crossing["climbCodes"]:
            raise ValueError(f"{name}: grid dimensions or climb differ from the survey")
        ground = with_storage_collision(CollisionMap.from_grid(grid), storage)
        codes = np.frombuffer(ground.heights, np.uint16).reshape(grid.height, grid.width)
        tiles, points, links, approaches[name] = sectors(codes, grid.climb_units, departures[name], count)
        grids[name] = tiles
        nodes.append(points)
        edges.append(links)
        count += len(points)
        ox, oy = frame["origin"]
        tx, _, tz = frame["translation"]
        regions[name] = dict(width=grid.width, height=grid.height, x=int(tx - ox), y=int(-tz - oy),
                             nodes=len(points), storage=storage)

    # Each edge retains all real lanes between these two sectors. The player
    # can still take the nearest one when clicking just across an open seam.
    lanes = defaultdict(list)
    for name, exits in departures.items():
        for (x, y), (far, ax, ay) in exits.items():
            here, there = regions[name], regions[far]
            target = int(grids[far][ay, ax])
            if not approaches[name][x, y]:
                raise ValueError(f"no legal step onto {name} ({x}, {y})")
            if not target or (here["x"] + x, here["y"] + y) != (there["x"] + ax, there["y"] + ay):
                raise ValueError(f"invalid landing from {name} ({x}, {y}) to {far} ({ax}, {ay})")
            for source in approaches[name][x, y]:
                lanes[source, target].append((x, y))

    # An isolated rock top can have some legal steps but no way to or
    # from a crossing. Drop these from the routing graph. Preserve every
    # approach, including those that are only traversable one way.
    local = np.concatenate(edges)
    ground = csr_matrix((np.ones(len(local), np.uint8), (local[:, 0], local[:, 1])),
                        shape=(count + 1, count + 1))
    _, islands = connected_components(ground, directed=False)
    keep = np.isin(islands, islands[np.asarray(list(lanes)).ravel()])
    if keep.sum() >= 65535:
        raise ValueError("walk graph exceeds the 16-bit vertex limit")
    ids = np.where(keep, np.cumsum(keep), 65535).astype("<u2")
    ids[0] = 0
    first = 1
    for info in regions.values():
        end = first + info["nodes"]
        info["nodes"] = int(keep[first:end].sum())
        first = end
    # Same-map clicks on connected ground need no detour through a neighbour.
    _, groups = connected_components(ground, directed=True, connection="strong")
    canonical = np.full(count + 1, count + 1)
    np.minimum.at(canonical, groups, np.arange(count + 1))
    # One JSON line describes the packed little-endian sections below it.
    # Vertices (x,y,component) in region order, directed local edges, then
    # variable-length crossing groups. Only the endpoint grids are inflated.
    vertices = np.column_stack((np.concatenate(nodes), ids[canonical[groups[1:]]]))[keep[1:]]
    local = ids[local[keep[local[:, 0]]]]
    graph = bytearray(vertices.astype("<u2").tobytes())
    graph.extend(local.tobytes())
    for (a, b), options in sorted(lanes.items()):
        graph.extend(struct.pack("<HHH", ids[a], ids[b], len(options)))
        graph.extend(np.asarray(sorted(options), "<u2").tobytes())
    body = bytearray(zlib.compress(graph, 9))
    header = dict(version=1, survey=hashlib.sha256(survey).hexdigest(), regions=regions,
                  edges=len(local), graphSize=len(graph), graphBytes=len(body))
    for name, tiles in grids.items():
        blob = zlib.compress(ids[tiles].tobytes(), 9)
        regions[name].update(offset=len(body), length=len(blob))
        body.extend(blob)
    return json.dumps(header, separators=(",", ":")).encode() + b"\n" + body


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = build(args.server)
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != data:
            raise SystemExit(f"{OUTPUT.name} needs rebuilding")
    else:
        OUTPUT.write_bytes(data)
    print(f"{OUTPUT.name}: {len(data):,} bytes")


if __name__ == "__main__":
    main()
