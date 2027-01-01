"""Check the packaged walk graph against the published map inputs without a server checkout."""
import hashlib
import json
from pathlib import Path
import struct
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
PACKAGES = ROOT / "eloria-assets/maps/continent-v2"
MAPS = ROOT / "godot-client/data/maps"


def test_directed_slopes_and_instant_transfers(monkeypatch):
    monkeypatch.syspath_prepend(str(ROOT / "godot-client/tools"))
    from build_exterior_walk import sectors

    # The diagonal 2 -> 3 has two legal sides, but neither works from 3.
    codes = np.array([[2, 1], [1, 3]], np.uint16)
    tiles, _, edges, _ = sectors(codes, 1, [], 0)
    assert tiles.tolist() == [[1, 1], [1, 2]]
    assert edges.tolist() == [[1, 2]]

    # Both sides can walk onto the departure. Neither can walk through it.
    codes = np.ones((1, 34), np.uint16)
    tiles, _, edges, approaches = sectors(codes, 1, [(32, 0)], 10)
    assert tiles[0, 31:].tolist() == [11, 0, 12]
    assert not len(edges)
    assert approaches == {(32, 0): {11, 12}}


def test_walk_index_matches_published_terrain_and_all_landings():
    survey = (MAPS / "exterior_connections-continent-v2.json").read_bytes()
    crossings = json.loads((PACKAGES / "_continent_v2/crossings.json").read_bytes())
    with (MAPS / "exterior-walk-continent-v2.bin").open("rb") as file:
        header = json.loads(file.readline())
        body = file.read()
    assert header["version"] == 1
    assert header["survey"] == hashlib.sha256(survey).hexdigest()
    assert json.loads(survey)["connections"] == crossings["exteriorConnections"]
    regions = header["regions"]
    assert regions.keys() == crossings["inputs"]["maps"].keys()
    graph = zlib.decompress(body[:header["graphBytes"]])
    assert len(graph) == header["graphSize"]
    offset = 0
    owners = [None]
    tiles = {}
    for name, info in regions.items():
        entry = crossings["inputs"]["maps"][name]
        folder = PACKAGES / name / "client"
        grid = (folder / "served-grid.escg.gz").read_bytes()
        assert hashlib.sha256(grid).hexdigest() == entry["servedGridSha256"]
        manifest = json.loads((folder / "world.json").read_bytes())
        assert info["storage"] == [row["serverTile"] for row in manifest["interactives"] if row["type"] == "storage"]
        frame = entry["frame"]
        ox, oy = frame["origin"]
        tx, _, tz = frame["translation"]
        assert (info["x"], info["y"]) == (tx - ox, -tz - oy)
        assert [info["width"], info["height"]] == frame["cells"]
        start = info["offset"]
        data = zlib.decompress(body[start:start + info["length"]])
        tiles[name] = np.frombuffer(data, "<u2").reshape(info["height"], info["width"])
        first = len(owners)
        for _ in range(info["nodes"]):
            x, y, component = struct.unpack_from("<HHH", graph, offset)
            offset += 6
            assert tiles[name][y, x] == len(owners)
            assert first <= component < first + info["nodes"]
            owners.append(name)
    for _ in range(header["edges"]):
        a, b = struct.unpack_from("<HH", graph, offset)
        offset += 4
        assert a and b and owners[a] == owners[b]

    # Each directed transfer ends on the exact far-side patch. A departure
    # can be approached from several patches, but is never ordinary ground.
    lanes = set()
    while offset < len(graph):
        a, b, count = struct.unpack_from("<HHH", graph, offset)
        offset += 6
        here, there = owners[a], owners[b]
        assert here != there and count
        for _ in range(count):
            x, y = struct.unpack_from("<HH", graph, offset)
            offset += 4
            ax = x + regions[here]["x"] - regions[there]["x"]
            ay = y + regions[here]["y"] - regions[there]["y"]
            assert tiles[here][y, x] == 0 and tiles[there][ay, ax] == b
            lanes.add((here, x, y, there, ax, ay))
    assert lanes == set(map(tuple, crossings["portals"]))
